---
tipo: guia_ia
estado: activo
---
# CLAUDE.md — waqaychay

Guía para el asistente. Rige la del raíz (`~/Documents/CLAUDE.md`); aquí solo lo propio. Léase antes: `README.md`,
`estado.md` y la norma que implementa: `meta/programa/04-normativa/normativa.md` §10.1–10.12 y
`meta/programa/03-arquitectura/preservacion.md`.

## Reglas que no se negocian

- **Un solo oficio: que no se pierda nada.** Waqaychay copia y comprueba. **No limpia, no libera espacio, no vigila
  la memoria** (decisión del autor, 2026-12-07): borrar y guardar son criterios opuestos y no comparten programa. El
  cuidado del disco es de `pichay`; la vigilancia del sistema, de `scripts-linux`. Si alguien pide meter limpieza
  aquí, se discute antes con el autor, no se hace.
- **Nada del autor entra en este repo.** Las listas que nombran a su cliente (`repos.txt`, `incluir-nube.txt`,
  `excluir-nube.txt`) y su `registro/` viven en `WAQAYCHAY_DATOS`, fuera. Una ruta de su trabajo, de su vault o de
  sus carpetas sensibles escrita aquí es un fallo, no un detalle (regla 7 del raíz).
- **Las unidades se renderizan desde `systemd/*.in`; la instalada no se edita.** `bin/respaldar.sh instalar`
  (simula sin `--aplicar`) las escribe en `~/.config/systemd/user`, habilita los cuatro timers y deja apagados los
  que nombra `APAGADAS`. Una corrección va **en la plantilla**: editar la unidad instalada funciona hasta el
  siguiente `instalar`, que la sobrescribe en silencio (N 7.2). El instalador comprueba además que la carpeta de
  inicio no se haya colado literal en la unidad renderizada (N 5.1) y se niega a instalarla si pasó.
- **`APAGADAS` es una decisión, no un olvido.** Hoy vale `respaldo-nube respaldo-nube-check`: el autor decidió el
  2026-12-07 **no querer copia en la nube por ahora**. Se instalan y no se habilitan; `instalar` las deshabilita
  activamente, para que volver a instalar no reviva lo que el autor apagó. No se habilitan sin que él lo pida.
- **Los seis timers son producción.** `respaldo-documents`, `integridad-manifiesto`, `integridad-git`,
  `integridad-sqlite`, `respaldo-nube` y `respaldo-nube-check` ejecutan `bin/respaldar.sh` desde
  `~/.config/systemd/user/*.service` con `%h`. Un cambio en la CLI o en el nombre del archivo se prueba con
  `--dry-run` y corriendo el servicio de verdad (`systemctl --user start respaldo-documents.service`, que debe salir
  0 y sellar) **antes** de confirmarlo. Un respaldo que deja de correr sin que nadie se entere es el peor fallo
  posible de este repo, y por eso existe `bin/respaldar.sh verificar`: comprueba que cada unidad apunta a un
  ejecutable que existe y que ningún sello está vencido, y sale 2 si algo no corre. **Córralo después de
  cualquier movimiento o renombre**, y no confíe en que alguien lea esta advertencia.
- **Un `.service` correcto no basta: lo que dispara es el `.timer`.** `verificar` comprueba que cada timer esté
  `enabled` y `active` y muestra su próxima ejecución, porque un timer deshabilitado, enmascarado o recién instalado
  no se nota hasta que el sello envejece —hasta 35 días con el mensual— y entretanto «instalado» se confunde con
  «funcionando». La consulta a systemd se salta si `SYSTEMD_USUARIO_DIR` apunta a otro sitio: así las pruebas no
  leen la máquina real.
- **Un sello viejo tiene dos causas opuestas, y `verificar` y la ventana las distinguen.** O la tarea está rota
  (arregle la unidad) o systemd la **saltó** por `ConditionPathIsMountPoint` porque el disco no estaba puesto
  (enchúfelo y córrala a mano). Se ven igual en el sello, y systemd cuenta la saltada como `Result=success`, así
  que se mira el diario: pasó de verdad, y nadie lo supo en más de un mes.
- **La ventana no reimplementa nada, y el contrato es `datos`.** `studio/` lee `bin/respaldar.sh datos` y lanza
  subcomandos; el guion sigue siendo la **única** puerta de escritura. Si a una vista le falta un dato, **se amplía
  el JSON**: no se calcula en Python ni en QML, porque portar el veredicto daría dos respuestas posibles a la única
  pregunta que esta herramienta contesta. `verificar` y `datos` salen de las mismas funciones (`estado_unidad`,
  `estado_sello`) a propósito. Al tocar `verificar`, córralo antes y después y compare la salida; `tests/test_datos.py`
  lo vigila. Subir la `version` del JSON obliga a subir `VERSION_CONTRATO` en
  `studio/waqaychay_app/services/motor.py`.
- **La ventana real no se captura ni se lee: se enseña y se prueba sobre la muestra** (`studio/muestra.py`, datos
  inventados y un `respaldar.sh` de pega que no copia aunque se pulse «Correr»; `studio/capturar.py` la fotografía y
  `tests/test_ventana.py` la pulsa). Si `datos` gana un campo, **la muestra lo gana en el mismo commit**.
- **Una copia y su timer son una sola fila**: el estado es el peor de los dos niveles del contrato y, a igual
  gravedad, se nombra el timer. No se vuelva a separar en «Copias» y «Tareas»: el caso que importa —sello al día,
  timer deshabilitado— solo se veía cruzando las dos.
- **Solo borra en la rotación declarada y dentro de la sede.** `borrar_rotado()` se niega a borrar fuera de
  `$RESPALDOS_DIR` o fuera de una rotación nombrada. Esa guarda no se relaja ni se rodea.
- **El espejo es la imagen fiel de `$HOME`**: cada origen va a `espejo/home/<su ruta relativa a $HOME>`, calculada,
  nunca escrita a mano ni aplanada. Un origen fuera de `$HOME` falla con su motivo; uno que resuelve a `$HOME` a
  secas (una carpeta XDG sin configurar) se omite con aviso y **no** tumba la corrida entera.
- **Las tres de fijeza disparan a diario** (`*-*-* 06:00:00`, desde el 2026-12-07, aprobado por el autor él mismo
  en sesión) **y la guarda de periodo decide si toca**: `manifiesto` se salta si el `<AAAA-MM>.sha256` del mes ya
  existe; `git` y `sqlite`, si su sello tiene menos de 144 h. `--forzar` lo salta todo. **No se vuelva a espaciar el
  `OnCalendar=` a «mensual» o «semanal» creyendo que se corrige un despiste**: es deliberado y lo pidió el autor.
  El motivo: la unidad lleva `ConditionPathIsMountPoint`, y una cadencia espaciada da **una sola oportunidad por
  periodo**. Si el disco no está puesto a esa hora exacta, systemd salta la unidad, la cuenta como `Result=success`
  y la siguiente oportunidad es el periodo siguiente. Pasó: el manifiesto mensual se saltó una vez y estuvo más de
  un mes sin correr. `Persistent=true` no rescata este caso, porque el timer sí disparó; lo que no se cumplió fue
  la condición. Con guarda, la tarea corre **la primera vez que el disco esté puesto**, no en un minuto concreto.
- **Rutas solo por `core/env.sh` / `core/env.py`**, y una variable nueva entra en los dos (regla 2 del raíz).
- **Simula por defecto donde se pueda**: `--dry-run` no escribe, no borra y no sella.
- Repo **público** (`achalmed/waqaychay`) con **licencia MIT** (N 6.7); los datos del autor, fuera, por `WAQAYCHAY_DATOS`.

- **Los programas externos se declaran, no se escriben aquí**: `programas.tsv` y `ajustes.txt` viven en
  `WAQAYCHAY_DATOS`. `ajustes.txt` se lee clave por clave y nunca con `source`. La rotación va en `ExecStartPost` y no
  dentro de `programa`: así solo corre tras una copia buena y un reemplazo del propio programa puede sustituirla.

- **`bin/clonar.sh` es autónomo**: en la laptop nueva corre desde el SSD, sin `core/`. No particiona ni formatea, y no se le
  agrega. Pide root: el asistente no lo corre con `--aplicar`; se prueba con `tests/test_clonar.py` y en máquina virtual.

## Trampas

- **Un render de prueba va a otro sitio con `SYSTEMD_UNIDADES_DIR`**; desde un worktree, `instalar --aplicar` se niega a
  tocar las unidades reales (el 2026-12-25 un ensayo las dejó unos segundos apuntando a una copia de trabajo).

- **Las pruebas no dependen de pytest**: `tests/run.sh` usa pytest si está y `unittest` si no. Una
  migración de conda en otra sesión dejó la máquina sin pytest en ningún intérprete a media verificación. Las
  pruebas de un respaldo no pueden depender del entorno que otro esté cambiando.
- **Las rutas de las pruebas se buscan, no se cuentan**: `_raiz_real()` sube hasta el ancestro que tiene
  `core/env.sh`. Contar carpetas (`parents[3]`) ataba las pruebas a dónde viviera el repo, y al salir de
  el repo de gobierno las cinco se rompieron.
- Sin el SSD montado no hace nada y sale 0: `RESPALDAR_PRUEBA_MONTADO=1` es **solo** para las pruebas.
- Las pruebas montan un `$HOME` falso; su raíz tiene que colgar de él (`$tmp/home/Documents`), porque el espejo exige
  que todo origen esté bajo `$HOME`. Y fijan `MUSIC_DIR`, `TEMPLATES_DIR` y `DESCARGAS_DIR` a mano: sin
  `~/.config/user-dirs.dirs`, `xdg-user-dir` devuelve `$HOME` a secas y la prueba dependería de la máquina.
- El manifiesto de sumas y el espejo **no usan las mismas exclusiones** hoy: `excluir-espejo.txt` excluye los worktrees de Claude y el `find` de `manifiesto()` no, así que RQ-PRE-01 falla de forma permanente en el doctor.
  Es deuda conocida y la decisión de qué queda bajo fijeza es del autor (`meta/estado.md §Por hacer`).
- El doctor lee `COPIAS_RAICES`, `COPIA_HOME` y `REGISTRO_RESPALDOS` de `meta/doctor/config.py`: si cambia dónde
  escribe esta herramienta, se cambian ahí en el mismo commit.

## Verificar

```bash
bin/respaldar.sh verificar              # sale 2 si alguna unidad apunta a un ejecutable que no existe
bin/respaldar.sh datos | python3 -m json.tool   # el contrato de la ventana (studio/README.md §Verificar)
bin/respaldar.sh instalar               # simula; con --aplicar renderiza las unidades y habilita los timers
bin/respaldar.sh --dry-run espejo
tests/run.sh                            # pytest si lo hay, unittest si no
bash -n bin/respaldar.sh
systemctl --user start respaldo-documents.service && systemctl --user show respaldo-documents.service -p Result
python3 core/suites.py validar          # desde ~/Documents
python3 core/archivos.py validar waqaychay
```
