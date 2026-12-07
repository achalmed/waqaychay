#!/usr/bin/env bash
# waqaychay/bin/respaldar.sh — copia e integridad del ecosistema en la sede única $RESPALDOS_DIR (preservacion.md §4)
# La identidad va en la línea 1 tras el shebang (N 1.1, RQ-IDN-01) y las banderas justo después, antes de la ayuda:
# así el bloque de ayuda puede crecer sin empujar el `set` fuera de las 20 primeras líneas que pide la N 5.12.
set -euo pipefail
umask 077
#
# Uso: respaldar.sh [--dry-run] <espejo|manifiesto|git|sqlite|nube|nube-check|verificar|instalar|desinstalar>
#   espejo      copia 2: rsync -a --delete al SSD, con papelera de 30 días; ~/Documents, ~/Zotero y el home útil (diario 05:00)
#               (el home útil incluye HUELLA_DATOS_DIR, los datos sensibles de Huella Studio: solo al SSD, nunca a la nube)
#   manifiesto  sumas sha256 de ~/Documents en $RESPALDOS_DIR/manifiestos/<AAAA-MM>.sha256 (uno al mes; se
#               intenta a diario y la guarda decide: el del mes ya hecho no se repite)
#   git         git fsck de los repos de repos.txt y bundle de los que no tienen remoto (se intenta a diario;
#               la guarda de 144 h decide)
#   sqlite      PRAGMA integrity_check/quick_check de las bases, volcado SQL de metadata.db y copia binaria
#               (.backup); se intenta a diario y la guarda de 144 h decide
#   nube        copia 3a con restic; APAGADA por decisión del autor el 2026-12-07 (el código y la unidad quedan)
#   nube-check  restic check y forget --prune de la copia 3a; apagada con la anterior
#   verificar   ejecutable, timer y sello de las seis unidades; no escribe. Sale 2 si algo no va a correr
#   instalar    pone las unidades desde systemd/*.in (simula sin --aplicar); no habilita las de APAGADAS
#   desinstalar las detiene y las borra (simula sin --aplicar)
#   --forzar    corre aunque la guarda de periodo diga que ya se hizo (manifiesto, git, sqlite)
#   --aplicar   con instalar o desinstalar: hacerlo de verdad (sin él, simulan)
#   --dry-run   simula: no escribe, no borra, no sella; dice qué haría
# Salida: 0 bien · 1 uso o entorno · 2 la copia o la verificación falló (rsync, sumas, fsck, PRAGMA).
# Fundamento: preservacion.md §4.1–4.4, §5 (rotación), §7 (lo sensible); normativa 10.1–10.12; NDSA (10493, 10494).
# Reglas: carga core/env.sh (sin rutas literales); nada se borra fuera de la rotación declarada y solo dentro de la sede
#   (papelera > 30 días, volcados n = 8, bundles n = 2 por repo, manifiestos 12 en el SSD); lo sensible va al espejo
#   (el SSD es del autor) y nunca a la nube; los nombres de lo sensible solo se escriben en el SSD (plan de conversión C6).

# ── raíz y entorno ────────────────────────────────────────────────────────────────────────────────────────────────
_d="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
while [ "$_d" != / ] && [ ! -f "$_d/core/env.sh" ]; do _d="$(dirname "$_d")"; done
[ -f "$_d/core/env.sh" ] || { echo "respaldar.sh: no encuentro core/env.sh subiendo desde $0" >&2; exit 1; }
# shellcheck source=/dev/null
source "$_d/core/env.sh"
# shellcheck source=/dev/null
source "$SHELL_LIB/logger.sh"
unset _d

: "${ARCHDISK_DIR:?core/env.sh no define ARCHDISK_DIR}"
: "${RESPALDOS_DIR:?core/env.sh no define RESPALDOS_DIR}"
: "${DOTFILES_DIR:?core/env.sh define DOTFILES_DIR}"
: "${SYSTEMD_USUARIO_DIR:=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user}"
: "${RESTIC_ENV:=${XDG_CONFIG_HOME:-$HOME/.config}/restic/env}"
: "${CORE_PYTHON:=/usr/bin/python3}"
[ -x "$CORE_PYTHON" ] || CORE_PYTHON="$(command -v python3)"
# La herramienta se encuentra a sí misma, para poder vivir en cualquier carpeta (2026-12-07: sale de meta/respaldos).
AQUI="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
# Los datos del autor —las tres listas generadas de su manifiesto, que nombran a su cliente, y el registro con los
# sellos y las bitácoras detalladas— NO viven en esta herramienta: viven donde diga WAQAYCHAY_DATOS, por defecto
# donde estaban. Así este repo puede ser público sin llevarse nada de nadie.
DATOS="${WAQAYCHAY_DATOS:-$META_DIR/respaldos}"
REG="$DATOS/registro"                                      # sellos y resúmenes sin nombres de archivo (el doctor los lee)
EXCLUIR_ESPEJO="${WAQAYCHAY_EXCLUIR_ESPEJO:-$AQUI/excluir-espejo.txt}"   # genérico: viaja con la herramienta
REPOS="$DATOS/repos.txt"
INCLUIR_NUBE="$DATOS/incluir-nube.txt"
EXCLUIR_NUBE="$DATOS/excluir-nube.txt"
PAPELERA_DIAS=30
VOLCADOS_N=8
BUNDLES_N=2
MANIFIESTOS_N=12
MUESTRA_VERIFICAR=200
SIMULAR=0
FORZAR=0
APLICAR=0

# ── las unidades: calendario y cuáles se habilitan ────────────────────────────────────────────────────────────────
# Los tres de fijeza corren A DIARIO y la guarda de periodo decide si toca (manifiesto: una vez al mes; git y
# sqlite: cada 144 h). Antes disparaban un minuto al mes o a la semana, y el 2026-12-01 el manifiesto se saltó
# porque el SSD no estaba puesto a esa hora: la siguiente oportunidad era el 1 de enero. 859 horas sin detectar
# corrupción, y el sistema contándolo como éxito. Correr a diario no multiplica el trabajo —la guarda lo impide—,
# multiplica las oportunidades de encontrar el disco enchufado.
SYSTEMD_UNIDADES_DIR="$SYSTEMD_USUARIO_DIR"
CAL_ESPEJO="${CAL_ESPEJO:-*-*-* 05:00:00}"
CAL_INTEGRIDAD="${CAL_INTEGRIDAD:-*-*-* 06:00:00}"
CAL_NUBE="${CAL_NUBE:-Sun *-*-* 06:00:00}"
CAL_NUBE_CHECK="${CAL_NUBE_CHECK:-*-*-03 06:00:00}"
RETRASO_AZAR="${RETRASO_AZAR:-10min}"
# Se instalan pero NO se habilitan: el autor decidió el 2026-12-07 no querer copia en nube por ahora. El código
# se queda entero y la unidad puesta, para que volver sea habilitar un timer y no reescribir un programa.
APAGADAS="${APAGADAS-respaldo-nube respaldo-nube-check}"
LOG_FORMATO="${LOG_FORMATO:-largo}"

# La ayuda es el bloque de la cabecera, de «Uso:» a la última bandera: se busca por sus marcas, no por número
# de línea, para que insertar un comentario arriba no la recorte en silencio.
uso() { sed -n '/^# Uso:/,/^#   --dry-run/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }

# ── utilidades ────────────────────────────────────────────────────────────────────────────────────────────────────
lento() { nice -n 15 ionice -c3 "$@"; }                      # rsync y sumas, al fondo (RAM 15 GB, disco compartido)
filtrar() { grep "$@" || [ $? -eq 1 ]; }                     # grep cuyo «sin coincidencias» (1) no es error; 2 sí lo es

# RESPALDAR_PRUEBA_MONTADO=1 solo lo fijan las pruebas (respaldos/tests): un directorio temporal hace de SSD montado.
ssd_montado() { [ "${RESPALDAR_PRUEBA_MONTADO:-0}" = 1 ] || mountpoint -q -- "$ARCHDISK_DIR"; }

sede() {   # la sede resuelta, solo si el SSD está montado y la sede vive en él
  ssd_montado || { log_warn "SSD no montado en $ARCHDISK_DIR: sin copia y sin sello (el doctor avisará por P01–P04)"; return 1; }
  SEDE="$(readlink -f -- "$RESPALDOS_DIR")"
  case "$SEDE/" in "$(readlink -f -- "$ARCHDISK_DIR")"/*) ;; *) log_error "RESPALDOS_DIR ($SEDE) no está dentro de $ARCHDISK_DIR"; exit 1 ;; esac
  if [ "$SIMULAR" = 0 ]; then mkdir -p -- "$SEDE"/{espejo,papelera,manifiestos,git-bundles,sqlite,cliente,registro}; fi
  return 0
}

registro_ssd() { printf '%s\n' "$SEDE/registro/$1.log"; }    # registro con nombres: solo en el SSD (C6)

sello() {   # NOMBRE [RESUMEN]: sello ISO 8601 UTC en $DATOS/registro y en el SSD; resumen sin nombres de archivo
  local n="$1" resumen="${2:-}" t
  t="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  if [ "$SIMULAR" = 1 ]; then log_info "(simulación) no se sella $n.ultimo"; return 0; fi
  mkdir -p -- "$REG"
  printf '%s\n' "$t" > "$REG/$n.ultimo"
  printf '%s\t%s\t%ss\t%s\n' "$t" "$n" "$((SECONDS - INICIO))" "$resumen" >> "$REG/$n.log"
  cp -- "$REG/$n.ultimo" "$SEDE/registro/$n.ultimo"
  log_ok "sello $n.ultimo = $t ($((SECONDS - INICIO)) s)"
}

borrar_rotado() {   # RUTA: la única forma de borrar; solo dentro de la sede y en las rotaciones declaradas (§5)
  local p
  p="$(readlink -f -- "$1")"
  case "$p" in
    "$SEDE"/papelera/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
    "$SEDE"/sqlite/metadata-*.sql.gz | "$SEDE"/sqlite/metadata-*.db | "$SEDE"/git-bundles/*.bundle | "$SEDE"/manifiestos/[0-9][0-9][0-9][0-9]-[0-9][0-9].sha256) ;;
    *) log_error "rotación: me niego a borrar fuera de la sede o de una rotación declarada: $p"; return 1 ;;
  esac
  if [ "$SIMULAR" = 1 ]; then log_info "(simulación) rotación: borraría $p"; return 0; fi
  rm -r --one-file-system -- "$p"
  log_info "rotación: borrado $p"
}

conservar_ultimos() {   # N ARCHIVO…: deja los N últimos (por nombre, que lleva la fecha) y pasa el resto a borrar_rotado
  local n="$1" i=0 total
  shift
  total=$#
  for f in "$@"; do
    i=$((i + 1))
    [ "$i" -le $((total - n)) ] || break
    borrar_rotado "$f"
  done
}

sensibles_prefijos() {   # rutas sensibles del manifiesto, relativas a DOCS_ROOT, una por línea (sensibles: de workspace.yml)
  "$CORE_PYTHON" - "$PY_COMMON" <<'PY'
import sys
sys.path.insert(0, sys.argv[1])
from manifiesto import cargar
s = cargar().sensibles()
for r in s["rutas"]:
    print(r)
for n in s["nombres"]:
    print("*" + n + "*")
PY
}

# ── espejo (copia 2) ──────────────────────────────────────────────────────────────────────────────────────────────
copiar() {   # ORIGEN DESTINO PAPELERA [opciones de rsync…]: rsync -a --delete con papelera; verifica lo transferido
  local src="$1" dst="$2" pap="$3" rc=0 salida transferidos n_tr n_mal=0 n_ver=0
  shift 3
  if [ ! -d "$src" ]; then log_warn "no existe $src: se omite"; return 0; fi
  salida="$(mktemp)"; transferidos="$(mktemp)"
  local -a opc=(-a --delete --backup "--backup-dir=$pap" --info=stats2 "--out-format=%i %n")
  [ "$SIMULAR" = 1 ] && opc+=(--dry-run)
  [ "$SIMULAR" = 1 ] || mkdir -p -- "$dst"
  lento rsync "${opc[@]}" "$@" -- "$src" "$dst" > "$salida" 2>> "$LOG_SSD" || rc=$?
  { printf '== %s  %s → %s (rc %s)\n' "$(date -Is)" "$src" "$dst" "$rc"; cat "$salida"; } >> "$LOG_SSD"
  if [ "$rc" -ne 0 ] && [ "$rc" -ne 24 ]; then          # 24: archivos que desaparecieron durante la copia (sistema vivo)
    log_error "rsync $src salió $rc (detalle en $LOG_SSD)"; rm -f -- "$salida" "$transferidos"; return 2
  fi
  filtrar -E '^>f' "$salida" | cut -d' ' -f2- > "$transferidos"
  n_tr="$(wc -l < "$transferidos")"
  if [ "$SIMULAR" = 0 ] && [ "$n_tr" -gt 0 ]; then        # verificación tras la copia (normativa 10.5): muestra por sha256
    while IFS= read -r rel; do
      [ -f "$src/$rel" ] && [ -f "$dst/$rel" ] || continue
      [ "$(stat -c %Y -- "$src/$rel")" -le "$INICIO_EPOCH" ] || continue    # cambió durante la copia: no se juzga
      n_ver=$((n_ver + 1))
      if [ "$(lento sha256sum -- "$src/$rel" | cut -d' ' -f1)" != "$(lento sha256sum -- "$dst/$rel" | cut -d' ' -f1)" ]; then
        n_mal=$((n_mal + 1)); printf 'SUMA DISTINTA\t%s\n' "$rel" >> "$LOG_SSD"
      fi
    done < <(shuf -n "$MUESTRA_VERIFICAR" -- "$transferidos")
  fi
  local stats
  stats="$(filtrar -E '^(Number of files:|Number of regular files transferred:|Total transferred file size:)' "$salida" | tr '\n' ' ')"
  RESUMEN+="$(basename "$dst"): $n_tr transferidos, $n_ver verificados, $n_mal distintos; "
  log_info "$(basename "$dst"): $n_tr transferidos · $n_ver verificados por sha256 · $n_mal distintos · ${stats:-sin estadísticas}"
  rm -f -- "$salida" "$transferidos"
  [ "$n_mal" -eq 0 ] || { log_error "$n_mal archivos copiados con suma distinta (detalle en $LOG_SSD)"; return 2; }
}

espejo() {
  sede || return 0
  local hoy pap estado=0 d rel
  hoy="$(date +%F)"; pap="$SEDE/papelera/$hoy"
  LOG_SSD="$(registro_ssd espejo)"; RESUMEN=""
  [ "$SIMULAR" = 1 ] && LOG_SSD=/dev/null
  log_section "espejo → $SEDE/espejo"
  # `espejo/home/` es la imagen FIEL de $HOME: cada origen va a su ruta relativa real, nunca aplanado ni suelto en
  # la raíz del espejo (2026-12-07, a pedido del autor: cada cosa en su sitio). Antes había tres criterios a la vez
  # —`espejo/Documents`, `espejo/Zotero` y `espejo/home/<basename>`— por puro sedimento, y `koreader-respaldo` y
  # `systemd-user` quedaban aplanados fuera de su `.local/share` y su `.config`. Ahora restaurar es un solo mandato:
  #   rsync -a "$RESPALDOS_DIR/espejo/home/" "$HOME/"
  # Music, Templates y Descargas entraron el 2026-12-06: eran las únicas carpetas del home sin copia alguna.
  # $DATOS entra el 2026-12-07: al salir de meta/respaldos dejó de estar dentro de ~/Documents, que sí se copia,
  # así que el registro y los manifiestos se habrían quedado sin respaldo sin que nadie lo notara.
  for d in "$DOCS_ROOT" "$ZOTERO_DIR" "$PICTURES_DIR" "$VIDEOS_DIR" "$DOTFILES_DIR" "$KOREADER_RESPALDO_DIR" \
           "$HUELLA_DATOS_DIR" "$MUSIC_DIR" "$TEMPLATES_DIR" "$DESCARGAS_DIR" "$SYSTEMD_USUARIO_DIR" \
           "$DATOS"; do
    rel="${d#"$HOME"/}"
    # Una carpeta XDG sin configurar (`xdg-user-dir MUSIC` sin ~/.config/user-dirs.dirs) resuelve a $HOME a secas:
    # copiarla metería el home entero dentro del espejo, y hacer fallar la corrida entera por eso dejaría sin sello
    # a todo el respaldo (el doctor pasaría a fallo en 72 h). Se omite, como un origen que no existe.
    if [ "$d" = "$HOME" ]; then
      log_warn "origen sin configurar (resuelve a \$HOME a secas): se omite"; continue
    fi
    if [ "$rel" = "$d" ]; then
      log_error "origen fuera de \$HOME: el espejo no sabe en qué sitio ponerlo: $d"; estado=2; continue
    fi
    if [ "$d" = "$ZOTERO_DIR" ]; then
      copiar "$d/" "$SEDE/espejo/home/$rel/" "$pap/home/$rel" --exclude='*.bak' "--exclude-from=$EXCLUIR_ESPEJO" || estado=$?
    else
      copiar "$d/" "$SEDE/espejo/home/$rel/" "$pap/home/$rel" "--exclude-from=$EXCLUIR_ESPEJO" || estado=$?
    fi
  done
  if [ "$SIMULAR" = 0 ]; then
    # El crontab no es un archivo de $HOME, así que no entra en `home/`: va al lado, en la raíz del espejo.
    mkdir -p -- "$SEDE/espejo"
    if ! crontab -l > "$SEDE/espejo/crontab.txt" 2>/dev/null; then : > "$SEDE/espejo/crontab.txt"; fi   # sin crontab: vacío
  fi
  local corte; corte="$(date -d "$PAPELERA_DIAS days ago" +%F)"
  for d in "$SEDE"/papelera/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]; do
    [ -d "$d" ] || continue
    if [[ "$(basename "$d")" < "$corte" ]]; then borrar_rotado "$d"; fi
  done
  [ "$estado" -eq 0 ] || return "$estado"
  sello espejo "$RESUMEN"
}

# ── manifiesto de sumas ───────────────────────────────────────────────────────────────────────────────────────────
# ── guarda de periodo: que una tarea espaciada pueda correr a diario sin repetirse ────────────────────────────────
# El 2026-12-01 el manifiesto mensual se saltó porque el SSD no estaba puesto a las 06:57, y como la cadencia era
# mensual la siguiente oportunidad era el 1 de enero: 36 días sin detectar corrupción, y `Persistent=true` no lo
# rescata (el timer sí disparó; lo que falló fue la condición de montaje). La salida es que la tarea pueda correr a
# diario y decida ella si le toca: la primera oportunidad del mes en que el disco esté puesto, en vez de un minuto
# concreto. `--forzar` la salta, para correrla a mano cuando se quiera.
toca() {   # NOMBRE HORAS: 0 si toca correr, 1 si ya se hizo dentro del periodo
  local n="$1" horas="$2" t
  [ "$FORZAR" = 1 ] && return 0
  [ -f "$REG/$n.ultimo" ] || return 0
  t="$(date -d "$(cat -- "$REG/$n.ultimo")" +%s 2>/dev/null || echo 0)"
  if [ $(( ($(date +%s) - t) / 3600 )) -lt "$horas" ]; then
    log_info "$n: ya corrió hace menos de ${horas} h; no toca (--forzar lo salta)"
    return 1
  fi
  return 0
}

manifiesto() {
  sede || return 0
  local mes f n
  # Las exclusiones del manifiesto tienen que ser las MISMAS que las del espejo: un manifiesto de fijeza existe para
  # comprobar la copia, así que listar archivos que la copia nunca va a tener es un error por construcción. Hasta el
  # 2026-12-07 podaba `./.claude` solo en la raíz y el espejo excluye `.claude/worktrees/` a cualquier profundidad:
  # el doctor daba cientos de «archivo del manifiesto ausente en la copia» que no eran fallos de nada.
  mes="$(date +%Y-%m)"; f="$SEDE/manifiestos/$mes.sha256"
  # La guarda del manifiesto no es el reloj sino su producto: si el archivo del mes ya existe, está hecho.
  if [ "$FORZAR" = 0 ] && [ -f "$f" ]; then
    log_info "manifiesto: $mes.sha256 ya existe; no toca (--forzar lo rehace)"; return 0
  fi
  log_section "manifiesto de sumas → $f"
  if [ "$SIMULAR" = 1 ]; then
    n="$(cd "$DOCS_ROOT" && find . \( -name .git -o -name node_modules -o -name .venv -o -name __pycache__ -o -name .quarto \
        -o -name site_libs -o -name _site -o -name _freeze -o -name .pytest_cache -o -name .ruff_cache -o -path ./.claude \
        -o -path '*/.claude/worktrees' \) -prune \
        -o -type f -print | wc -l)"
    log_info "(simulación) sumaría $n archivos de $DOCS_ROOT; copia sin lo sensible en $DATOS/manifiestos/$mes.sha256"
    return 0
  fi
  ( cd "$DOCS_ROOT" && find . \( -name .git -o -name node_modules -o -name .venv -o -name __pycache__ -o -name .quarto \
      -o -name site_libs -o -name _site -o -name _freeze -o -name .pytest_cache -o -name .ruff_cache -o -path ./.claude \
        -o -path '*/.claude/worktrees' \) -prune \
      -o -type f -print0 | sort -z | lento xargs -0 -r sha256sum ) > "$f.parcial"
  mv -- "$f.parcial" "$f"
  n="$(wc -l < "$f")"
  # la copia en meta no lleva las rutas sensibles (C6): sus nombres y sumas solo viven en el SSD
  mkdir -p -- "$DATOS/manifiestos"
  local filtro; filtro="$(mktemp)"
  sensibles_prefijos | while IFS= read -r s; do
    case "$s" in \**) printf '%s\n' "${s//\*/}" ;; *) printf '  ./%s/\n' "$s" ;; esac
  done > "$filtro"
  filtrar -v -F -f "$filtro" -- "$f" > "$DATOS/manifiestos/$mes.sha256"
  rm -f -- "$filtro"
  # verificación inmediata (10.5): una muestra del manifiesto contra el origen
  local mal
  mal="$(cd "$DOCS_ROOT" && { shuf -n "$MUESTRA_VERIFICAR" -- "$f" | lento sha256sum -c --quiet 2>/dev/null || [ $? -eq 1 ]; } | filtrar -c 'FAILED')"
  shopt -s nullglob
  local -a viejos=("$SEDE"/manifiestos/[0-9][0-9][0-9][0-9]-[0-9][0-9].sha256)
  shopt -u nullglob
  conservar_ultimos "$MANIFIESTOS_N" "${viejos[@]}"
  log_info "$n archivos sumados; muestra de $MUESTRA_VERIFICAR contra el origen: ${mal:-0} distintos (los que cambiaron en la corrida)"
  sello manifiesto "$n archivos; $mal distintos en la muestra"
}

# ── git: fsck y bundles ───────────────────────────────────────────────────────────────────────────────────────────
ruta_de() { case "$1" in \~/*) printf '%s\n' "$HOME/${1#\~/}" ;; /*) printf '%s\n' "$1" ;; *) printf '%s\n' "$DOCS_ROOT/$1" ;; esac; }

git_() {
  sede || return 0
  toca git 144 || return 0
  [ -f "$REPOS" ] || { log_error "falta $REPOS (python3 meta/generadores/workspace.py respaldos --aplicar)"; return 1; }
  local mes id rel remoto r estado n=0 fallas=0 bundles=0 tsv b
  mes="$(date +%Y-%m)"
  tsv="$(mktemp)"
  log_section "git fsck y bundles → $SEDE/git-bundles"
  while IFS=$'\t' read -r id rel remoto; do
    case "$id" in ''|\#*) continue ;; esac
    r="$(ruta_de "$rel")"; n=$((n + 1))
    if [ ! -e "$r/.git" ]; then printf '%s\t%s\tAUSENTE\n' "$id" "$rel" >> "$tsv"; fallas=$((fallas + 1)); continue; fi
    if [ "$SIMULAR" = 1 ]; then
      log_info "(simulación) fsck $rel$([ "$remoto" = no ] && printf ' + bundle %s-%s.bundle' "$id" "$mes")"; continue
    fi
    if lento git -C "$r" fsck --connectivity-only --no-dangling < /dev/null >/dev/null 2>&1; then estado=OK; else estado=FALLA; fallas=$((fallas + 1)); fi
    if [ "$remoto" = no ] && [ "$estado" = OK ] && git -C "$r" rev-parse --verify -q HEAD < /dev/null >/dev/null; then
      b="$SEDE/git-bundles/$id-$mes.bundle"
      if lento git -C "$r" bundle create "$b.parcial" --all < /dev/null >/dev/null 2>&1 \
          && git -C "$r" bundle verify "$b.parcial" < /dev/null >/dev/null 2>&1; then
        mv -- "$b.parcial" "$b"; bundles=$((bundles + 1)); estado="OK+bundle"
        shopt -s nullglob
        local -a previos=("$SEDE/git-bundles/$id"-[0-9][0-9][0-9][0-9]-[0-9][0-9].bundle)
        shopt -u nullglob
        conservar_ultimos "$BUNDLES_N" "${previos[@]}"
      else
        rm -f -- "$b.parcial"; estado="OK+bundle-FALLA"; fallas=$((fallas + 1))
      fi
    fi
    printf '%s\t%s\t%s\n' "$id" "$rel" "$estado" >> "$tsv"
  done < "$REPOS"
  if [ "$SIMULAR" = 1 ]; then rm -f -- "$tsv"; return 0; fi
  mv -- "$tsv" "$REG/git.tsv"; cp -- "$REG/git.tsv" "$SEDE/registro/git.tsv"
  log_info "$n repos · $bundles bundles · $fallas fallas (tabla en $REG/git.tsv)"
  sello git "$n repos; $bundles bundles; $fallas fallas"
  [ "$fallas" -eq 0 ] || return 2
}

# ── sqlite ────────────────────────────────────────────────────────────────────────────────────────────────────────
sqlite_() {
  sede || return 0
  toca sqlite 144 || return 0
  local volcado tsv rc=0
  volcado="$SEDE/sqlite/metadata-$(date +%F).sql.gz"
  binario="${volcado%.sql.gz}.db"             # copia de páginas (API backup): restaura tal cual, con las tablas FTS de Calibre (Fase 7, §2.2)
  log_section "SQLite: integridad y volcado de metadata.db"
  if [ "$SIMULAR" = 1 ]; then
    log_info "(simulación) integrity_check: $CALIBRE_DB, $DATAFW_DIR/catalog/*.sqlite, $PICTURES_DIR/digikam4.db, $KOREADER_STATS;"
    log_info "(simulación) quick_check (immutable): $ZOTERO_DB; volcado → $volcado; copia binaria → $binario"
    return 0
  fi
  tsv="$(mktemp)"
  lento "$CORE_PYTHON" - "$tsv" "$volcado" "$binario" "$CALIBRE_DB" "$ZOTERO_DB" "$KOREADER_STATS" "$PICTURES_DIR/digikam4.db" \
      "$DATAFW_DIR"/catalog/*.sqlite <<'PY' || rc=$?
import gzip, os, sqlite3, sys
tsv, volcado, binario, calibre, zotero, *otras = sys.argv[1:]

def uri(p, inmutable=False):
    with open(p, "rb") as f:
        cab = f.read(20)
    wal = len(cab) >= 20 and cab[18] == 2           # en WAL, «ro» podría crear -shm: se abre inmutable
    return f"file:{p}?mode=ro" + ("&immutable=1" if (wal or inmutable) else "")

filas, mal = [], 0
for p, pragma, inm in [(calibre, "integrity_check", False), (zotero, "quick_check", True)] + [(x, "integrity_check", False) for x in otras]:
    if not os.path.isfile(p):
        if p in (calibre, zotero):
            filas.append((p, pragma, "AUSENTE")); mal += 1
        continue
    try:
        c = sqlite3.connect(uri(p, inm), uri=True)
        r = c.execute(f"PRAGMA {pragma}").fetchone()[0]
        c.close()
    except sqlite3.Error as e:
        r = f"error: {e}"
    filas.append((p, pragma, r))
    mal += r != "ok"
with open(tsv, "w", encoding="utf-8") as f:
    for p, pragma, r in filas:
        f.write(f"{p}\t{pragma}\t{r}\n")
c = sqlite3.connect(uri(calibre), uri=True)
with gzip.open(volcado + ".parcial", "wt", encoding="utf-8") as g:
    for linea in c.iterdump():
        g.write(linea + "\n")
c.close()
os.replace(volcado + ".parcial", volcado)
# copia binaria con la API de respaldo (páginas coherentes aunque Calibre esté abierto); sqlite3 .dump no recrea las FTS5
src = sqlite3.connect(uri(calibre), uri=True)
dst = sqlite3.connect(binario + ".parcial")
src.backup(dst)
dst.close(); src.close()
ok = sqlite3.connect(f"file:{binario}.parcial?mode=ro&immutable=1", uri=True).execute("PRAGMA integrity_check").fetchone()[0]
if ok != "ok":
    sys.exit(2)
os.replace(binario + ".parcial", binario)
sys.exit(2 if mal else 0)
PY
  sed "s|$HOME/|~/|" "$tsv" > "$REG/sqlite.tsv"; rm -f -- "$tsv"
  cp -- "$REG/sqlite.tsv" "$SEDE/registro/sqlite.tsv"
  gzip -t -- "$volcado"                                    # verificación del volcado (10.5)
  shopt -s nullglob
  local -a volcados=("$SEDE"/sqlite/metadata-*.sql.gz) binarios=("$SEDE"/sqlite/metadata-*.db)
  shopt -u nullglob
  conservar_ultimos "$VOLCADOS_N" "${volcados[@]}"
  conservar_ultimos "$VOLCADOS_N" "${binarios[@]}"
  log_info "$(wc -l < "$REG/sqlite.tsv") bases revisadas; volcado $(du -h -- "$volcado" | cut -f1) en $volcado; copia binaria $(du -h -- "$binario" | cut -f1)"
  sello sqlite "$(awk -F'\t' '$3!="ok"{m++} END{print NR " bases; " m+0 " distintas de ok"}' "$REG/sqlite.tsv")"
  return "$rc"
}

# ── nube (copia 3a) ───────────────────────────────────────────────────────────────────────────────────────────────
nube_listo() {
  if [ ! -f "$RESTIC_ENV" ]; then
    log_info "la copia 3 espera la cuenta del autor: no existe $RESTIC_ENV (preservacion.md §2.3, §4.4); nada que hacer"
    return 1
  fi
  command -v restic >/dev/null || { log_error "restic no está en el PATH"; exit 1; }
  set -a
  # shellcheck source=/dev/null
  source "$RESTIC_ENV"
  set +a
  : "${RESTIC_REPOSITORY:?$RESTIC_ENV no define RESTIC_REPOSITORY}"
  return 0
}

expandir() {   # ARCHIVO: copia sin comentarios con $VARIABLE (solo [A-Z_]) expandidas desde el entorno ya cargado
  local linea var
  while IFS= read -r linea; do
    case "$linea" in ''|\#*) continue ;; esac
    while [[ "$linea" =~ \$([A-Z_][A-Z0-9_]*) ]]; do
      var="${BASH_REMATCH[1]}"
      [ -n "${!var:-}" ] || { log_error "expandir: $var vacía en $1"; return 1; }
      linea="${linea//\$$var/${!var}}"
    done
    printf '%s\n' "$linea"
  done < "$1"
}

nube() {
  nube_listo || return 0
  local inc exc
  inc="$(mktemp)"; exc="$(mktemp)"
  expandir "$INCLUIR_NUBE" | while IFS= read -r p; do [ -e "$p" ] && printf '%s\n' "$p"; done > "$inc"
  expandir "$EXCLUIR_NUBE" > "$exc"
  log_section "nube: restic backup de $(wc -l < "$inc") rutas (sin lo sensible ni el cliente)"
  local -a opc=(backup --files-from-verbatim "$inc" --exclude-file "$exc" --tag ecosistema --one-file-system)
  [ "$SIMULAR" = 1 ] && opc+=(--dry-run)
  lento restic "${opc[@]}"
  rm -f -- "$inc" "$exc"
  [ "$SIMULAR" = 1 ] || sello_sin_sede nube
}

nube_check() {
  nube_listo || return 0
  log_section "nube: restic check"
  if [ "$SIMULAR" = 1 ]; then log_info "(simulación) restic check; forget --prune en ene, abr, jul y oct"; return 0; fi
  local mes; mes="$(date +%m)"
  case "$mes" in 01|04|07|10)
    lento restic check --read-data-subset=10%
    lento restic forget --keep-daily 7 --keep-weekly 4 --keep-monthly 12 --keep-yearly 3 --prune ;;
  *) lento restic check ;;
  esac
  sello_sin_sede nube-check
}

sello_sin_sede() {   # la nube no necesita el SSD: sella en meta y, si está montado, también en la sede
  if ssd_montado; then SEDE="$(readlink -f -- "$RESPALDOS_DIR")"; mkdir -p -- "$SEDE/registro"; sello "$1"
  else
    mkdir -p -- "$REG"; date -u +%Y-%m-%dT%H:%M:%SZ > "$REG/$1.ultimo"; log_ok "sello $1.ultimo (SSD no montado: solo en $REG)"
  fi
}

# ── principal ─────────────────────────────────────────────────────────────────────────────────────────────────────
# ── verificar: que el respaldo no falle en silencio ───────────────────────────────────────────────────────────────
# El peor fallo de esta herramienta no es que una corrida dé error: es que deje de correr y nadie se entere. Pasa si
# una unidad apunta a un ejecutable que ya no existe (un renombre, una carpeta movida): systemd falla, el sello deja
# de actualizarse, y el disco parece respaldado durante semanas. `core/renombrar.py`, además, reescribe los textos
# pero NO los nombres de archivo, así que ese escenario es verosímil. Esto lo detecta en un segundo, y no depende de
# que nadie haya leído una advertencia. No escribe nada. Sale 2 si falta un ejecutable, 1 si solo hay sellos
# vencidos, 0 si todo está en pie.
UNIDADES="respaldo-documents:espejo integridad-manifiesto:manifiesto integridad-git:git
          integridad-sqlite:sqlite respaldo-nube:nube respaldo-nube-check:nube-check"
# Horas de (aviso, vencido) por sello; las mismas que vigila el doctor en P01–P06.
UMBRALES="espejo:24:72 manifiesto:840:1680 git:840:1680 sqlite:192:384 nube:192:384 nube-check:840:1680"

unidad_de() {   # NOMBRE de sello → nombre de la unidad que lo escribe
  local u
  for u in $UNIDADES; do [ "${u##*:}" = "$1" ] && { printf '%s\n' "${u%%:*}"; return 0; }; done
  printf '%s\n' "$1"
}

# ── instalar y desinstalar las unidades ───────────────────────────────────────────────────────────────────────────
# Hasta el 2026-12-07 las seis unidades vivían SOLO como archivos sueltos en ~/.config/systemd/user: no estaban en
# ningún repo, así que no se podían revisar en un diff ni reponer en una máquina nueva. El programa que hace las
# copias era el único del ecosistema sin copia de sí mismo. Ahora las plantillas viven en systemd/*.in y la unidad
# instalada es un producto: no se edita a mano (N 7.2), se corrige la plantilla y se vuelve a instalar.
# Solo se le habla a systemd si las unidades son las de verdad. Con SYSTEMD_UNIDADES_DIR apuntando a otro sitio
# —las pruebas, o un render para ver el diff antes de escribir— un «enable --now» actuaría sobre las unidades REALES
# de la máquina, que no son las que se acaban de escribir. Pasó el 2026-12-07: renderizar a un directorio aparte
# deshabilitó de verdad dos timers. Rendir y mandar son dos cosas, y aquí se separan.
systemd_de_verdad() {
  [ "$SYSTEMD_UNIDADES_DIR" = "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user" ] \
    && command -v systemctl >/dev/null 2>&1
}

apagada() {   # 0 si la unidad se instala pero no se habilita
  local u
  for u in ${APAGADAS:-}; do [ "$u" = "$1" ] && return 0; done
  return 1
}

programa_con_especificador() {   # la ruta del programa como la escribe una unidad: %h en vez de la carpeta literal
  case "$AQUI" in
    "$HOME"/*) printf '%%h/%s\n' "${AQUI#"$HOME"/}" ;;
    *) log_warn "el programa vive fuera de la carpeta de inicio: la unidad llevará su ruta literal (N 5.1)"
       printf '%s\n' "$AQUI" ;;
  esac
}

renderizar() {   # PLANTILLA → salida estándar, con los tokens resueltos
  sed -e "s|@WAQAYCHAY@|$(programa_con_especificador)|g" \
      -e "s|@CAL_ESPEJO@|$CAL_ESPEJO|g" \
      -e "s|@CAL_INTEGRIDAD@|$CAL_INTEGRIDAD|g" \
      -e "s|@CAL_NUBE_CHECK@|$CAL_NUBE_CHECK|g" \
      -e "s|@CAL_NUBE@|$CAL_NUBE|g" \
      -e "s|@RETRASO@|$RETRASO_AZAR|g" \
      -- "$1"
}

instalar() {
  local u n suf plantilla destino="$SYSTEMD_UNIDADES_DIR" encender="" apagar="" escritas=0
  log_section "instalar las unidades en $destino"
  [ -d "$AQUI/systemd" ] || { log_error "no encuentro las plantillas en $AQUI/systemd"; return 1; }
  for u in $UNIDADES; do
    n="${u%%:*}"
    if apagada "$n"; then apagar="$apagar $n.timer"; else encender="$encender $n.timer"; fi
    for suf in service timer; do
      plantilla="$AQUI/systemd/$n.$suf.in"
      [ -f "$plantilla" ] || { log_error "falta la plantilla $plantilla"; return 1; }
      if [ "$SIMULAR" = 1 ] || [ "$APLICAR" = 0 ]; then
        log_info "(simulación) $destino/$n.$suf ← $n.$suf.in"
        continue
      fi
      mkdir -p -- "$destino"
      renderizar "$plantilla" > "$destino/$n.$suf.parcial"
      # Autocomprobación de la N 5.1: si la carpeta de inicio se colase literal en una unidad, el paquete no sería
      # reponible en otra máquina ni con otro usuario. Se detecta aquí, no en la siguiente máquina.
      if grep -qF -- "$HOME" "$destino/$n.$suf.parcial"; then
        log_error "$n.$suf: la unidad renderizada lleva la carpeta de inicio literal; no la instalo (N 5.1)"
        rm -f -- "$destino/$n.$suf.parcial"; return 2
      fi
      mv -- "$destino/$n.$suf.parcial" "$destino/$n.$suf"
      escritas=$((escritas+1))
    done
  done
  if [ "$SIMULAR" = 1 ] || [ "$APLICAR" = 0 ]; then
    log_info "(simulación) habilitaría:$encender"
    [ -n "$apagar" ] && log_info "(simulación) dejaría apagadas a propósito:$apagar"
    log_info "nada se escribió; repita con --aplicar"
    return 0
  fi
  if ! systemd_de_verdad; then
    log_warn "las unidades se escribieron en $destino, que no es la carpeta real: no toco systemd"
    log_ok "$escritas archivos de unidad escritos (sin habilitar: no es la carpeta real)"
    return 0
  fi
  systemctl --user daemon-reload
  # shellcheck disable=SC2086
  [ -n "$encender" ] && systemctl --user enable --now $encender
  # Desactivar lo apagado no es cosmético: si una vez estuvo habilitado, instalar sin más lo dejaría corriendo
  # contra la decisión del autor. El instalador impone el estado declarado, no solo los archivos.
  # shellcheck disable=SC2086
  [ -n "$apagar" ] && systemctl --user disable --now $apagar 2>/dev/null || true
  log_ok "$escritas archivos de unidad escritos · habilitados:$encender"
  [ -n "$apagar" ] && log_info "apagados a propósito (APAGADAS):$apagar"
  log_info "un timer no corre por instalarlo: espera su calendario. Para probar ya: systemctl --user start <unidad>.service"
  return 0
}

desinstalar() {
  local u n suf destino="$SYSTEMD_UNIDADES_DIR" borradas=0 timers=""
  log_section "desinstalar las unidades de $destino"
  for u in $UNIDADES; do n="${u%%:*}"; timers="$timers $n.timer"; done
  if [ "$SIMULAR" = 1 ] || [ "$APLICAR" = 0 ]; then
    log_info "(simulación) detendría y borraría:$timers (y sus .service)"
    log_info "nada se tocó; repita con --aplicar"
    return 0
  fi
  if ! systemd_de_verdad; then
    log_warn "$destino no es la carpeta real de unidades: no toco systemd, solo borro los archivos de ahí"
  else
    # shellcheck disable=SC2086
    systemctl --user disable --now $timers 2>/dev/null || true
  fi
  for u in $UNIDADES; do
    n="${u%%:*}"
    for suf in service timer; do
      [ -f "$destino/$n.$suf" ] && { rm -- "$destino/$n.$suf"; borradas=$((borradas+1)); }
    done
  done
  systemd_de_verdad && systemctl --user daemon-reload
  log_ok "$borradas archivos de unidad borrados; las copias ya no se hacen solas"
  return 0
}

diario_saltos() {   # NOMBRE EPOCH: cuántas veces systemd saltó esa unidad por condición desde ese instante
  local u; u="$(unidad_de "$1")"
  command -v journalctl >/dev/null 2>&1 || return 1
  journalctl --user -u "$u.service" --since "@$2" --no-pager 2>/dev/null | grep -ci 'unmet condition' || true
}

verificar() {
  local estado=0 u nombre orden exe ahora t edad aviso vencido hab act prox
  log_section "verificar"
  ahora="$(date +%s)"

  for u in $UNIDADES; do
    nombre="${u%%:*}"; orden="${u##*:}"
    local unidad="$SYSTEMD_USUARIO_DIR/$nombre.service"
    if [ ! -f "$unidad" ]; then log_warn "$nombre: no hay unidad instalada"; [ "$estado" -lt 1 ] && estado=1; continue; fi
    exe="$(sed -n 's/^ExecStart=\([^ ]*\).*/\1/p' "$unidad" | head -1)"
    exe="${exe//%h/$HOME}"
    if [ -z "$exe" ]; then log_error "$nombre: la unidad no declara ExecStart"; estado=2; continue; fi
    if [ ! -x "$exe" ]; then
      log_error "$nombre: ExecStart apunta a un ejecutable que no existe o no se puede ejecutar: $exe"
      log_error "  → el respaldo «$orden» NO está corriendo, y no avisa. Corrija la unidad y pruebe con: systemctl --user start $nombre.service"
      estado=2; continue
    fi
    # Un .service correcto no basta: lo que lo dispara es su .timer, y un timer puede estar deshabilitado, enmascarado
    # o recién instalado sin haber corrido nunca. Eso no se ve hasta que el sello envejece —hasta 35 días con el
    # mensual— y entretanto «instalado» se confunde con «funcionando».
    # Solo se consulta a systemd si las unidades son las de verdad: con SYSTEMD_USUARIO_DIR apuntando a otro sitio
    # (las pruebas), preguntar por el estado del timer leería la máquina real y el aislamiento se perdería.
    if [ "$SYSTEMD_USUARIO_DIR" = "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user" ] && command -v systemctl >/dev/null 2>&1; then
      hab="$(systemctl --user is-enabled "$nombre.timer" 2>/dev/null || true)"
      act="$(systemctl --user is-active "$nombre.timer" 2>/dev/null || true)"
      if apagada "$nombre"; then
        log_info "$nombre.timer: apagado a propósito (${hab:-sin instalar}/${act:-inactivo}); «$orden» no se dispara solo"
        continue
      fi
      if [ "$hab" != "enabled" ] || [ "$act" != "active" ]; then
        log_error "$nombre.timer: ${hab:-sin instalar}/${act:-inactivo}, así que «$orden» NO se va a disparar solo"
        estado=2; continue
      fi
      prox="$(systemctl --user show "$nombre.timer" -p NextElapseUSecRealtime --value 2>/dev/null)"
      [ -n "$prox" ] && [ "$prox" != "n/a" ] && log_ok "$nombre → $exe · próxima: $prox" && continue
    fi
    log_ok "$nombre → $exe"
  done

  for u in $UMBRALES; do
    nombre="${u%%:*}"; aviso="$(printf '%s' "$u" | cut -d: -f2)"; vencido="$(printf '%s' "$u" | cut -d: -f3)"
    if [ ! -f "$REG/$nombre.ultimo" ]; then
      if [ "$nombre" = "nube" ] || [ "$nombre" = "nube-check" ]; then
        # No es fallo —la copia 3a espera la cuenta del autor— pero tampoco es «todo bien»: mientras no exista, las
        # dos copias que hay viven en la misma casa, y un robo, un incendio o un cifrado se las lleva juntas.
        log_warn "$nombre: NUNCA ha corrido: no hay ninguna copia fuera de casa (apagada por decisión del autor)"
        [ "$estado" -lt 1 ] && estado=1
      else
        log_error "$nombre: nunca ha corrido y no hay sello"; estado=2
      fi
      continue
    fi
    t="$(date -d "$(cat -- "$REG/$nombre.ultimo")" +%s 2>/dev/null || echo 0)"
    edad=$(( (ahora - t) / 3600 ))
    if [ "$edad" -lt "$aviso" ]; then
      log_ok "$nombre: sello de hace ${edad} h"
      continue
    fi
    # Un sello viejo tiene dos causas que piden lo contrario: la tarea está rota (hay que arreglar la unidad) o
    # systemd la SALTÓ porque el disco no estaba puesto (hay que enchufarlo). Se ven igual en el sello y sistemd
    # cuenta la saltada como éxito, así que se mira el diario: el 2026-12-01 el manifiesto mensual se saltó por
    # `ConditionPathIsMountPoint` y nadie se enteró en 36 días. Y como la cadencia es mensual, perder la ventana
    # cuesta hasta el mes siguiente, no un día.
    porque=""
    if saltos="$(diario_saltos "$nombre" "$t")" && [ -n "$saltos" ]; then
      local veces; [ "$saltos" = 1 ] && veces="una vez" || veces="$saltos veces"
      porque=" · systemd la saltó $veces desde entonces porque el disco no estaba puesto: enchúfelo y corra «respaldar.sh $nombre»"
    elif [ "$edad" -ge "$vencido" ]; then
      porque=" · sin rastro de que se saltara: revise la unidad con «systemctl --user status $(unidad_de "$nombre").service»"
    fi
    if [ "$edad" -ge "$vencido" ]; then
      log_error "$nombre: último sello hace ${edad} h (vencido a las ${vencido} h)${porque}"; estado=2
    else
      log_warn "$nombre: último sello hace ${edad} h (aviso a las ${aviso} h)${porque}"; [ "$estado" -lt 1 ] && estado=1
    fi
  done

  case "$estado" in
    0) log_ok "las seis unidades en pie, ningún sello vencido y la copia 3a al día" ;;
    1) log_warn "nada roto, pero hay avisos arriba: léalos, porque un respaldo que avisa y nadie mira es uno que no existe" ;;
    *) log_error "HAY RESPALDOS QUE NO ESTÁN CORRIENDO" ;;
  esac
  return "$estado"
}

main() {
  local cmd=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run|--simular) SIMULAR=1 ;;
      --forzar) FORZAR=1 ;;
      -h|--help) uso; exit 0 ;;
      --aplicar) APLICAR=1 ;;
      espejo|manifiesto|git|sqlite|nube|nube-check|verificar|instalar|desinstalar)
        [ -z "$cmd" ] || { uso >&2; exit 1; }; cmd="$1" ;;
      *) log_error "argumento desconocido: $1"; uso >&2; exit 1 ;;
    esac
    shift
  done
  [ -n "$cmd" ] || { uso >&2; exit 1; }
  INICIO=$SECONDS; INICIO_EPOCH="$(date +%s)"
  [ "$SIMULAR" = 1 ] && log_info "simulación: nada se escribe, nada se borra, nada se sella"
  case "$cmd" in
    verificar) verificar ;;
    espejo) espejo ;;
    manifiesto) manifiesto ;;
    git) git_ ;;
    sqlite) sqlite_ ;;
    nube) nube ;;
    nube-check) nube_check ;;
    instalar) instalar ;;
    desinstalar) desinstalar ;;
  esac
}

main "$@"
