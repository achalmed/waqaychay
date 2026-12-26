#!/usr/bin/env bash
# waqaychay/bin/respaldar.sh — copia e integridad del ecosistema en la sede única $RESPALDOS_DIR (preservacion.md §4)
# La identidad va en la línea 1 tras el shebang (N 1.1, RQ-IDN-01) y las banderas justo después, antes de la ayuda:
# así el bloque de ayuda puede crecer sin empujar el `set` fuera de las 20 primeras líneas que pide la N 5.12.
set -euo pipefail
umask 077
#
# Uso: respaldar.sh [--dry-run] <espejo|manifiesto|git|sqlite|nube|nube-check|verificar|datos|instalar|desinstalar>
#      respaldar.sh [--dry-run] <programa|rotar|comprobar> ID
#      respaldar.sh ajustar COPIA [--hora HH:MM] [--guardar N] [--encender|--apagar] [--aplicar]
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
#   datos       lo mismo que `verificar`, más la papelera y los repos sin remoto, en JSON con versión, para la
#               ventana (studio/); solo lee y sale 0 aunque falte todo (un sello ausente es un dato, no un error)
#   instalar    pone las unidades desde systemd/*.in (simula sin --aplicar); no habilita las de APAGADAS
#   desinstalar las detiene y las borra (simula sin --aplicar)
#   programa    la copia de un programa externo (programas.tsv): corre SU guion, comprueba lo que dejó y sella
#   rotar       borra las copias de ese programa que pasaron de sus días; nunca deja menos de tres
#   comprobar   vuelve a leer la última copia de ese programa y coteja sus sumas; no escribe
#   ajustar     la hora, cuánto se guarda y si corre sola, de una copia propia o de un programa (simula sin --aplicar)
#   --forzar    corre aunque la guarda de periodo diga que ya se hizo (manifiesto, git, sqlite)
#   --aplicar   con instalar, desinstalar o ajustar: hacerlo de verdad (sin él, simulan)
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
PROGRAMAS="$DATOS/programas.tsv"                           # las copias de programas externos: qué guion, dónde y cuánto
AJUSTES="$DATOS/ajustes.txt"                               # CLAVE=valor; lo escribe `ajustar`
# Los ajustes del autor se LEEN, no se ejecutan (`source` correría lo que hubiera dentro): solo estas claves y solo
# si tienen la forma esperada. Lo que falte o esté mal escrito se queda en el valor de siempre.
ajuste() {   # CLAVE POR_OMISION PATRON
  local v=""
  [ -f "$AJUSTES" ] && v="$(sed -n "s/^$1=//p" "$AJUSTES" | tail -1)"
  if [[ "$v" =~ ^($3)$ ]]; then printf '%s\n' "$v"; else printf '%s\n' "$2"; fi
}
RE_HORA='([01][0-9]|2[0-3]):[0-5][0-9]'
RE_CUANTO='[1-9][0-9]{0,2}'
PAPELERA_DIAS="$(ajuste PAPELERA_DIAS 30 "$RE_CUANTO")"
VOLCADOS_N="$(ajuste VOLCADOS_N 8 "$RE_CUANTO")"
BUNDLES_N="$(ajuste BUNDLES_N 2 "$RE_CUANTO")"
MANIFIESTOS_N="$(ajuste MANIFIESTOS_N 12 "$RE_CUANTO")"
PROGRAMA_MINIMO=3                                          # copias de un programa que la rotación nunca toca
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
SYSTEMD_UNIDADES_DIR="${SYSTEMD_UNIDADES_DIR:-$SYSTEMD_USUARIO_DIR}"      # dónde se escriben; otro sitio, para ver un render
CAL_ESPEJO="${CAL_ESPEJO:-*-*-* $(ajuste HORA_ESPEJO 05:00 "$RE_HORA"):00}"
CAL_INTEGRIDAD="${CAL_INTEGRIDAD:-*-*-* $(ajuste HORA_INTEGRIDAD 06:00 "$RE_HORA"):00}"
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

json_cadena() {   # escapa lo imprescindible de JSON (para `datos`): sin jq y sin python
  local s="${1-}"
  s="${s//\\/\\\\}"; s="${s//\"/\\\"}"
  s="${s//$'\n'/\\n}"; s="${s//$'\r'/\\r}"; s="${s//$'\t'/\\t}"
  printf '"%s"' "$s"
}

# RESPALDAR_PRUEBA_MONTADO=1 solo lo fijan las pruebas (respaldos/tests): un directorio temporal hace de SSD montado.
ssd_montado() { [ "${RESPALDAR_PRUEBA_MONTADO:-0}" = 1 ] || mountpoint -q -- "$ARCHDISK_DIR"; }

# `sede_leer` solo resuelve y no crea nada: la usa `datos`, que tiene que poder mirar el estado con el SSD
# desenchufado sin dejar carpetas detrás. `sede` es la de siempre: la misma comprobación, y además la prepara.
sede_leer() {   # fija SEDE si el SSD está montado y la sede vive en él; 1 sin montar, 2 fuera del SSD. No escribe
  ssd_montado || return 1
  SEDE="$(readlink -f -- "$RESPALDOS_DIR")"
  case "$SEDE/" in "$(readlink -f -- "$ARCHDISK_DIR")"/*) ;; *) return 2 ;; esac
  return 0
}

sede() {   # la sede resuelta y preparada, solo si el SSD está montado y la sede vive en él
  local rc=0
  sede_leer || rc=$?
  case "$rc" in
    1) log_warn "SSD no montado en $ARCHDISK_DIR: sin copia y sin sello (el doctor avisará por P01–P04)"; return 1 ;;
    2) log_error "RESPALDOS_DIR ($SEDE) no está dentro de $ARCHDISK_DIR"; exit 1 ;;
  esac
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
    "$SEDE"/*)
      # Las copias de un programa: solo las que `copias_de` reconoce por su nombre con fecha, en la carpeta declarada.
      if [ -z "${P_DIR:-}" ] || [ "$(dirname -- "$p")" != "$P_DIR" ] || ! fecha_de_copia "$(basename -- "$p")" >/dev/null; then
        log_error "rotación: me niego a borrar lo que no es una copia declarada: $p"; return 1
      fi ;;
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
    # La lista de programas instalados, para rehacer el equipo si no hay copia del sistema entero. Un inventario que
    # falla no invalida el espejo.
    CLONAR_SISTEMA_DIR="$SEDE/sistema" bash "$AQUI/bin/clonar.sh" inventario >> "$LOG_SSD" 2>&1 || log_warn "no se pudo escribir el inventario de programas"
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

# ── las copias de programas externos ──────────────────────────────────────────────────────────────────────────────
# Un programa con base de datos sabe volcarse a sí mismo mejor que nadie: aquí NO se reimplementa su volcado. Lo que se
# trae es lo que cada uno repetía a su manera, o no tenía: la hora, los días que se guarda, la comprobación, el sello y
# que se vea si dejó de correr. Se declaran en $DATOS/programas.tsv (privado: nombra lo que corre el autor), separados
# por tabuladores y sin campos vacíos («-» es «nada»):
#   id  unidad  orden  destino  patron  hora  guarda  estado  simular
#   orden    el guion y sus argumentos, relativo a $DOCS_ROOT · destino  carpeta relativa a $RESPALDOS_DIR
#   patron   el nombre de cada copia, con @ en lugar de AAAA-MM-DD_HHMM
#   guarda   días; 0 = la rota el propio programa · estado  encendida|apagada · simular  bandera con que simula, o «-»
PROGRAMAS_IDS=""

programa_leer() {   # ID → P_*; 1 si no está declarado o su línea no es de fiar
  local id unidad orden destino patron hora guarda estado simular
  P_ID=""; P_DIR=""
  [ -f "$PROGRAMAS" ] || return 1
  while IFS=$'\t' read -r id unidad orden destino patron hora guarda estado simular || [ -n "$id" ]; do
    [ "$id" = "$1" ] || continue
    [[ "$id" =~ ^[a-z][a-z0-9-]*$ && "$unidad" =~ ^[a-z][a-z0-9-]*$ && "$hora" =~ ^${RE_HORA}$ ]] || return 1
    [[ "$guarda" =~ ^(0|${RE_CUANTO})$ && "$estado" =~ ^(encendida|apagada)$ && "$patron" == *@* ]] || return 1
    case "/$destino/" in */../* | *//* | */./*) return 1 ;; esac
    P_ID="$id"; P_UNIDAD="$unidad"; P_ORDEN="$orden"; P_DESTINO="$destino"; P_PATRON="$patron"; P_HORA="$hora"
    P_GUARDA="$guarda"; P_ESTADO="$estado"; P_SIMULAR="${simular:--}"
    return 0
  done < "$PROGRAMAS"
  return 1
}

es_programa() { case " $PROGRAMAS_IDS " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }

cargar_programas() {   # los suma a UNIDADES, UMBRALES y APAGADAS: desde ahí los tratan las mismas funciones que a las propias
  local id
  [ -f "$PROGRAMAS" ] || return 0
  while IFS=$'\t' read -r id _ || [ -n "$id" ]; do
    case "$id" in '' | \#*) continue ;; esac
    if [[ " espejo manifiesto git sqlite nube nube-check $PROGRAMAS_IDS " == *" $id "* ]] || ! programa_leer "$id"; then
      log_warn "programas.tsv: la línea de «$id» está mal escrita o repetida; se omite"; continue
    fi
    PROGRAMAS_IDS="${PROGRAMAS_IDS:+$PROGRAMAS_IDS }$id"
    UNIDADES="$UNIDADES $P_UNIDAD:$id"
    UMBRALES="$UMBRALES $id:30:72"
    [ "$P_ESTADO" = apagada ] && APAGADAS="${APAGADAS:-} $P_UNIDAD"
  done < "$PROGRAMAS"
  return 0
}

fecha_de_copia() {   # NOMBRE → «AAAA-MM-DD HH:MM» si es una copia de P_PATRON; 1 si no lo es (lo etiquetado a mano no lo es)
  local antes="${P_PATRON%%@*}" despues="${P_PATRON#*@}" m
  [[ "$1" == "$antes"*"$despues" ]] || return 1
  m="${1#"$antes"}"; m="${m%"$despues"}"
  [[ "$m" =~ ^([0-9]{4}-[0-9]{2}-[0-9]{2})_([0-2][0-9])([0-5][0-9])$ ]] || return 1
  printf '%s %s:%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}"
}

copias_de() {   # → COPIAS (rutas, de la más vieja a la más nueva), SUELTAS (lo demás) y P_DIR; necesita SEDE y P_*
  local f
  COPIAS=(); SUELTAS=0
  P_DIR="$(readlink -m -- "$SEDE/$P_DESTINO")"
  case "$P_DIR" in "$SEDE"/*) ;; *) log_error "$P_ID: su carpeta sale de la sede"; P_DIR=""; return 1 ;; esac
  [ -d "$P_DIR" ] || return 0
  for f in "$P_DIR"/*; do
    [ -e "$f" ] || continue
    if fecha_de_copia "$(basename -- "$f")" >/dev/null && [ ! -L "$f" ]; then COPIAS+=("$f"); else SUELTAS=$((SUELTAS + 1)); fi
  done
}

caducadas() {   # DIAS → las copias que se irían: anteriores al corte y nunca entre las PROGRAMA_MINIMO últimas
  local dias="$1" corte i f
  [ "$dias" -gt 0 ] || return 0
  corte="$(date -d "$dias days ago" +%F)"
  for ((i = 0; i < ${#COPIAS[@]} - PROGRAMA_MINIMO; i++)); do
    f="$(fecha_de_copia "$(basename -- "${COPIAS[$i]}")")"
    if [[ "${f%% *}" < "$corte" ]]; then printf '%s\n' "${COPIAS[$i]}"; fi
  done
}

comprobar_copia() {   # RUTA: que la copia se pueda leer entera (sus SHA256SUMS, o el propio comprimido); 1 si no
  local c="$1"
  if [ -d "$c" ]; then
    [ -s "$c/SHA256SUMS" ] || { log_error "$(basename -- "$c"): no trae SHA256SUMS, así que no se puede comprobar"; return 1; }
    ( cd -- "$c" && lento sha256sum -c --quiet SHA256SUMS ) || { log_error "$(basename -- "$c"): hay sumas que no cuadran"; return 1; }
  else
    [ -s "$c" ] || { log_error "$(basename -- "$c"): está vacía"; return 1; }
    case "$c" in *.gz | *.tgz) lento gzip -t -- "$c" || { log_error "$(basename -- "$c"): el comprimido está dañado"; return 1; } ;; esac
  fi
}

exigir_programa() {
  if ! es_programa "$1" || ! programa_leer "$1"; then
    log_error "«$1» no está en $PROGRAMAS${PROGRAMAS_IDS:+; hay: $PROGRAMAS_IDS}"; return 1
  fi
}

programa() {
  exigir_programa "$1" || return 1
  local -a partes; local exe ultima antes rc=0
  read -r -a partes <<< "$P_ORDEN"
  exe="${partes[0]}"; case "$exe" in /*) ;; *) exe="$DOCS_ROOT/$exe" ;; esac
  log_section "copia de $P_ID → $RESPALDOS_DIR/$P_DESTINO"
  [ -x "$exe" ] || { log_error "$P_ID: su guion no existe o no se puede ejecutar: $exe"; return 2; }
  if [ "$SIMULAR" = 1 ]; then
    if [ "$P_SIMULAR" = - ]; then log_info "(simulación) correría $exe"
    else ( cd -- "$(dirname -- "$exe")" && "$exe" "$P_SIMULAR" ) || return 2; fi
    return 0
  fi
  antes=""; if sede_leer; then copias_de && [ "${#COPIAS[@]}" -gt 0 ] && antes="${COPIAS[-1]}"; fi
  ( cd -- "$(dirname -- "$exe")" && "$exe" "${partes[@]:1}" ) || rc=$?
  [ "$rc" -eq 0 ] || { log_error "$P_ID: su guion salió $rc; no se sella"; return 2; }
  sede || { log_error "$P_ID: el disco no está puesto; no se sella"; return 2; }
  copias_de || return 2
  ultima=""; [ "${#COPIAS[@]}" -gt 0 ] && ultima="${COPIAS[-1]}"
  # Un guion que sale 0 sin dejar nada es el fallo que nadie ve: sin copia NUEVA no hay sello.
  if [ -z "$ultima" ] || [ "$ultima" = "$antes" ]; then
    log_error "$P_ID: su guion salió bien pero no dejó una copia nueva en $P_DIR; no se sella"; return 2
  fi
  comprobar_copia "$ultima" || return 2
  sello "$P_ID" "$(basename -- "$ultima"); $(du -sh -- "$ultima" | cut -f1)"
}

comprobar() {
  exigir_programa "$1" || return 1
  sede_leer || { log_warn "el disco no está puesto: no hay nada que comprobar"; return 1; }
  copias_de || return 2
  [ "${#COPIAS[@]}" -gt 0 ] || { log_error "$P_ID: no hay ninguna copia en $P_DIR"; return 2; }
  log_section "comprobar la última copia de $P_ID"
  comprobar_copia "${COPIAS[-1]}" || return 2
  log_ok "$(basename -- "${COPIAS[-1]}"): se lee entera y sus sumas cuadran"
}

rotar() {
  exigir_programa "$1" || return 1
  sede_leer || { log_warn "el disco no está puesto: no se rota nada"; return 0; }
  copias_de || return 2
  if [ "$P_GUARDA" = 0 ]; then log_info "$P_ID: sus copias las rota su propio guion"; return 0; fi
  local n=0 f
  local -a fuera=()
  mapfile -t fuera < <(caducadas "$P_GUARDA")
  for f in "${fuera[@]}"; do borrar_rotado "$f" || return 2; n=$((n + 1)); done
  log_info "$P_ID: $n copias de más de $P_GUARDA días; quedan $((${#COPIAS[@]} - n))"
}

# Quién más manda en una unidad: un reemplazo de systemd (`<unidad>.timer.d/*.conf`) que fija la hora o la rotación, como
# el que puede escribir la pantalla del propio programa. Con dos dueños gana el reemplazo y lo que se ajuste aquí no
# tendría efecto: se dice, en vez de aceptar un ajuste que no rige.
otro_dueno() {   # UNIDAD → la ruta del reemplazo, o nada
  local f
  for f in "$SYSTEMD_USUARIO_DIR/$1.timer.d"/*.conf "$SYSTEMD_USUARIO_DIR/$1.service.d"/*.conf; do
    [ -f "$f" ] && grep -qE '^(OnCalendar|ExecStartPost|ExecStart)=' "$f" && { printf '%s\n' "$f"; return 0; }
  done
  return 0
}

# ── ajustar ───────────────────────────────────────────────────────────────────────────────────────────────────────
ajustes_de() {   # ORDEN → A_HORA, A_GUARDA, A_QUE (qué se cuenta), A_CLAVE_HORA, A_CLAVE_GUARDA; 1 si no se ajusta
  A_CLAVE_HORA=HORA_INTEGRIDAD; A_HORA="${CAL_INTEGRIDAD#* }"
  case "$1" in
    espejo) A_CLAVE_HORA=HORA_ESPEJO; A_HORA="${CAL_ESPEJO#* }"
            A_CLAVE_GUARDA=PAPELERA_DIAS; A_GUARDA="$PAPELERA_DIAS"; A_QUE="días de papelera" ;;
    manifiesto) A_CLAVE_GUARDA=MANIFIESTOS_N; A_GUARDA="$MANIFIESTOS_N"; A_QUE="manifiestos mensuales" ;;
    git) A_CLAVE_GUARDA=BUNDLES_N; A_GUARDA="$BUNDLES_N"; A_QUE="bundles por repo" ;;
    sqlite) A_CLAVE_GUARDA=VOLCADOS_N; A_GUARDA="$VOLCADOS_N"; A_QUE="volcados" ;;
    *) es_programa "$1" && programa_leer "$1" || return 1
       A_CLAVE_HORA=""; A_CLAVE_GUARDA=""; A_HORA="$P_HORA"; A_GUARDA="$P_GUARDA"; A_QUE="días" ;;
  esac
  A_HORA="${A_HORA:0:5}"
}

escribir_ajuste() {   # CLAVE VALOR
  local t; t="$(mktemp "$AJUSTES.XXXXXX")"
  { [ -f "$AJUSTES" ] && filtrar -v "^$1=" "$AJUSTES"
    [ -f "$AJUSTES" ] || printf '# Los ajustes de Waqaychay; los escribe «respaldar.sh ajustar».\n'
    printf '%s=%s\n' "$1" "$2"; } > "$t"
  mv -- "$t" "$AJUSTES"
}

ajustar() {   # ORDEN; lee NUEVA_HORA, NUEVA_GUARDA y NUEVO_ESTADO
  local o="$1" u dueno f
  if ! ajustes_de "$o"; then
    log_error "«$o» no se ajusta desde aquí (se ajustan: espejo manifiesto git sqlite${PROGRAMAS_IDS:+ $PROGRAMAS_IDS})"; return 1
  fi
  [ -n "$NUEVA_HORA$NUEVA_GUARDA$NUEVO_ESTADO" ] || { log_error "diga qué ajustar: --hora, --guardar, --encender o --apagar"; return 1; }
  [[ -z "$NUEVA_HORA" || "$NUEVA_HORA" =~ ^${RE_HORA}$ ]] || { log_error "la hora va como HH:MM, de 00:00 a 23:59: «$NUEVA_HORA»"; return 1; }
  [[ -z "$NUEVA_GUARDA" || "$NUEVA_GUARDA" =~ ^${RE_CUANTO}$ ]] || { log_error "cuánto guardar va de 1 a 999: «$NUEVA_GUARDA»"; return 1; }
  u="$(unidad_de "$o")"
  if es_programa "$o"; then
    if [ "$P_GUARDA" = 0 ] && [ -n "$NUEVA_GUARDA" ]; then
      log_error "$o: sus copias las rota su propio guion; cuánto guardar se cambia ahí"; return 1
    fi
    dueno="$(otro_dueno "$u")"
    if [ -n "$dueno" ] && [ -n "$NUEVA_HORA$NUEVA_GUARDA" ]; then
      log_error "$o: la hora y la rotación las fija hoy $dueno, y lo que se ajuste aquí no regiría. Quite ese archivo o cámbielo donde se escribió"; return 1
    fi
  elif [ -n "$NUEVO_ESTADO" ]; then
    log_error "«$o» es una copia propia: no se apaga desde aquí"; return 1
  fi
  log_section "ajustar $o"
  [ -n "$NUEVA_HORA" ] && log_info "hora: $A_HORA → $NUEVA_HORA$([ "$A_CLAVE_HORA" = HORA_INTEGRIDAD ] && printf ' (la comparten manifiesto, git y sqlite)')"
  [ -n "$NUEVA_GUARDA" ] && log_info "guardar: $A_GUARDA → $NUEVA_GUARDA $A_QUE"
  [ -n "$NUEVO_ESTADO" ] && log_info "estado: $P_ESTADO → $NUEVO_ESTADO"
  if [ -n "$NUEVA_GUARDA" ] && es_programa "$o" && sede_leer && copias_de; then
    while IFS= read -r f; do log_info "la próxima corrida programada borraría $(basename -- "$f")"; done < <(caducadas "$NUEVA_GUARDA")
  fi
  if [ "$SIMULAR" = 1 ] || [ "$APLICAR" = 0 ]; then log_info "nada se escribió; repita con --aplicar"; return 0; fi
  mkdir -p -- "$DATOS"
  if es_programa "$o"; then
    f="$(mktemp "$PROGRAMAS.XXXXXX")"
    awk -F'\t' -v OFS='\t' -v id="$o" -v h="$NUEVA_HORA" -v g="$NUEVA_GUARDA" -v e="$NUEVO_ESTADO" \
      '$1 == id { if (h != "") $6 = h; if (g != "") $7 = g; if (e != "") $8 = e } { print }' "$PROGRAMAS" > "$f"
    mv -- "$f" "$PROGRAMAS"
    if [ "$NUEVO_ESTADO" = encendida ]; then
      APAGADAS=" $APAGADAS "; APAGADAS="${APAGADAS// $u / }"
    elif [ "$NUEVO_ESTADO" = apagada ]; then APAGADAS="$APAGADAS $u"; fi
    programa_leer "$o"
  else
    if [ -n "$NUEVA_HORA" ]; then
      escribir_ajuste "$A_CLAVE_HORA" "$NUEVA_HORA"
      if [ "$o" = espejo ]; then CAL_ESPEJO="*-*-* $NUEVA_HORA:00"; else CAL_INTEGRIDAD="*-*-* $NUEVA_HORA:00"; fi
    fi
    [ -n "$NUEVA_GUARDA" ] && escribir_ajuste "$A_CLAVE_GUARDA" "$NUEVA_GUARDA"
  fi
  # Solo la hora y el encendido viven en systemd; cuánto se guarda lo lee el guion en cada corrida.
  if [ -n "$NUEVA_HORA$NUEVO_ESTADO" ]; then
    local -a tocar=("$u")
    [ "$A_CLAVE_HORA" = HORA_INTEGRIDAD ] && tocar=(integridad-manifiesto integridad-git integridad-sqlite)
    for f in "${tocar[@]}"; do poner_unidad "$f" || return $?; done
    if systemd_de_verdad; then
      systemctl --user daemon-reload
      for f in "${tocar[@]}"; do
        if apagada "$f"; then systemctl --user disable --now "$f.timer"; else systemctl --user enable --now "$f.timer"; fi
      done
    fi
  fi
  log_ok "$o ajustado"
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
      -e "s|@ID@|${P_ID:-}|g" -e "s|@HORA@|${P_HORA:-}|g" \
      -- "$1"
}

orden_de() {   # UNIDAD → la copia que hace
  local u
  for u in $UNIDADES; do [ "${u%%:*}" = "$1" ] && { printf '%s\n' "${u##*:}"; return 0; }; done
  return 1
}

poner_unidad() {   # NOMBRE: escribe su .service y su .timer desde la plantilla; sin --aplicar solo lo dice
  local n="$1" suf plantilla base="$1" destino="$SYSTEMD_UNIDADES_DIR" orden
  orden="$(orden_de "$n")"
  if es_programa "$orden"; then programa_leer "$orden"; base=programa; fi
  for suf in service timer; do
    plantilla="$AQUI/systemd/$base.$suf.in"
    [ -f "$plantilla" ] || { log_error "falta la plantilla $plantilla"; return 1; }
    if [ "$SIMULAR" = 1 ] || [ "$APLICAR" = 0 ]; then
      log_info "(simulación) $destino/$n.$suf ← $base.$suf.in"
      continue
    fi
    # Desde un worktree (.git es un archivo) las unidades reales quedarían apuntando a una carpeta que se va a borrar:
    # el respaldo dejaría de correr sin avisar. Pasó en un ensayo el 2026-12-25.
    if [ -f "$AQUI/.git" ] && [ "$destino" = "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user" ]; then
      log_error "esto es una copia de trabajo ($AQUI): las unidades reales se instalan desde la carpeta principal"; return 1
    fi
    mkdir -p -- "$destino"
    # La unidad que un programa tuviera antes de pasar aquí es del autor, no nuestra: se guarda antes de sustituirla.
    if [ "$base" = programa ] && [ -f "$destino/$n.$suf" ] && ! grep -q '^# programa\.' "$destino/$n.$suf"; then
      mkdir -p -- "$DATOS/unidades-anteriores"
      cp -p -- "$destino/$n.$suf" "$DATOS/unidades-anteriores/$n.$suf"
      log_info "$n.$suf: la anterior queda en $DATOS/unidades-anteriores"
    fi
    renderizar "$plantilla" > "$destino/$n.$suf.parcial"
    # Autocomprobación de la N 5.1: si la carpeta de inicio se colase literal en una unidad, el paquete no sería
    # reponible en otra máquina ni con otro usuario. Se detecta aquí, no en la siguiente máquina.
    if grep -qF -- "$HOME" "$destino/$n.$suf.parcial"; then
      log_error "$n.$suf: la unidad renderizada lleva la carpeta de inicio literal; no la instalo (N 5.1)"
      rm -f -- "$destino/$n.$suf.parcial"; return 2
    fi
    mv -- "$destino/$n.$suf.parcial" "$destino/$n.$suf"
  done
}

instalar() {
  local u n destino="$SYSTEMD_UNIDADES_DIR" encender="" apagar="" escritas=0
  log_section "instalar las unidades en $destino"
  [ -d "$AQUI/systemd" ] || { log_error "no encuentro las plantillas en $AQUI/systemd"; return 1; }
  for u in $UNIDADES; do
    n="${u%%:*}"
    if apagada "$n"; then apagar="$apagar $n.timer"; else encender="$encender $n.timer"; fi
    poner_unidad "$n" || return $?
    escritas=$((escritas+2))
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

# ── el estado de una unidad y de un sello: una implementación, dos presentaciones ─────────────────────────────────
# `verificar` lo cuenta en palabras y `datos` lo imprime en JSON, pero el veredicto se calcula UNA sola vez, aquí.
# Si se calculara dos veces, la ventana y la terminal podrían discrepar sobre si el respaldo está corriendo, que es
# justamente la duda que esta herramienta existe para no dejar abierta.
systemd_consultable() {   # 0 si las unidades del usuario son las de verdad; si no, no se le pregunta a systemd
  [ "$SYSTEMD_USUARIO_DIR" = "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user" ] \
    && command -v systemctl >/dev/null 2>&1
}

estado_unidad() {   # NOMBRE ORDEN → U_*; sale 0 siempre (una unidad sin instalar es un dato, no un error)
  local nombre="$1" unidad="$SYSTEMD_USUARIO_DIR/$1.service" timer="$SYSTEMD_USUARIO_DIR/$1.timer"
  U_NOMBRE="$nombre"; U_ORDEN="$2"; U_INSTALADA=0; U_EXE=""; U_CALENDARIO=""
  U_HABILITADA=""; U_ACTIVA=""; U_PROXIMA=""; U_ULTIMA=""
  U_APAGADA=0; apagada "$nombre" && U_APAGADA=1
  U_NIVEL=negativo; U_MOTIVO=""
  if [ ! -f "$unidad" ]; then U_NIVEL=neutro; U_MOTIVO="no hay unidad instalada"; return 0; fi
  U_INSTALADA=1
  # el calendario que rige: el del archivo, o el del último reemplazo que lo cambie
  [ -f "$timer" ] && U_CALENDARIO="$({ cat -- "$timer" "$timer.d"/*.conf 2>/dev/null || true; } | sed -n 's/^OnCalendar=\(..*\)/\1/p' | tail -1)"
  U_EXE="$(sed -n 's/^ExecStart=\([^ ]*\).*/\1/p' "$unidad" | head -1)"
  U_EXE="${U_EXE//%h/$HOME}"
  if [ -z "$U_EXE" ]; then U_MOTIVO="la unidad no declara ExecStart"; return 0; fi
  if [ ! -x "$U_EXE" ]; then
    U_MOTIVO="ExecStart apunta a un ejecutable que no existe o no se puede ejecutar: $U_EXE"; return 0
  fi
  # Un .service correcto no basta: lo que dispara es el .timer, y puede estar deshabilitado, enmascarado o recién
  # instalado sin haber corrido nunca. Eso no se ve hasta que el sello envejece, y entretanto «instalado» se
  # confunde con «funcionando». Sin systemd de verdad (las pruebas) no se pregunta: se queda en lo que dice el archivo.
  if ! systemd_consultable; then U_NIVEL=positivo; return 0; fi
  U_HABILITADA="$(systemctl --user is-enabled "$nombre.timer" 2>/dev/null || true)"
  U_ACTIVA="$(systemctl --user is-active "$nombre.timer" 2>/dev/null || true)"
  U_PROXIMA="$(systemctl --user show "$nombre.timer" -p NextElapseUSecRealtime --value 2>/dev/null || true)"
  U_ULTIMA="$(systemctl --user show "$nombre.timer" -p LastTriggerUSec --value 2>/dev/null || true)"
  case "$U_PROXIMA" in n/a|0|"") U_PROXIMA="" ;; *) U_PROXIMA="$(date -Iseconds -d "$U_PROXIMA" 2>/dev/null || printf '%s' "$U_PROXIMA")" ;; esac
  case "$U_ULTIMA" in n/a|0|"") U_ULTIMA="" ;; *) U_ULTIMA="$(date -Iseconds -d "$U_ULTIMA" 2>/dev/null || printf '%s' "$U_ULTIMA")" ;; esac
  if [ "$U_APAGADA" = 1 ]; then
    U_NIVEL=inactivo
    U_MOTIVO="apagado a propósito (${U_HABILITADA:-sin instalar}/${U_ACTIVA:-inactivo})"
    return 0
  fi
  if [ "$U_HABILITADA" != enabled ] || [ "$U_ACTIVA" != active ]; then
    U_MOTIVO="${U_HABILITADA:-sin instalar}/${U_ACTIVA:-inactivo}"; return 0
  fi
  U_NIVEL=positivo
  return 0
}

estado_sello() {   # ORDEN AVISO VENCIDO → S_*; el veredicto del sello, calculado una sola vez
  local n="$1" aviso="$2" vencido="$3" t ahora saltos veces
  S_ORDEN="$n"; S_ULTIMO=""; S_EDAD=-1; S_NUNCA=1; S_SALTADAS=0; S_MOTIVO_SALTO=""
  S_NIVEL=negativo; S_PORQUE=""
  # Que un sello ausente sea aviso o fallo lo decide APAGADAS, no una lista de nombres escrita aquí: así «el autor
  # apagó esto a propósito» y «esto dejó de correr» siguen siendo dos cosas distintas aunque la decisión cambie.
  S_APAGADA=0; apagada "$(unidad_de "$n")" && S_APAGADA=1
  if [ "$S_APAGADA" = 1 ] && es_programa "$n"; then      # apagar un programa que ya no corre no es un riesgo que avisar
    S_NIVEL=inactivo; S_PORQUE="apagada: no corre sola"
    if [ -f "$REG/$n.ultimo" ]; then S_NUNCA=0; S_ULTIMO="$(cat -- "$REG/$n.ultimo")"; fi
    return 0
  fi
  if [ ! -f "$REG/$n.ultimo" ]; then
    if [ "$S_APAGADA" = 1 ]; then
      S_NIVEL=inactivo
      S_PORQUE="NUNCA ha corrido: no hay ninguna copia fuera de casa (apagada por decisión del autor)"
    else
      S_PORQUE="nunca ha corrido y no hay sello"
    fi
    return 0
  fi
  S_NUNCA=0
  S_ULTIMO="$(cat -- "$REG/$n.ultimo")"
  ahora="$(date +%s)"
  t="$(date -d "$S_ULTIMO" +%s 2>/dev/null || echo 0)"
  S_EDAD=$(( (ahora - t) / 3600 ))
  if [ "$S_EDAD" -lt "$aviso" ]; then S_NIVEL=positivo; return 0; fi
  # Un sello viejo tiene dos causas que piden lo contrario: la tarea está rota (hay que arreglar la unidad) o
  # systemd la SALTÓ porque el disco no estaba puesto (hay que enchufarlo). Se ven igual en el sello y systemd
  # cuenta la saltada como éxito, así que se mira el diario: el 2026-12-01 el manifiesto mensual se saltó por
  # `ConditionPathIsMountPoint` y nadie lo supo en 36 días.
  if saltos="$(diario_saltos "$n" "$t")" && [ -n "$saltos" ] && [ "$saltos" -gt 0 ] 2>/dev/null; then
    S_SALTADAS="$saltos"
    S_MOTIVO_SALTO="el disco no estaba puesto"
    [ "$saltos" = 1 ] && veces="una vez" || veces="$saltos veces"
    S_PORQUE="systemd la saltó $veces desde entonces porque el disco no estaba puesto: enchúfelo y corra «respaldar.sh $n»"
  elif [ "$S_EDAD" -ge "$vencido" ]; then
    S_PORQUE="sin rastro de que se saltara: revise la unidad con «systemctl --user status $(unidad_de "$n").service»"
  fi
  if [ "$S_EDAD" -ge "$vencido" ]; then S_NIVEL=negativo; else S_NIVEL=neutro; fi
  return 0
}

# ── datos: el mismo estado, en JSON, para que la ventana no vuelva a calcularlo ───────────────────────────────────
# `verificar` lo imprime para una persona; `datos` para un programa. Son LAS MISMAS funciones: `estado_unidad` y
# `estado_sello` dan el veredicto y aquí solo se formatea.
#
# Por qué así y no portando la lógica a Python, que es lo que hace un studio normal con sus servicios: este programa
# es Bash y no se puede importar. Las dos opciones honestas eran duplicar en Python el veredicto sobre si el
# respaldo corre —la cifra que esta herramienta existe para no dejar en duda— o darle al motor un contrato de datos.
# Se eligió lo segundo: **una implementación, dos presentaciones**. Un cambio de criterio se hace una vez, aquí, y
# la terminal y la ventana no pueden discrepar porque leen lo mismo. Si a una vista le falta un dato, se amplía
# este JSON; no se vuelve a calcular nada en Python ni en QML.
#
# Solo lee: no crea la sede, no sella, no borra y no habla con systemd más de lo que ya hace `verificar`. Sale 0
# aunque falte todo: un sello que no existe, un disco sin montar y una unidad sin instalar son datos, no errores.
# Sin dependencias (ni jq ni python): JSON a mano, con `json_cadena` escapando lo imprescindible.
DATOS_VERSION=3

datos_sede() {
  local montada=false ruta="$RESPALDOS_DIR"
  if [ -n "${SEDE:-}" ]; then montada=true; ruta="$SEDE"; fi
  printf '"sede":{"montada":%s,"archdisk":%s,"respaldos":%s,"papelera_dias":%s,"datos":%s}' \
    "$montada" "$(json_cadena "$ARCHDISK_DIR")" "$(json_cadena "$ruta")" "$PAPELERA_DIAS" "$(json_cadena "$DATOS")"
}

# Una por sello: qué copia está al día y cuál no, con la edad y los umbrales que vigila `verificar` (y el doctor).
datos_copias() {
  local u orden aviso vencido coma=""
  printf '"copias":['
  for u in $UMBRALES; do
    orden="${u%%:*}"; aviso="$(printf '%s' "$u" | cut -d: -f2)"; vencido="$(printf '%s' "$u" | cut -d: -f3)"
    estado_sello "$orden" "$aviso" "$vencido"
    printf '%s{"orden":%s,"unidad":%s,"ultimo":%s,"edad_horas":%s,"aviso_horas":%s,"vencido_horas":%s,"nivel":%s,"nunca":%s,"apagada":%s,"saltadas":%s,"motivo_salto":%s,"porque":%s}' \
      "$coma" "$(json_cadena "$orden")" "$(json_cadena "$(unidad_de "$orden")")" \
      "$([ -n "$S_ULTIMO" ] && json_cadena "$S_ULTIMO" || printf null)" \
      "$([ "$S_EDAD" -ge 0 ] && printf '%s' "$S_EDAD" || printf null)" "$aviso" "$vencido" "$(json_cadena "$S_NIVEL")" \
      "$([ "$S_NUNCA" = 1 ] && printf true || printf false)" \
      "$([ "$S_APAGADA" = 1 ] && printf true || printf false)" \
      "$S_SALTADAS" "$(json_cadena "$S_MOTIVO_SALTO")" "$(json_cadena "$S_PORQUE")"
    coma=","
  done
  printf ']'
}

# Una por unidad: qué hizo cada timer y cuándo, si está habilitado y activo, y si está apagado a propósito.
datos_unidades() {
  local u coma=""
  printf '"unidades":['
  for u in $UNIDADES; do
    estado_unidad "${u%%:*}" "${u##*:}"
    printf '%s{"nombre":%s,"orden":%s,"instalada":%s,"ejecutable":%s,"calendario":%s,"habilitada":%s,"activa":%s,"ultima":%s,"proxima":%s,"apagada":%s,"nivel":%s,"motivo":%s}' \
      "$coma" "$(json_cadena "$U_NOMBRE")" "$(json_cadena "$U_ORDEN")" \
      "$([ "$U_INSTALADA" = 1 ] && printf true || printf false)" \
      "$(json_cadena "$U_EXE")" "$(json_cadena "$U_CALENDARIO")" \
      "$(json_cadena "$U_HABILITADA")" "$(json_cadena "$U_ACTIVA")" \
      "$([ -n "$U_ULTIMA" ] && json_cadena "$U_ULTIMA" || printf null)" \
      "$([ -n "$U_PROXIMA" ] && json_cadena "$U_PROXIMA" || printf null)" \
      "$([ "$U_APAGADA" = 1 ] && printf true || printf false)" \
      "$(json_cadena "$U_NIVEL")" "$(json_cadena "$U_MOTIVO")"
    coma=","
  done
  printf ']'
}

# Qué hay en la papelera del espejo y cuándo rota. La rotación la hace `espejo`: borra la carpeta cuyo nombre sea
# ESTRICTAMENTE anterior al corte (hoy menos PAPELERA_DIAS), así que «rota_ya» es la que se iría en una corrida de
# ahora mismo, no una que ya se fue. Y por eso la cuenta atrás es PAPELERA_DIAS + 1 − edad, no PAPELERA_DIAS −
# edad: la carpeta de hace exactamente 30 días sobrevive la corrida de hoy (su nombre es igual al corte, no
# anterior) y se va en la de mañana. Decir «0 días» de algo que la próxima corrida no borra es una cifra que miente.
datos_papelera() {
  local d f bytes corte hoy edad total=0 n=0 coma=""
  printf '"papelera":{"dias":%s,"carpetas":[' "$PAPELERA_DIAS"
  if [ -n "${SEDE:-}" ] && [ -d "$SEDE/papelera" ]; then
    corte="$(date -d "$PAPELERA_DIAS days ago" +%F)"; hoy="$(date +%s)"
    for d in "$SEDE"/papelera/[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]; do
      [ -d "$d" ] || continue
      f="$(basename -- "$d")"
      edad=$(( (hoy - $(date -d "$f" +%s 2>/dev/null || echo "$hoy")) / 86400 ))
      bytes="$(du -sb --one-file-system -- "$d" 2>/dev/null | cut -f1)"
      bytes="${bytes:-0}"
      total=$(( total + bytes )); n=$(( n + 1 ))
      printf '%s{"fecha":%s,"bytes":%s,"edad_dias":%s,"rota_en_dias":%s,"rota_ya":%s}' \
        "$coma" "$(json_cadena "$f")" "$bytes" "$edad" \
        "$([ "$f" \< "$corte" ] && printf 0 || printf '%s' "$(( PAPELERA_DIAS + 1 - edad ))")" \
        "$([ "$f" \< "$corte" ] && printf true || printf false)"
      coma=","
    done
  fi
  printf '],"total_bytes":%s,"carpetas_n":%s}' "$total" "$n"
}

# Qué repos no tienen remoto: son los que `git` empaqueta en bundles, y su única copia fuera del disco interno.
# `remoto` sale de repos.txt (lo declara el manifiesto del autor) y `estado` del git.tsv de la última corrida.
datos_repos() {
  local id rel remoto estado coma="" total=0 sin=0 con_bundle=0 n_b ultimo
  declare -A ESTADOS=()
  if [ -f "$REG/git.tsv" ]; then
    while IFS=$'\t' read -r id rel estado; do
      [ -n "$id" ] && ESTADOS["$id"]="$estado"
    done < "$REG/git.tsv"
  fi
  printf '"repos":{"lista":['
  if [ -f "$REPOS" ]; then
    while IFS=$'\t' read -r id rel remoto; do
      case "$id" in ''|\#*) continue ;; esac
      total=$(( total + 1 )); n_b=0; ultimo=""
      if [ "$remoto" = no ]; then
        sin=$(( sin + 1 ))
        if [ -n "${SEDE:-}" ]; then
          shopt -s nullglob
          local -a bs=("$SEDE/git-bundles/$id"-[0-9][0-9][0-9][0-9]-[0-9][0-9].bundle)
          shopt -u nullglob
          n_b=${#bs[@]}
          if [ "$n_b" -gt 0 ]; then
            ultimo="$(basename -- "${bs[$((n_b - 1))]}")"; ultimo="${ultimo#"$id"-}"; ultimo="${ultimo%.bundle}"
            con_bundle=$(( con_bundle + 1 ))
          fi
        fi
      fi
      printf '%s{"id":%s,"ruta":%s,"remoto":%s,"estado":%s,"bundles":%s,"ultimo_bundle":%s}' \
        "$coma" "$(json_cadena "$id")" "$(json_cadena "$rel")" \
        "$([ "$remoto" = no ] && printf false || printf true)" \
        "$(json_cadena "${ESTADOS[$id]-}")" "$n_b" \
        "$([ -n "$ultimo" ] && json_cadena "$ultimo" || printf null)"
      coma=","
    done < "$REPOS"
  fi
  printf '],"total":%s,"sin_remoto":%s,"con_bundle":%s,"bundles_por_repo":%s,"lista_presente":%s}' \
    "$total" "$sin" "$con_bundle" "$BUNDLES_N" "$([ -f "$REPOS" ] && printf true || printf false)"
}

# El aviso que `verificar` da y que la ventana tiene que repetir: mientras la copia 3a no exista, las dos copias
# que hay viven en la misma habitación, y un robo, un incendio o un cifrado se las lleva juntas. Es un riesgo
# aceptado por el autor (apagó la nube el 2026-12-07), no un error que esconder ni un fallo que pintar en rojo.
datos_fuera_de_casa() {
  local hay=false nube_apagada=false
  [ -f "$REG/nube.ultimo" ] && hay=true
  apagada "respaldo-nube" && nube_apagada=true
  printf '"fuera_de_casa":{"hay":%s,"apagada":%s,"motivo":%s}' "$hay" "$nube_apagada" \
    "$(json_cadena "la copia 3a está apagada por decisión del autor (2026-12-07): las dos copias que existen viven en la misma habitación")"
}

# Las copias de los programas externos, una por una: nombre, fecha, tamaño y cuándo se van. `sueltas` cuenta lo que hay
# en su carpeta sin nombre de copia (lo guardado a mano): se dice que está, y la rotación no lo toca.
datos_programas() {
  local id coma="" c coma2 f bytes total viejas edad montada
  montada=0; [ -n "${SEDE:-}" ] && montada=1
  printf '"programas":['
  for id in $PROGRAMAS_IDS; do
    programa_leer "$id" || continue
    COPIAS=(); SUELTAS=0; total=0; coma2=""
    [ "$montada" = 1 ] && { copias_de || true; }
    viejas="$(caducadas "$P_GUARDA")"
    printf '%s{"id":%s,"carpeta":%s,"guarda_dias":%s,"minimo":%s,"copias":[' \
      "$coma" "$(json_cadena "$id")" "$(json_cadena "$P_DESTINO")" "$P_GUARDA" "$PROGRAMA_MINIMO"
    for c in "${COPIAS[@]}"; do
      f="$(fecha_de_copia "$(basename -- "$c")")"
      edad=$(( ($(date -d "$(date +%F) 12:00" +%s) - $(date -d "${f%% *} 12:00" +%s) + 43200) / 86400 ))
      bytes="$(du -sb --one-file-system -- "$c" 2>/dev/null | cut -f1)"; bytes="${bytes:-0}"; total=$((total + bytes))
      printf '%s{"nombre":%s,"fecha":%s,"bytes":%s,"edad_dias":%s,"rota_ya":%s}' "$coma2" \
        "$(json_cadena "$(basename -- "$c")")" "$(json_cadena "$(date -Iseconds -d "$f")")" "$bytes" "$edad" \
        "$(grep -qxF -- "$c" <<< "$viejas" && printf true || printf false)"
      coma2=","
    done
    printf '],"total_bytes":%s,"sueltas":%s}' "$total" "$SUELTAS"
    coma=","
  done
  printf ']'
}

# Lo que se puede cambiar de cada copia y cómo está hoy: lo que enseña el diálogo «Ajustar» de la ventana.
datos_ajustes() {
  local o coma="" programa rota dueno
  printf '"ajustes":['
  for o in espejo manifiesto git sqlite $PROGRAMAS_IDS; do
    ajustes_de "$o" || continue
    programa=false; rota=true; dueno=""
    if es_programa "$o"; then
      programa=true; [ "$P_GUARDA" = 0 ] && rota=false
      dueno="$(otro_dueno "$P_UNIDAD")"
    fi
    printf '%s{"orden":%s,"hora":%s,"hora_compartida":%s,"guarda":%s,"que_guarda":%s,"rota":%s,"programa":%s,"otro_dueno":%s}' \
      "$coma" "$(json_cadena "$o")" "$(json_cadena "$A_HORA")" \
      "$([ "$A_CLAVE_HORA" = HORA_INTEGRIDAD ] && printf true || printf false)" \
      "$A_GUARDA" "$(json_cadena "$A_QUE")" "$rota" "$programa" "$(json_cadena "$dueno")"
    coma=","
  done
  printf ']'
}

# El sistema operativo entero (bin/clonar.sh): se copia a mano, porque pide la contraseña de administrador. Aquí solo se
# cuenta de cuándo es la copia; sin el SSD puesto queda la fecha del sello.
SISTEMA_AVISO_D=30
sistema_estado() {   # → Y_FECHA, Y_DIAS (vacíos si nunca), Y_MEDIAS, Y_EQUIPO, Y_NOMBRE, Y_BYTES
  local f="${SEDE:-}/sistema/captura.txt" kb
  Y_FECHA=""; Y_DIAS=""; Y_MEDIAS=0; Y_EQUIPO=""; Y_NOMBRE=""; Y_BYTES=0
  if [ -n "${SEDE:-}" ] && [ -f "$f" ]; then
    Y_FECHA="$(sed -n 's/^FECHA=//p' "$f")"; Y_EQUIPO="$(sed -n 's/^EQUIPO=//p' "$f")"; Y_NOMBRE="$(sed -n 's/^SISTEMA=//p' "$f")"
    kb="$(sed -n 's/^KB=//p' "$f")"; [[ "$kb" =~ ^[0-9]+$ ]] && Y_BYTES=$((kb * 1024))
  elif [ -f "$REG/sistema.ultimo" ]; then Y_FECHA="$(head -1 "$REG/sistema.ultimo")"; fi
  [ -n "${SEDE:-}" ] && [ -e "$SEDE/sistema/EN-CURSO" ] && Y_MEDIAS=1
  if [ -n "$Y_FECHA" ] && kb="$(date -d "$Y_FECHA" +%s 2>/dev/null)"; then Y_DIAS=$(( ($(date +%s) - kb) / 86400 )); else Y_FECHA=""; fi
  return 0
}
datos_sistema() {
  local inv=false p coma=""
  sistema_estado
  [ -n "${SEDE:-}" ] && [ -f "$SEDE/sistema/inventario/apt.txt" ] && inv=true
  printf '"sistema":{"fecha":%s,"edad_dias":%s,"aviso_dias":%s,"a_medias":%s,"equipo":%s,"nombre":%s,"bytes":%s,"inventario":%s,"pausa":[' \
    "$([ -n "$Y_FECHA" ] && json_cadena "$Y_FECHA" || printf null)" "${Y_DIAS:-null}" "$SISTEMA_AVISO_D" \
    "$([ "$Y_MEDIAS" = 1 ] && printf true || printf false)" "$(json_cadena "$Y_EQUIPO")" "$(json_cadena "$Y_NOMBRE")" "$Y_BYTES" "$inv"
  while read -r p; do [ -n "$p" ] || continue; printf '%s%s' "$coma" "$(json_cadena "$p")"; coma=","; done \
    < <(WAQAYCHAY_DATOS="$DATOS" CLONAR_SISTEMA_DIR="${SEDE:-/nada}/sistema" bash "$AQUI/bin/clonar.sh" en-pausa 2>/dev/null || true)
  printf ']}'
}

datos() {
  LOG_TODO_STDERR=true            # lo del logger, a stderr: la salida estándar es JSON y nada más
  sede_leer || SEDE=""            # fija SEDE solo si el SSD está montado; no crea nada
  printf '{"version":%s,"generado":%s,' "$DATOS_VERSION" "$(json_cadena "$(date -u +%Y-%m-%dT%H:%M:%SZ)")"
  datos_sede; printf ','
  datos_copias; printf ','
  datos_unidades; printf ','
  datos_papelera; printf ','
  datos_repos; printf ','
  datos_programas; printf ','
  datos_ajustes; printf ','
  datos_sistema; printf ','
  datos_fuera_de_casa
  printf '}\n'
  return 0
}

verificar() {
  local estado=0 u orden aviso vencido
  log_section "verificar"

  # Las unidades, propias y de programas: que el ExecStart exista y que el timer vaya a disparar. El veredicto lo da
  # `estado_unidad`, el mismo que lee `datos`, para que la ventana y la terminal no puedan discrepar.
  for u in $UNIDADES; do
    estado_unidad "${u%%:*}" "${u##*:}"
    case "$U_NIVEL" in
      inactivo) log_info "$U_NOMBRE.timer: $U_MOTIVO; «$U_ORDEN» no se dispara solo" ;;
      neutro)   log_warn "$U_NOMBRE: $U_MOTIVO"; [ "$estado" -lt 1 ] && estado=1 ;;
      negativo)
        if [ "$U_INSTALADA" = 1 ] && [ -n "$U_EXE" ] && [ -x "$U_EXE" ]; then
          log_error "$U_NOMBRE.timer: $U_MOTIVO, así que «$U_ORDEN» NO se va a disparar solo"
        else
          log_error "$U_NOMBRE: $U_MOTIVO"
          [ -n "$U_EXE" ] && log_error "  → el respaldo «$U_ORDEN» NO está corriendo, y no avisa. Corrija la unidad y pruebe con: systemctl --user start $U_NOMBRE.service"
        fi
        estado=2 ;;
      *)
        if [ -n "$U_PROXIMA" ]; then log_ok "$U_NOMBRE → $U_EXE · próxima: $U_PROXIMA"
        else log_ok "$U_NOMBRE → $U_EXE"; fi ;;
    esac
  done

  # Los sellos: qué copia está al día. Mismos umbrales que vigila el doctor (P01–P06).
  for u in $UMBRALES; do
    orden="${u%%:*}"; aviso="$(printf '%s' "$u" | cut -d: -f2)"; vencido="$(printf '%s' "$u" | cut -d: -f3)"
    estado_sello "$orden" "$aviso" "$vencido"
    if [ "$S_APAGADA" = 1 ] && es_programa "$orden"; then log_info "$orden: $S_PORQUE"; continue; fi
    if [ "$S_NUNCA" = 1 ]; then
      # La copia 3a no es fallo mientras el autor la tenga apagada, pero tampoco es «todo bien»: sin ella, las dos
      # copias que hay viven en la misma casa, y un robo, un incendio o un cifrado se las lleva juntas.
      if [ "$S_NIVEL" = inactivo ]; then log_warn "$orden: $S_PORQUE"; [ "$estado" -lt 1 ] && estado=1
      else log_error "$orden: $S_PORQUE"; estado=2; fi
      continue
    fi
    case "$S_NIVEL" in
      positivo) log_ok "$orden: sello de hace ${S_EDAD} h" ;;
      negativo) log_error "$orden: último sello hace ${S_EDAD} h (vencido a las ${vencido} h)${S_PORQUE:+ · $S_PORQUE}"; estado=2 ;;
      *)        log_warn "$orden: último sello hace ${S_EDAD} h (aviso a las ${aviso} h)${S_PORQUE:+ · $S_PORQUE}"; [ "$estado" -lt 1 ] && estado=1 ;;
    esac
  done

  # El sistema entero se copia a mano: que falte o sea viejo se dice, y no cuenta como fallo.
  sede_leer || SEDE=""; sistema_estado
  if [ "$Y_MEDIAS" = 1 ]; then log_warn "sistema: la última copia quedó a medias; repítala con: sudo bin/clonar.sh capturar --aplicar"; [ "$estado" -lt 1 ] && estado=1
  elif [ -z "$Y_FECHA" ]; then log_info "sistema: todavía no hay copia del sistema entero (sudo bin/clonar.sh capturar --aplicar)"
  elif [ "$Y_DIAS" -gt "$SISTEMA_AVISO_D" ]; then log_info "sistema: la copia es de hace $Y_DIAS días"
  else log_ok "sistema: copia de hace $Y_DIAS días"; fi

  case "$estado" in
    0) log_ok "todas las unidades en pie, ningún sello vencido y la copia 3a al día" ;;
    1) log_warn "nada roto, pero hay avisos arriba: léalos, porque un respaldo que avisa y nadie mira es uno que no existe" ;;
    *) log_error "HAY RESPALDOS QUE NO ESTÁN CORRIENDO" ;;
  esac
  return "$estado"
}

main() {
  local cmd="" arg=""
  NUEVA_HORA=""; NUEVA_GUARDA=""; NUEVO_ESTADO=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run|--simular) SIMULAR=1 ;;
      --forzar) FORZAR=1 ;;
      -h|--help) uso; exit 0 ;;
      --aplicar) APLICAR=1 ;;
      --encender) NUEVO_ESTADO=encendida ;;
      --apagar) NUEVO_ESTADO=apagada ;;
      --hora|--guardar)
        [ $# -ge 2 ] && [ -n "$2" ] || { log_error "$1 necesita un valor"; exit 1; }
        if [ "$1" = --hora ]; then NUEVA_HORA="$2"; else NUEVA_GUARDA="$2"; fi; shift ;;
      programa|rotar|comprobar|ajustar)
        [ -z "$cmd" ] || { uso >&2; exit 1; }
        [ $# -ge 2 ] || { log_error "$1: falta decir qué copia"; exit 1; }
        cmd="$1"; arg="$2"; shift ;;
      espejo|manifiesto|git|sqlite|nube|nube-check|verificar|datos|instalar|desinstalar)
        [ -z "$cmd" ] || { uso >&2; exit 1; }; cmd="$1" ;;
      *) log_error "argumento desconocido: $1"; uso >&2; exit 1 ;;
    esac
    shift
  done
  [ -n "$cmd" ] || { uso >&2; exit 1; }
  INICIO=$SECONDS; INICIO_EPOCH="$(date +%s)"
  # Con `datos` la salida estándar es JSON y nada más, así que todo lo del logger se va a stderr desde antes de
  # que se escriba la primera línea; si no, un aviso del armazón dejaría al JSON sin poder analizarse.
  [ "$cmd" = datos ] && LOG_TODO_STDERR=true
  cargar_programas
  if [ "$cmd" != ajustar ] && [ -n "$NUEVA_HORA$NUEVA_GUARDA$NUEVO_ESTADO" ]; then
    log_error "--hora, --guardar, --encender y --apagar solo van con «ajustar»"; exit 1
  fi
  [ "$SIMULAR" = 1 ] && log_info "simulación: nada se escribe, nada se borra, nada se sella"
  case "$cmd" in
    verificar) verificar ;;
    datos) datos ;;
    espejo) espejo ;;
    manifiesto) manifiesto ;;
    git) git_ ;;
    sqlite) sqlite_ ;;
    nube) nube ;;
    nube-check) nube_check ;;
    instalar) instalar ;;
    desinstalar) desinstalar ;;
    programa) programa "$arg" ;;
    rotar) rotar "$arg" ;;
    comprobar) comprobar "$arg" ;;
    ajustar) ajustar "$arg" ;;
  esac
}

main "$@"
