---
tipo: readme
estado: activo
---
# waqaychay/ — Waqaychay, la copia y la integridad del ecosistema

<!-- suite:inicio -->
**Suite `waqaychay`** · objetivo *sistema* · estado *activo* · - · interfaz cli+gui

copia 2 en espejo diario al SSD con papelera de 30 días y, a diario con guarda de periodo, manifiesto de sumas, git fsck con bundles e integridad SQLite; instala sus propias unidades desde systemd/*.in, lleva además las copias de programas externos (corre su guion, comprueba, sella y rota por días) y se ajusta con «ajustar»; copia el sistema operativo entero y lo lleva a otra laptop (bin/clonar.sh, con sudo); sella registro/*.ultimo para el doctor (P01–P06) y da el mismo estado en JSON («datos») a su ventana, Waqaychay Studio

- Escribe en: externo, archivos · simula por defecto: no
- Entrada: ~/Documents, ~/Zotero, ~/Pictures, ~/Videos, ~/.dotfiles, koreader-respaldo, osint-autoauditoria, ~/Music, ~/Templates, ~/Downloads y ~/.config/systemd/user; de WAQAYCHAY_DATOS: repos.txt, incluir-nube.txt y excluir-nube.txt (generados del manifiesto del autor), programas.tsv (los programas con guion de copia propio) y ajustes.txt (lo escribe «ajustar»)
- Depende de: gui-comun (paquete gui_comun 4.6 o posterior, solo la ventana), python3-pyside6 y qml6-module-org-kde-kirigami (solo la ventana), core/env.sh, core/shell-lib/logger.sh, core/py-common/manifiesto.py, rsync, git, python3, restic (solo nube; apagada por decisión del autor el 2026-12-07)
- Nota: la ventana (studio/, Waqaychay Studio) lee el JSON de «respaldar.sh datos» y no reimplementa nada: el guion es la única puerta de escritura. Sale de meta/respaldos el 2026-12-07 para poder publicarse; los datos del autor (repos.txt, incluir-nube.txt, excluir-nube.txt y registro/) se quedan en WAQAYCHAY_DATOS, fuera de esta herramienta. La corren cuatro timers habilitados —respaldo-documents, integridad-manifiesto, integridad-git e integridad-sqlite, los tres de fijeza a diario con guarda de periodo— y dos apagadas a propósito, respaldo-nube y respaldo-nube-check (el autor no quiere copia en nube por ahora); las seis salen de systemd/*.in con «respaldar.sh instalar» y solo borra en la rotación declarada y dentro de la sede

Comandos:

```bash
bin/respaldar.sh verificar
bin/respaldar.sh datos
bin/respaldar.sh --dry-run espejo
bin/respaldar.sh espejo
bin/respaldar.sh instalar
studio/main.py
```

<sub>Bloque generado desde `suite.yml` por `core/suites.py generar` (2026-12-25); no se edita a mano.</sub>
<!-- suite:fin -->

<!-- suites:inicio -->
Suites de esta carpeta (1); índice global en `meta/INDICE_SCRIPTS.md`. Patrón: M main · C config · L lib.

| Suite | Carpeta | Objetivo | Escribe en | Simula | Timer | Estado | Patrón |
|---|---|---|---|---|---|---|---|
| `waqaychay` | [waqaychay](./) | sistema | externo, archivos | no |  | activo | `···` |

<sub>Bloque generado desde los `suite.yml` por `core/suites.py generar` (2026-12-25); no se edita a mano.</sub>
<!-- suites:fin -->

**Waqaychay** («guardar, conservar») hace una sola cosa: que no se pierda nada. Es la herramienta de preservación del
ecosistema, y nació el 2026-12-07 al salir del repo de gobierno para poder publicarse.

**No limpia, no libera espacio, no vigila la memoria.** Eso son otros oficios, y van en otros programas: borrar y
guardar son criterios opuestos —uno acierta cuando quita y el otro acierta cuando no pierde— y no comparten programa.

## Qué es

La herramienta de preservación del ecosistema: hace la copia 2 (el espejo diario al SSD), la copia 3a (la nube) y
las comprobaciones de integridad que demuestran que lo copiado sigue siendo lo que era.

## Uso

| orden | qué hace | cadencia |
|---|---|---|
| `bin/respaldar.sh espejo` | **copia 2**: `rsync -a --delete` de `$HOME` al SSD, con papelera de 30 días y verificación por SHA-256 de una muestra de lo transferido | diaria 05:00 |
| `bin/respaldar.sh manifiesto` | sumas SHA-256 del origen → `manifiestos/<AAAA-MM>.sha256` | se intenta a diario; uno al mes |
| `bin/respaldar.sh git` | `git fsck` de los repos y bundle de los que no tienen remoto | se intenta a diario; cada 144 h |
| `bin/respaldar.sh sqlite` | `integrity_check`, volcado SQL y copia binaria de las bases | se intenta a diario; cada 144 h |
| `bin/respaldar.sh nube` | **copia 3a** cifrada con `restic` | **apagada** por decisión del autor (2026-12-07) |
| `bin/respaldar.sh nube-check` | comprueba la copia 3a | apagada con la anterior |
| `bin/respaldar.sh verificar` | que las seis unidades apunten a un ejecutable que existe, que su timer vaya a disparar y que ningún sello esté vencido; no escribe | a mano, y después de cualquier movimiento |
| `bin/respaldar.sh datos` | lo mismo que `verificar`, más la papelera y los repos sin remoto, en JSON con versión; es el contrato que lee la ventana. Solo lee | la ventana, cada vez que mira |
| `bin/respaldar.sh instalar` | renderiza `systemd/*.in` en `~/.config/systemd/user`, habilita los cuatro timers y deja apagados los de `APAGADAS` | a mano; simula sin `--aplicar` |
| `bin/respaldar.sh desinstalar` | los detiene y los borra | a mano; simula sin `--aplicar` |

| `bin/respaldar.sh programa ID` | la copia de un programa externo: corre **su** guion, comprueba lo que dejó (`SHA256SUMS` o el comprimido) y sella | la hora de cada uno |
| `bin/respaldar.sh rotar ID` | borra las copias de ese programa que pasaron de sus días; nunca deja menos de tres ni toca lo guardado a mano | tras cada copia buena (`ExecStartPost`) |
| `bin/respaldar.sh comprobar ID` | vuelve a leer la última copia de ese programa; no escribe | a mano |
| `bin/respaldar.sh ajustar COPIA …` | `--hora HH:MM`, `--guardar N` y, en un programa, `--encender` o `--apagar` | a mano; simula sin `--aplicar` |

Cada corrida deja un sello ISO 8601 en `registro/<orden>.ultimo`, que el doctor lee **aunque el SSD no esté montado**.
Con `--dry-run` simula: no escribe, no borra y no sella.

El espejo copia a `espejo/home/<ruta relativa a $HOME>`, la **imagen fiel** de la casa, así que restaurar es un solo
mandato:

```bash
rsync -a "$RESPALDOS_DIR/espejo/home/" "$HOME/"
```

Solo borra en las rotaciones declaradas (papelera a los 30 días, volcados `n = 8`, bundles `n = 2` por repo,
manifiestos 12, y los días de cada programa; todas se cambian con `ajustar`) y **solo dentro de la sede**: `borrar_rotado()` se niega a borrar fuera de ella.

## Estructura

| carpeta / archivo | qué es |
|---|---|
| `bin/respaldar.sh` | la herramienta entera: los seis subcomandos, `verificar`, `datos`, `instalar` y `desinstalar` |
| `studio/` | Waqaychay Studio, la ventana; lee `datos` y lanza subcomandos (`studio/README.md`) |
| `systemd/*.in` | las plantillas de las seis unidades propias y la de los programas (`programa.*.in`); la instalada es un producto y no se edita (N 7.2) |
| `excluir-espejo.txt` | lo que el espejo no copia, genérico |
| `suite.yml` | el contrato de suite (`core/suite.schema.yml`) |
| `tests/` | simulación, destino de solo lectura, SSD sin montar, el contrato de `datos` y la ventana |

## Las unidades

Las seis unidades viven aquí como plantillas, `systemd/<nombre>.{service,timer}.in`, y se ponen con
`bin/respaldar.sh instalar --aplicar`. **La unidad instalada es un producto**: no se edita a mano, se corrige la
plantilla y se vuelve a instalar. Hasta el 2026-12-07 existían solo como archivos sueltos en
`~/.config/systemd/user`, fuera de todo repo: el programa que hace las copias era el único sin copia de sí mismo.

Las tres de fijeza —manifiesto, git y sqlite— **disparan a diario y la guarda de periodo decide si toca**. No es que
hagan el trabajo cada día: el manifiesto no se repite si el del mes ya existe, y git y sqlite se saltan si corrieron
hace menos de 144 h. Lo que cambia es el número de oportunidades de encontrar el SSD enchufado. Antes disparaban un
minuto al mes o a la semana, y el 2026-12-01 el manifiesto se saltó porque el disco no estaba puesto a las 06:57:
systemd lo contó como éxito y la siguiente oportunidad era el 1 de enero. **859 horas sin poder detectar corrupción,
sin un solo aviso.** `Persistent=true` no rescata eso, porque el timer sí disparó; lo que falló fue la condición.

`APAGADAS` nombra las unidades que se instalan pero **no** se habilitan. Hoy son las dos de la nube, por decisión del
autor del 2026-12-07: no quiere copia en la nube por ahora. El código y las unidades se quedan enteros, así que volver
es habilitar un timer, no reescribir un programa. `verificar` no las toma por fallo —están apagadas a propósito— pero
sigue avisando de que **no hay ninguna copia fuera de casa**: las dos que hay viven en la misma habitación, y un robo,
un incendio o un cifrado se las lleva juntas. Ese aviso es un riesgo aceptado, no un error que esconder.

## Las copias de otros programas

Un programa con base de datos sabe volcarse a sí mismo: aquí **no se reimplementa su volcado**. Se le lleva la hora, los
días que se guarda, la comprobación, el sello y el aviso si dejó de correr. Se declaran en
`$WAQAYCHAY_DATOS/programas.tsv` (privado), separados por tabuladores y sin campos vacíos:

```text
# id	unidad	orden	destino	patron	hora	guarda	estado	simular
tienda	respaldo-tienda	tienda/respaldar.sh	servicios/tienda	@	03:00	6	encendida	--simular
```

`orden` es relativa a `~/Documents`; `destino`, a `$RESPALDOS_DIR`; `patron` es el nombre de cada copia con `@` en lugar de
`AAAA-MM-DD_HHMM`; `guarda` son días (0 = la rota su propio guion); `simular`, la bandera con que simula, o `-`. Después de
añadir una línea, `instalar --aplicar`: la unidad que hubiera con ese nombre se guarda en `unidades-anteriores/`.

Si un reemplazo de systemd (`<unidad>.timer.d/*.conf`) ya fija la hora o la rotación, manda él: `ajustar` se niega y dice
cuál es, en vez de aceptar un ajuste que no regiría.

## El sistema entero, y llevarlo a otra laptop

`bin/clonar.sh` guarda el equipo completo (programas, `/etc`, cuentas, llaves, bases de los contenedores y archivos) en
`$RESPALDOS_DIR/sistema` y lo pone sobre un Linux recién instalado en otra laptop. **No particiona ni formatea**: eso lo hace
el instalador, y aquí solo se reemplaza el contenido de la partición raíz. Todo simula sin `--aplicar`.

```bash
bin/clonar.sh revisar                       # si el equipo se puede clonar, cuánto ocupa y si cabe
sudo bin/clonar.sh capturar --aplicar       # la primera vez copia todo; después, solo lo que cambió
```

El día del cambio:

1. En la laptop nueva, instale la misma versión de Kubuntu en una sola partición ext4, sin cifrar. Puede convivir con Windows.
2. En la vieja, `sudo bin/clonar.sh dormir --aplicar`, reinicie y vuelva a correr `capturar`. Así nada cambia después de la copia.
3. En la nueva, arranque otra vez desde el USB («probar», sin instalar), conecte el disco y ubique la partición con `lsblk`.
4. Desde la carpeta `sistema` del disco: `sudo bash clonar.sh trasplantar /dev/PARTICIÓN`. Lea lo que haría y repita con
   `--aplicar`; pide escribir el nombre de la partición. Si se corta, la misma orden sigue donde quedó.
5. Encienda la nueva sin el USB: entra con el usuario y la contraseña de siempre. Con la vieja ya apagada,
   `sudo bash clonar.sh despertar --aplicar` y reinicie.

La nueva conserva su `fstab`, su nombre, su machine-id y su partición EFI. Lo que solo debe correr en un equipo a la vez queda
en pausa: por omisión, `tailscaled` y todos los timers del usuario; la lista propia va en `$WAQAYCHAY_DATOS/pausar-en-clon.txt`,
una línea `sistema PATRÓN` o `usuario PATRÓN` por unidad. Con una tarjeta NVIDIA, falta `sudo ubuntu-drivers install`.

La copia lleva contraseñas y llaves sin cifrar, igual que el espejo: solo root puede abrirla, pero quien tenga el disco en la
mano puede leerla.

**Sin clonar.** El espejo diario deja en `$RESPALDOS_DIR/sistema/inventario/` los paquetes de apt, snaps, flatpaks, orígenes de apt y unidades.
Con eso, el gestor de dotfiles (la configuración) y `$RESPALDOS_DIR/espejo/home/` (los archivos) se rehace el equipo desde cero.

**Límites.** Solo UEFI y una raíz ext4 única; con cifrado, LVM o `/home` aparte se niega. Las pruebas cubren la captura, el
vertido, la pausa y el menú de arranque en un sistema de juguete. El recorrido entero, con dos encendidos por UEFI, se ensayó
en una máquina virtual el 2026-12-25 con un Ubuntu mínimo; no se ha probado con «Secure Boot» encendido ni en otra laptop.

## La ventana

**Waqaychay Studio** (`studio/main.py`) contesta de un golpe lo que antes solo se sabía leyendo registros:
qué copia está al día, qué hizo cada timer y cuándo (**y cuántas veces systemd la saltó** sin dar fallo),
qué hay en la papelera y cuándo rota, qué repos no tienen remoto, y que no hay copia fuera de casa. **No
reimplementa nada**: lee `respaldar.sh datos`, de las mismas funciones que usa `verificar`. Ver `studio/`.

## Límites

No libera espacio ni vigila la memoria: eso son otros oficios y otros programas. No sabe nada del autor hasta que
`WAQAYCHAY_DATOS` le dice dónde están sus listas. Sin el SSD montado no hace nada y sale 0.

## Qué NO lleva este repo

Los datos del autor. Las tres listas que dicen qué repos y qué carpetas se copian se generan de su manifiesto privado
y **nombran a su cliente**, así que viven aparte, donde apunte `WAQAYCHAY_DATOS` (por defecto el repo de gobierno):
`repos.txt`, `incluir-nube.txt`, `excluir-nube.txt`, `registro/` y `manifiestos/`. Esta herramienta no sabe nada de
nadie hasta que esa variable le dice dónde mirar. Por eso puede publicarse.

`excluir-espejo.txt` sí viaja aquí: es genérico (dependencias instaladas, entornos virtuales, cachés y miniaturas regenerables) y se
puede sustituir con `WAQAYCHAY_EXCLUIR_ESPEJO`.

## Rutas

Todas por `core/env.sh` / `core/env.py`: `ARCHDISK_DIR`, `RESPALDOS_DIR`, `DOCS_ROOT`, `ZOTERO_DIR`, `PICTURES_DIR`,
`VIDEOS_DIR`, `MUSIC_DIR`, `TEMPLATES_DIR`, `DESCARGAS_DIR`, `DOTFILES_DIR`, `KOREADER_RESPALDO_DIR`,
`HUELLA_DATOS_DIR`, `WAQAYCHAY_DIR`, `WAQAYCHAY_DATOS`. Nunca una carpeta de inicio escrita a mano.

## Verificar

```bash
bin/respaldar.sh verificar             # ¿sigue corriendo el respaldo? sale 2 si alguna unidad está rota
bin/respaldar.sh --dry-run espejo      # simula: ni escribe, ni borra, ni sella
tests/run.sh                           # pytest si lo hay, unittest si no
bash -n bin/respaldar.sh
systemctl --user list-timers 'respaldo-*' 'integridad-*'
bin/respaldar.sh instalar              # simula: dice qué unidad escribiría y cuál dejaría apagada
bin/respaldar.sh datos | python3 -m json.tool   # el contrato de la ventana: JSON válido y versionado
```
