#!/usr/bin/env bash
# waqaychay/bin/clonar.sh — el sistema operativo entero: su copia en el SSD y su traslado a otra laptop
set -euo pipefail
umask 022
#
# Uso: clonar.sh revisar                              qué se copiaría y si este equipo se puede clonar; no escribe
#      clonar.sh inventario                           listas de paquetes, orígenes y unidades (sin contraseña)
#      sudo clonar.sh capturar [--aplicar]            copia el sistema entero en $RESPALDOS_DIR/sistema
#      sudo clonar.sh trasplantar /dev/PART [--aplicar]
#                                                     en la laptop NUEVA, desde un USB en vivo: pone la copia sobre el
#                                                     Linux recién instalado en esa partición
#      sudo clonar.sh dormir [--aplicar]              en la laptop vieja: deja de encender lo que solo debe correr en una
#      sudo clonar.sh despertar [--aplicar]           en la nueva: vuelve a encender lo que el traslado dejó en pausa
#   --aplicar   hacerlo de verdad; sin él, todas simulan
#   --si PART   confirmar sin teclado (para los ensayos)
# Salida: 0 bien · 1 uso o entorno · 2 la copia o el traslado falló.
#
# No particiona ni formatea NADA: el instalador de la laptop nueva ya hizo sus particiones y su arranque, y aquí solo se
# reemplaza el contenido de la partición raíz. Se conserva de la nueva lo que la identifica: fstab, crypttab, el nombre y
# el machine-id, su partición EFI y su archivo de intercambio.
# Es autónomo a propósito: en la laptop nueva corre desde el SSD, sin core/ ni el resto de Waqaychay.

AQUI="$(cd -- "$(dirname -- "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
APLICAR=0; SI=""; ORDEN=""; PART=""
PAUSA_REL="var/lib/waqaychay/en-pausa"
MARGEN_KB=$((2 * 1024 * 1024))                             # 2 GB que deben sobrar en el destino

dice()  { printf '%s\n' "$*"; }
paso()  { printf '\n== %s\n' "$*"; }
aviso() { printf '[aviso] %s\n' "$*" >&2; }
falla() { printf '[error] %s\n' "$1" >&2; exit "${2:-1}"; }
gb()    { awk -v k="$1" 'BEGIN { printf "%.1f GB", k / 1048576 }'; }
uso()   { sed -n '/^# Uso:/,/^# Salida:/p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; }
exigir_root() { [ "$(id -u)" = 0 ] || falla "hace falta administrador: sudo $0 $ORDEN …"; }

# ── dónde está la copia ───────────────────────────────────────────────────────────────────────────────────────────
# Desde el SSD (junto a imagen/) la copia es la propia carpeta. Desde el repo la dice core/env.sh, leído como el usuario
# que llamó a sudo: con el entorno de root, su $HOME y su SSD serían otros.
DUENO="${SUDO_USER:-}"
[ -n "$DUENO" ] || [ -z "${PKEXEC_UID:-}" ] || DUENO="$(id -nu "$PKEXEC_UID")"
[ -n "$DUENO" ] || DUENO="$(id -nu)"
DATOS=""
ubicar() {
  if [ -n "${CLONAR_SISTEMA_DIR:-}" ]; then SISTEMA="$CLONAR_SISTEMA_DIR"
  elif [ -f "$AQUI/captura.txt" ] || [ -d "$AQUI/imagen" ]; then SISTEMA="$AQUI"
  else
    local d="$AQUI" lee
    while [ "$d" != / ] && [ ! -f "$d/core/env.sh" ]; do d="$(dirname "$d")"; done
    [ -f "$d/core/env.sh" ] || falla "no encuentro core/env.sh ni una copia del sistema junto a este guion"
    # shellcheck disable=SC2016
    lee=(bash -c 'source "$1/core/env.sh" >/dev/null 2>&1; printf "%s\n%s\n" "${RESPALDOS_DIR:-}" "${WAQAYCHAY_DATOS:-$HOME/.local/share/waqaychay}"' _ "$d")
    if [ "$(id -u)" = 0 ] && [ "$DUENO" != root ]; then lee=(runuser -l "$DUENO" -c "$(printf '%q ' "${lee[@]}")"); fi
    { read -r SISTEMA; read -r DATOS; } < <("${lee[@]}") || true
    [ -n "$SISTEMA" ] || falla "core/env.sh no dice dónde está RESPALDOS_DIR"
    SISTEMA="$SISTEMA/sistema"
  fi
  [ -n "$DATOS" ] || DATOS="${WAQAYCHAY_DATOS:-}"
  IMAGEN="$SISTEMA/imagen/raiz"; FICHA="$SISTEMA/captura.txt"; A_MEDIAS="$SISTEMA/EN-CURSO"
}
dato() { sed -n "s/^$2=//p" "$1" 2>/dev/null | head -1; }

disco_puesto() {   # la copia nunca cae en el disco que se copia
  local padre="$SISTEMA"; while [ ! -d "$padre" ]; do padre="$(dirname "$padre")"; done
  [ "$(stat -c %d "$padre")" != "$(stat -c %d /)" ] || falla "el SSD no está conectado: la copia caería en este mismo disco ($SISTEMA)"
  case "$(findmnt -no FSTYPE -T "$padre")" in
    ext4|xfs|btrfs) ;;
    *) falla "el disco de $padre no guarda dueños ni permisos de Linux; hace falta ext4" ;;
  esac
}

# Lo que la copia supone del equipo: una sola partición raíz, más EFI e intercambio. Con otra cosa se niega, en vez de
# dejar fuera un /home aparte sin decirlo.
otras_particiones() { awk '!/^[[:space:]]*(#|$)/ && $2 != "/" && $2 != "/boot/efi" && $3 != "swap" && $3 != "tmpfs" { print $2 }' "$1"; }

# ── lo que no viaja ───────────────────────────────────────────────────────────────────────────────────────────────
NO_COPIAR=(--exclude='/dev/*' --exclude='/proc/*' --exclude='/sys/*' --exclude='/run/*' --exclude='/tmp/*' --exclude='/var/tmp/*'
  --exclude='/mnt/*' --exclude='/media/*' --exclude='/boot/efi/*' --exclude=/lost+found --exclude=/swapfile --exclude=/swap.img
  --exclude='/var/cache/apt/archives/*.deb' --exclude='/var/lib/systemd/coredump/*')
# Lo que identifica a la laptop nueva: rsync no lo pisa ni lo borra.
DE_LA_NUEVA=(--exclude=/etc/fstab --exclude=/etc/crypttab --exclude=/etc/hostname --exclude=/etc/machine-id)

# ── inventario: el plan B ─────────────────────────────────────────────────────────────────────────────────────────
inventario() {
  local d="$SISTEMA/inventario"
  if [ -n "${CLONAR_SIMULAR:-}" ]; then dice "[simulación] escribiría las listas en $d"; return 0; fi
  disco_puesto
  mkdir -p -- "$d"
  apt-mark showmanual 2>/dev/null | sort > "$d/apt.txt" || true
  { snap list 2>/dev/null | awk 'NR > 1 { print $1, $4, $6 }'; } > "$d/snap.txt" || true
  { flatpak list --app --columns=application,origin 2>/dev/null; } > "$d/flatpak.txt" || true
  { systemctl list-unit-files --state=enabled --no-legend --no-pager 2>/dev/null | awk '{ print $1 }'; } > "$d/unidades-sistema.txt" || true
  { systemctl --user list-unit-files --state=enabled --no-legend --no-pager 2>/dev/null | awk '{ print $1 }'; } > "$d/unidades-usuario.txt" || true
  local -a origenes=(); local r
  for r in /etc/apt/sources.list /etc/apt/sources.list.d /etc/apt/keyrings /etc/apt/trusted.gpg.d; do [ -e "$r" ] && origenes+=("${r#/}"); done
  [ "${#origenes[@]}" -eq 0 ] || tar -C / -czf "$d/apt-origenes.tar.gz" --ignore-failed-read "${origenes[@]}" 2>/dev/null || true
  dice "inventario: $(wc -l < "$d/apt.txt") paquetes elegidos a mano, $(wc -l < "$d/snap.txt") snaps, $(wc -l < "$d/flatpak.txt") flatpaks → $d"
}

# ── revisar ───────────────────────────────────────────────────────────────────────────────────────────────────────
abiertos() { local p; for p in calibre zotero obsidian firefox zen chrome brave obs libreoffice soffice.bin rstudio; do pgrep -x "$p" >/dev/null 2>&1 && printf '%s ' "$p"; done; return 0; }
revisar() {
  local usado libre otras mal=0
  usado="$(df -Pk / | awk 'NR == 2 { print $3 }')"
  dice "equipo:   $(uname -n) · $(. /etc/os-release; printf '%s' "$PRETTY_NAME") · núcleo $(uname -r)"
  dice "sistema:  $(findmnt -no SOURCE,FSTYPE /) · $(gb "$usado") usados"
  [ -d /sys/firmware/efi ] || { aviso "este equipo no arranca por UEFI: el traslado solo admite UEFI"; mal=1; }
  otras="$(otras_particiones /etc/fstab | tr '\n' ' ')"
  [ -z "$otras" ] || { aviso "hay otras particiones que la copia no incluiría: $otras"; mal=1; }
  if ( disco_puesto ) 2>/dev/null; then
    local padre="$SISTEMA"; while [ ! -d "$padre" ]; do padre="$(dirname "$padre")"; done
    libre="$(df -Pk "$padre" | awk 'NR == 2 { print $4 }')"
    dice "destino:  $SISTEMA · $(gb "$libre") libres"
    if [ ! -f "$FICHA" ] && [ "$libre" -lt $((usado + MARGEN_KB)) ]; then aviso "no cabe la primera copia"; mal=1; fi
  else aviso "el SSD no está conectado"; mal=1; fi
  if [ -e "$A_MEDIAS" ]; then aviso "la última copia quedó a medias: vuelva a correr «capturar»"
  elif [ -f "$FICHA" ]; then dice "copia:    $(dato "$FICHA" FECHA) · $(gb "$(dato "$FICHA" KB)")"
  else dice "copia:    ninguna todavía"; fi
  otras="$(abiertos)"; [ -z "$otras" ] || dice "conviene cerrar antes de copiar: $otras"
  dice "quedaría en pausa al trasladar:"; listar_pausa / | sed 's/^/  /'
  return "$mal"
}

# ── capturar ──────────────────────────────────────────────────────────────────────────────────────────────────────
CONGELADOS=()
descongelar() { [ "${#CONGELADOS[@]}" -eq 0 ] || docker unpause "${CONGELADOS[@]}" >/dev/null 2>&1 || true; CONGELADOS=(); }
VISTA=""
recoger() { descongelar; [ -z "$VISTA" ] || { umount "$VISTA" 2>/dev/null || true; rmdir "$VISTA" 2>/dev/null || true; }; VISTA=""; }

copia_rsync() {   # rsync con 24 (algo desapareció mientras copiaba) como aviso y no como fallo
  local rc=0; rsync -aHAX --numeric-ids "$@" || rc=$?
  [ "$rc" = 24 ] && { aviso "algunos archivos cambiaron durante la copia (normal con el equipo encendido)"; rc=0; }
  return "$rc"
}

capturar() {
  exigir_root; disco_puesto
  local otras usado libre tenia=0
  otras="$(otras_particiones /etc/fstab | tr '\n' ' ')"
  [ -z "$otras" ] || falla "hay otras particiones que quedarían fuera: $otras"
  usado="$(df -Pk / | awk 'NR == 2 { print $3 }')"
  [ ! -d "$IMAGEN" ] || tenia="$(du -sxk "$IMAGEN" | cut -f1)"
  local padre="$SISTEMA"; while [ ! -d "$padre" ]; do padre="$(dirname "$padre")"; done
  libre="$(df -Pk "$padre" | awk 'NR == 2 { print $4 }')"
  [ $((libre + tenia)) -ge $((usado + MARGEN_KB)) ] || falla "no cabe: el sistema ocupa $(gb "$usado") y quedan $(gb "$libre")"
  dice "se copiará $(gb "$usado") de / a $IMAGEN (ya había $(gb "$tenia"))"
  otras="$(abiertos)"; [ -z "$otras" ] || aviso "abiertos ahora: $otras; ciérrelos para que sus bases queden enteras"
  if [ "$APLICAR" = 0 ]; then dice "[simulación] nada se escribió; agregue --aplicar"; return 0; fi

  mkdir -p -- "$IMAGEN"; chmod 700 "$SISTEMA/imagen"          # lleva llaves y contraseñas: solo para root
  trap recoger EXIT; trap 'exit 130' INT; trap 'exit 143' TERM
  : > "$A_MEDIAS"
  # La raíz se lee por un montaje aparte (bind): así se ve el disco sin lo montado encima —SSD, snaps, FUSE—.
  VISTA="$(mktemp -d /run/waqaychay-vista.XXXXXX)"; mount --bind / "$VISTA"; mount -o remount,ro,bind "$VISTA" 2>/dev/null || true
  paso "copia del sistema"
  copia_rsync --delete --delete-excluded --info=progress2 --no-inc-recursive "${NO_COPIAR[@]}" "$VISTA/" "$IMAGEN/" || falla "rsync falló; la copia queda marcada a medias" 2

  # Las bases de los contenedores se copiaron en marcha, cada archivo en un instante distinto: así no sirven. Se detienen
  # un momento y se repasan por contenido; lo que queda equivale a un corte de luz, y de eso PostgreSQL se recupera solo.
  if command -v docker >/dev/null 2>&1 && [ -d /var/lib/docker/volumes ]; then
    paso "bases de datos de los contenedores (en pausa mientras se repasan)"
    mapfile -t CONGELADOS < <(docker ps -q --filter status=running 2>/dev/null)
    [ "${#CONGELADOS[@]}" -eq 0 ] || docker pause "${CONGELADOS[@]}" >/dev/null
    sync
    copia_rsync --delete --checksum "$VISTA/var/lib/docker/volumes/" "$IMAGEN/var/lib/docker/volumes/" || falla "no se pudieron repasar las bases" 2
    descongelar
  fi

  paso "ficha y guion"
  local lista; lista="$(lista_pausa)"
  printf '%s\n' "$lista" > "$SISTEMA/pausar-en-clon.txt"
  [ "$AQUI" = "$SISTEMA" ] || install -m 755 -- "${BASH_SOURCE[0]}" "$SISTEMA/clonar.sh"
  sync
  { printf 'FECHA=%s\n' "$(date -Iseconds)"; printf 'EQUIPO=%s\n' "$(uname -n)"
    printf 'SISTEMA=%s\n' "$(. /etc/os-release; printf '%s' "$PRETTY_NAME")"
    printf 'VERSION=%s\n' "$(. /etc/os-release; printf '%s' "${ID:-}-${VERSION_ID:-}")"
    printf 'ARQUITECTURA=%s\n' "$(uname -m)"; printf 'KB=%s\n' "$(du -sxk "$IMAGEN" | cut -f1)"; } > "$FICHA.nuevo"
  mv -- "$FICHA.nuevo" "$FICHA"; rm -f -- "$A_MEDIAS"
  if [ "$DUENO" != root ]; then chown "$DUENO:" "$SISTEMA" "$FICHA" "$SISTEMA/clonar.sh" "$SISTEMA/pausar-en-clon.txt" 2>/dev/null || true; fi
  if [ -n "$DATOS" ] && [ -d "$DATOS/registro" ]; then
    date -u +%Y-%m-%dT%H:%M:%SZ > "$DATOS/registro/sistema.ultimo"; chown "$DUENO:" "$DATOS/registro/sistema.ultimo"
  fi
  recoger; trap - EXIT
  dice "listo: $(gb "$(dato "$FICHA" KB)") en $SISTEMA"
}

# ── lo que solo debe correr en una laptop a la vez ────────────────────────────────────────────────────────────────
# Dos equipos con la misma identidad de red, el mismo bot y los mismos respaldos se estorban. La pausa quita el enlace con
# que systemd enciende cada unidad y lo guarda; despertar lo devuelve. La lista: «sistema PATRÓN» o «usuario PATRÓN».
lista_pausa() {
  local f
  for f in "$SISTEMA/pausar-en-clon.txt" "${DATOS:+$DATOS/pausar-en-clon.txt}"; do
    [ -n "$f" ] && [ -f "$f" ] && [ "$AQUI" = "$SISTEMA" ] && { cat -- "$f"; return 0; }
  done
  if [ -n "$DATOS" ] && [ -f "$DATOS/pausar-en-clon.txt" ]; then cat -- "$DATOS/pausar-en-clon.txt"; return 0; fi
  printf 'sistema tailscaled.service\nusuario *.timer\n'
}
listar_pausa() {   # RAIZ → rutas relativas de los enlaces que se pausan
  local raiz="${1%/}" ambito patron resto f
  while read -r ambito patron resto; do
    case "$ambito" in
      sistema) for f in "$raiz"/etc/systemd/system/*.wants/$patron; do [ -L "$f" ] && printf '%s\n' "${f#"$raiz"/}"; done ;;
      usuario) for f in "$raiz"/home/*/.config/systemd/user/*.wants/$patron; do [ -L "$f" ] && printf '%s\n' "${f#"$raiz"/}"; done ;;
      ''|'#'*) ;;
      *) aviso "línea que no entiendo en la lista de pausa: $ambito $patron $resto" ;;
    esac
  done < <(lista_pausa) | sort -u
}
mover_enlace() {   # ORIGEN DESTINO, con el dueño de la carpeta de la que sale o a la que vuelve
  mkdir -p -- "$(dirname "$2")"; cp -a -- "$1" "$2"; rm -f -- "$1"
}
pausar() {   # RAIZ
  local raiz="${1%/}" r n=0
  while read -r r; do [ -n "$r" ] || continue; mover_enlace "$raiz/$r" "$raiz/$PAUSA_REL/$r"; n=$((n + 1)); done < <(listar_pausa "$1")
  dice "en pausa: $n unidades"
}
nombres_en_pausa() { listar_pausa / | sed 's|.*/||' | sort -u; }   # para la ventana
dormir() {
  dice "dejarían de encenderse en este equipo:"; listar_pausa / | sed 's/^/  /'
  if [ "$APLICAR" = 0 ]; then dice "[simulación] agregue --aplicar"; return 0; fi
  exigir_root; pausar /
  dice "siguen corriendo hasta que reinicie. Para deshacerlo: despertar --aplicar"
}
despertar() {
  local r base="/$PAUSA_REL" n=0
  [ -d "$base" ] || { dice "no hay nada en pausa"; return 0; }
  dice "volverían a encenderse en este equipo (la otra laptop debe estar apagada o dormida):"
  ( cd "$base" && find . -type l | sed 's|^\./|  |' | sort )
  if [ "$APLICAR" = 0 ]; then dice "[simulación] agregue --aplicar"; return 0; fi
  exigir_root
  while read -r r; do
    [ -d "/$(dirname "$r")" ] || install -d -o "$(stat -c %u "$base/$r")" -g "$(stat -c %g "$base/$r")" "/$(dirname "$r")"
    cp -a -- "$base/$r" "/$r"; rm -f -- "${base:?}/$r"; n=$((n + 1))
  done < <(cd "$base" && find . -type l | sed 's|^\./||')
  find "$base" -depth -type d -empty -delete
  dice "listas: $n unidades; reinicie para que arranquen"
}

# ── trasplantar ───────────────────────────────────────────────────────────────────────────────────────────────────
verter() {   # DESTINO montado: la imagen encima, con lo que identifica a la nueva intacto y lo que se pausa en pausa
  local d="$1" nombre
  paso "copia del sistema a la laptop nueva"
  copia_rsync --delete --info=progress2 --no-inc-recursive "${NO_COPIAR[@]}" "${DE_LA_NUEVA[@]}" "$IMAGEN/" "$d/" \
    || falla "rsync falló: vuelva a correr la misma orden, sigue donde quedó" 2
  nombre="$(cat "$d/etc/hostname")"
  if grep -q '^127\.0\.1\.1' "$d/etc/hosts" 2>/dev/null; then sed -i "s/^127\.0\.1\.1.*/127.0.1.1 $nombre/" "$d/etc/hosts"; fi
  pausar "$d"
  printf 'copia de %s del %s\ntrasladada el %s\n' "$(dato "$FICHA" EQUIPO)" "$(dato "$FICHA" FECHA)" "$(date -Iseconds)" > "$d/etc/waqaychay-clon"
}
# update-grub sale 0 aunque escriba un menú sin un solo núcleo (pasó en el ensayo del 2026-12-25): se mira el resultado.
arranque_sano() {   # RAIZ UUID
  local d="$1" uuid="$2" nucleo mal=0
  nucleo="$(sed -n 's|^[[:space:]]*linux[[:space:]]\{1,\}\([^[:space:]]*\).*root=UUID='"$uuid"'.*|\1|p' "$d/boot/grub/grub.cfg" 2>/dev/null | head -1)"
  if [ -z "$nucleo" ]; then aviso "el menú de arranque no tiene ningún núcleo para esta partición"; mal=1
  elif [ ! -s "$d$nucleo" ]; then aviso "el menú apunta a un núcleo que no está: $nucleo"; mal=1
  elif [ ! -s "$d$(dirname "$nucleo")/initrd.img-${nucleo##*vmlinuz-}" ]; then aviso "falta el initramfs de $nucleo"; mal=1; fi
  grep -qs "$uuid" "$d/boot/efi/EFI/ubuntu/grub.cfg" || { aviso "la partición EFI no apunta a esta instalación"; mal=1; }
  [ -s "$d/boot/efi/EFI/ubuntu/shimx64.efi" ] || aviso "sin shim firmado: si no arranca, apague «Secure Boot» en la BIOS"
  return "$mal"
}
DESTINO=""
soltar() { [ -z "$DESTINO" ] || { umount -R "$DESTINO" 2>/dev/null || umount -Rl "$DESTINO" 2>/dev/null || true; rmdir "$DESTINO" 2>/dev/null || true; }; DESTINO=""; }
trasplantar() {
  exigir_root
  [ -b "$PART" ] || falla "$PART no es una partición"
  PART="$(readlink -f "$PART")"
  [ -d /sys/firmware/efi ] || falla "este equipo no arrancó por UEFI"
  [ ! -e "$A_MEDIAS" ] || falla "la copia del SSD quedó a medias: vuelva a capturarla en la laptop vieja"
  [ -f "$FICHA" ] && [ -d "$IMAGEN/etc" ] || falla "no hay copia del sistema en $SISTEMA"
  [ "$(dato "$FICHA" ARQUITECTURA)" = "$(uname -m)" ] || falla "la copia es de otra arquitectura"
  [ "$(lsblk -dno TYPE "$PART")" = part ] || falla "$PART no es una partición: indique la partición, no el disco entero"
  [ "$(blkid -o value -s TYPE "$PART")" = ext4 ] || falla "$PART no es ext4: instale Linux en la nueva sin cifrado y con ext4"
  [ "$(lsblk -dno MAJ:MIN "$PART" | tr -d ' ')" != "$(findmnt -no MAJ:MIN -T "$SISTEMA" | tr -d ' ')" ] || falla "$PART es el SSD de la copia"
  findmnt -rno TARGET -S "$PART" | grep -q . && falla "$PART está montada ($(findmnt -rno TARGET -S "$PART" | head -1)): arranque desde el USB en vivo y desmóntela con: sudo umount $PART"

  trap soltar EXIT; trap 'exit 130' INT; trap 'exit 143' TERM
  DESTINO="$(mktemp -d /run/waqaychay-destino.XXXXXX)"
  if [ "$APLICAR" = 1 ]; then mount "$PART" "$DESTINO"; else mount -o ro,noload "$PART" "$DESTINO"; fi
  [ -f "$DESTINO/etc/fstab" ] && [ -e "$DESTINO/etc/os-release" ] || falla "en $PART no hay un Linux instalado: instálelo primero"
  local otras efi kb total
  otras="$(otras_particiones "$DESTINO/etc/fstab" | tr '\n' ' ')"
  [ -z "$otras" ] || falla "la instalación nueva tiene particiones aparte ($otras): instálela en una sola"
  efi="$(awk '!/^[[:space:]]*#/ && $2 == "/boot/efi" { print $1 }' "$DESTINO/etc/fstab")"
  [ -n "$efi" ] || falla "la instalación nueva no declara /boot/efi"
  efi="$(findfs "$efi" 2>/dev/null || readlink -f "$efi")"; [ -b "$efi" ] || falla "no encuentro su partición EFI"
  kb="$(dato "$FICHA" KB)"; total="$(df -Pk "$DESTINO" | awk 'NR == 2 { print $2 }')"
  [ "$total" -ge $((kb + MARGEN_KB)) ] || falla "no cabe: la copia pesa $(gb "$kb") y la partición tiene $(gb "$total")"

  dice "copia:    $(dato "$FICHA" EQUIPO) · $(dato "$FICHA" SISTEMA) · $(dato "$FICHA" FECHA) · $(gb "$kb")"
  dice "destino:  $PART · $(lsblk -dno SIZE "$PART" | tr -d ' ') · disco $(lsblk -dno MODEL "/dev/$(lsblk -dno PKNAME "$PART")" 2>/dev/null | sed 's/ *$//')"
  dice "SE REEMPLAZA todo lo que hay en esa partición: $(sed -n 's/^PRETTY_NAME=//p' "$DESTINO/etc/os-release" | tr -d '"'), equipo «$(cat "$DESTINO/etc/hostname" 2>/dev/null)»"
  du -xsh "$DESTINO"/home/* 2>/dev/null | sed "s|$DESTINO||; s|^|  se pierde: |" || true
  dice "no se tocan las demás particiones; se conservan su nombre, fstab y arranque EFI ($efi)"
  if [ "$APLICAR" = 0 ]; then dice "[simulación] nada se escribió; agregue --aplicar"; return 0; fi
  local escrito="$SI"
  if [ -z "$escrito" ]; then [ -t 0 ] || falla "hace falta confirmar en la terminal"; read -rp "Para seguir escriba $(basename "$PART"): " escrito; fi
  [ "$escrito" = "$(basename "$PART")" ] || falla "no se confirmó; nada se escribió"

  verter "$DESTINO"

  paso "arranque"
  local m
  for m in dev proc sys run; do mkdir -p "$DESTINO/$m"; mount --rbind "/$m" "$DESTINO/$m"; mount --make-rslave "$DESTINO/$m"; done
  mkdir -p "$DESTINO/boot/efi"; mount "$efi" "$DESTINO/boot/efi"
  local v modo                                             # -u solo rehace el que ya existe; el que falte se crea con -c
  for m in "$DESTINO"/boot/vmlinuz-*; do
    [ -f "$m" ] || continue; v="${m##*/vmlinuz-}"; modo=-u; [ -s "$DESTINO/boot/initrd.img-$v" ] || modo=-c
    chroot "$DESTINO" update-initramfs "$modo" -k "$v" || falla "no se pudo hacer el initramfs de $v" 2
  done
  chroot "$DESTINO" grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=ubuntu --recheck \
    || chroot "$DESTINO" grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=ubuntu --no-nvram || falla "grub-install falló" 2
  chroot "$DESTINO" update-grub || falla "update-grub falló" 2
  arranque_sano "$DESTINO" "$(blkid -o value -s UUID "$PART")" || falla "la copia está puesta, pero no arrancaría. Vuelva a correr la misma orden; si se repite, no apague y pida ayuda con este mensaje" 2
  sync; soltar; trap - EXIT
  paso "listo"
  dice "Apague, quite el USB y encienda: entrará con su usuario y su contraseña de siempre."
  dice "Quedó en pausa lo que solo debe correr en una laptop. Cuando retire la vieja: sudo $SISTEMA/clonar.sh despertar --aplicar"
}

if [ "${CLONAR_BIBLIOTECA:-0}" = 1 ]; then ubicar; return 0; fi   # las pruebas llaman a las funciones sueltas
while [ $# -gt 0 ]; do
  case "$1" in
    --aplicar) APLICAR=1 ;;
    --si) [ $# -ge 2 ] || falla "--si necesita la partición"; SI="$2"; shift ;;
    -h|--help) uso; exit 0 ;;
    en-pausa) ORDEN=nombres_en_pausa ;;
    revisar|inventario|capturar|dormir|despertar) [ -z "$ORDEN" ] || falla "una orden a la vez"; ORDEN="$1" ;;
    trasplantar) [ $# -ge 2 ] || falla "trasplantar: falta la partición, por ejemplo /dev/nvme0n1p2"; ORDEN="$1"; PART="$2"; shift ;;
    *) uso >&2; falla "argumento desconocido: $1" ;;
  esac
  shift
done
[ -n "$ORDEN" ] || { uso >&2; exit 1; }
ubicar
"$ORDEN"
