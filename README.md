---
tipo: readme
estado: activo
---
# waqaychay/ — Waqaychay, la copia y la integridad del ecosistema

<!-- suite:inicio -->
**Suite `waqaychay`** · objetivo *sistema* · estado *activo* · - · interfaz cli

copia 2 en espejo diario al SSD con papelera de 30 días, manifiesto mensual de sumas, git fsck y bundles, integridad SQLite y copia 3 con restic; sella registro/*.ultimo para el doctor (P01–P06)

- Escribe en: externo, archivos · simula por defecto: no
- Entrada: ~/Documents, ~/Zotero, ~/Pictures, ~/Videos, ~/.dotfiles, koreader-respaldo, osint-autoauditoria, ~/Music, ~/Templates, ~/Downloads y ~/.config/systemd/user; de WAQAYCHAY_DATOS: repos.txt, incluir-nube.txt y excluir-nube.txt (generados del manifiesto del autor)
- Depende de: core/env.sh, core/shell-lib/logger.sh, core/py-common/manifiesto.py, rsync, git, python3, restic (solo nube; la copia 3 espera la cuenta del autor)
- Nota: sale de meta/respaldos el 2026-12-07 para poder publicarse; los datos del autor (repos.txt, incluir-nube.txt, excluir-nube.txt y registro/) se quedan en WAQAYCHAY_DATOS, fuera de esta herramienta. La corren los timers respaldo-documents, integridad-manifiesto, integridad-git, integridad-sqlite, respaldo-nube y respaldo-nube-check; solo borra en la rotación declarada y dentro de la sede

Comandos:

```bash
bin/respaldar.sh verificar
bin/respaldar.sh --dry-run espejo
bin/respaldar.sh espejo
bin/respaldar.sh manifiesto
bin/respaldar.sh git
bin/respaldar.sh sqlite
bin/respaldar.sh nube
```

<sub>Bloque generado desde `suite.yml` por `core/suites.py generar` (2026-12-07); no se edita a mano.</sub>
<!-- suite:fin -->

<!-- suites:inicio -->
Suites de esta carpeta (1); índice global en `meta/INDICE_SCRIPTS.md`. Patrón: M main · C config · L lib.

| Suite | Carpeta | Objetivo | Escribe en | Simula | Timer | Estado | Patrón |
|---|---|---|---|---|---|---|---|
| `waqaychay` | [waqaychay](./) | sistema | externo, archivos | no |  | activo | `···` |

<sub>Bloque generado desde los `suite.yml` por `core/suites.py generar` (2026-12-07); no se edita a mano.</sub>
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
| `bin/respaldar.sh manifiesto` | sumas SHA-256 del origen → `manifiestos/<AAAA-MM>.sha256` | mensual |
| `bin/respaldar.sh git` | `git fsck` de los repos y bundle de los que no tienen remoto | semanal |
| `bin/respaldar.sh sqlite` | `integrity_check`, volcado SQL y copia binaria de las bases | semanal |
| `bin/respaldar.sh nube` | **copia 3a** cifrada con `restic` | semanal |
| `bin/respaldar.sh nube-check` | comprueba la copia 3a | mensual |
| `bin/respaldar.sh verificar` | que las seis unidades apunten a un ejecutable que existe y que ningún sello esté vencido; no escribe | a mano, y después de cualquier movimiento |

Cada corrida deja un sello ISO 8601 en `registro/<orden>.ultimo`, que el doctor lee **aunque el SSD no esté montado**.
Con `--dry-run` simula: no escribe, no borra y no sella.

El espejo copia a `espejo/home/<ruta relativa a $HOME>`, la **imagen fiel** de la casa, así que restaurar es un solo
mandato:

```bash
rsync -a "$RESPALDOS_DIR/espejo/home/" "$HOME/"
```

Solo borra en las rotaciones declaradas (papelera a los 30 días, volcados `n = 8`, bundles `n = 2` por repo,
manifiestos 12) y **solo dentro de la sede**: `borrar_rotado()` se niega a borrar fuera de ella.

## Estructura

| carpeta / archivo | qué es |
|---|---|
| `bin/respaldar.sh` | la herramienta entera: los seis subcomandos |
| `excluir-espejo.txt` | lo que el espejo no copia, genérico |
| `suite.yml` | el contrato de suite (`core/suite.schema.yml`) |
| `tests/` | pytest: simulación, destino de solo lectura, SSD sin montar |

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
```
