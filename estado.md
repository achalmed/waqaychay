---
tipo: estado
estado: activo
actualizado: 2026-12-07
---
# estado — waqaychay

## Hecho

Nace el **2026-12-07** al salir de `meta/respaldos`, por decisión del autor: dos proyectos separados, uno que guarda
(este) y otro que libera espacio (`pichay`), porque borrar y guardar son criterios opuestos. La herramienta funciona
y los seis timers corren desde aquí, verificado con un `systemctl --user start respaldo-documents.service` que salió
0 y selló `2026-12-07T06:21:01Z`.

**El nombre lo confirmó el autor el 2026-12-07 y es definitivo: Waqaychay.** Se deja escrito porque ese día hubo una
propuesta de llamarlo «Qullqa» —el depósito donde se guardaba el abasto para los años malos, que describe bien un
respaldo— y una sesión la dio por decidida. El autor, preguntado directamente, respondió «déjalo en Waqaychay». El
nombre `qullqa` queda libre y sin uso; el proyecto de limpieza se llama `pichay`. **No se renombra este repo sin que
el autor lo pida él mismo**: un renombre aquí toca seis unidades de systemd, y `core/renombrar.py` reescribe los
textos pero no los nombres de archivo, así que un descuido deja los `.service` apuntando a un ejecutable inexistente
y el respaldo deja de correr sin que nadie se entere.

Lo que se movió: `bin/respaldar.sh`, `tests/`, `excluir-espejo.txt` y `suite.yml`. Lo que se quedó en
`meta/respaldos` (y que esta herramienta lee por `WAQAYCHAY_DATOS`): `repos.txt`, `incluir-nube.txt`,
`excluir-nube.txt`, `registro/` y `manifiestos/`, porque nombran al cliente del autor.

**La historia no se trajo.** Un `git subtree split` habría traído también la historia de las tres listas, que
nombran al despacho, y este repo está pensado para publicarse. La historia completa sigue en `meta`, que es privado.

**Guarda de periodo (2026-12-07).** `manifiesto`, `git` y `sqlite` ya no dependen de correr en un minuto concreto:
se saltan solas si su trabajo del periodo está hecho, así que pueden correr a diario y hacerlo la primera vez que el
disco esté puesto. El motivo: el manifiesto mensual se saltó una vez por disco ausente y estuvo más de un mes sin
correr, sin que nada fallara ni avisara. La guarda se hizo aquí porque es de la herramienta y no repite trabajo con
ninguna cadencia.

**Cadencia diaria y unidades versionadas (2026-12-07, segunda vuelta).** El autor aprobó el cambio él mismo, en
sesión, y se hizo entero: las tres de fijeza disparan `*-*-* 06:00:00` y la guarda decide. Se vio funcionar en vivo:
al habilitarlas, `enable --now` las arrancó y las dos dijeron que no les tocaba («2026-12.sha256 ya existe», «ya
corrió hace menos de 144 h»). De paso se cerró un hueco peor: las seis unidades existían **solo** como archivos
sueltos en `~/.config/systemd/user`, sin estar en ningún repo, así que no se podían revisar en un diff ni reponer en
una máquina nueva. Ahora son plantillas en `systemd/*.in` con `instalar` y `desinstalar` que simulan sin `--aplicar`.

**La copia en la nube queda apagada (2026-12-07), por decisión del autor:** «no quiero respaldos en nube por ahora».
Las dos unidades se instalan y no se habilitan (`APAGADAS`), el código se queda entero y `verificar` no las toma por
fallo, pero sigue avisando de que no hay ninguna copia fuera de casa. El riesgo es conocido y aceptado, no escondido.

## En curso

La ventana (Waqaychay Studio), pedida por el autor el 2026-12-07. Lo demás funciona: los cuatro timers habilitados
corren desde aquí y los dos de la nube están apagados a propósito.

## Por hacer

- 2026-12-07 · **Elegir licencia** (dueño: autor): sin `LICENSE` no puede publicarse, y la norma 6.7 la exige en un
  repo público. `filesystem-studio` tiene el mismo pendiente.
- 2026-12-07 · **El manifiesto de sumas y el espejo no usan las mismas exclusiones** (dueño: autor): `manifiesto()`
  lleva su propia lista de `-name` y no excluye `.claude/worktrees/`, que el espejo sí excluye, así que RQ-PRE-01
  falla siempre en el doctor. Lo limpio es que `manifiesto()` lea `excluir-espejo.txt`, pero cambia qué queda bajo
  fijeza y eso es política.
- 2026-12-07 · **No hay ninguna copia fuera de casa, y es una decisión** (dueño: autor): el autor apagó la copia 3a
  («no quiero respaldos en nube por ahora»), así que las dos copias que existen viven en la misma habitación y
  `datafw/data` (297 GB en el SSD) no tiene segunda copia en ninguna parte. Queda anotado para cuando lo reconsidere:
  basta crear `~/.config/restic/env` y quitar las dos unidades de `APAGADAS`.
- 2026-12-07 · **Los binarios del despacho siguen fuera de git** (dueño: autor): esa noche entró en git el registro
  en texto de Qillqa (commit `f2b72d7` de `despacho`), pero los PDF, imágenes y video quedaron ignorados a propósito:
  confirmarlos haría crecer el `.git` en un orden de magnitud y el repo no tiene remoto, así que no daría ninguna
  copia fuera del disco interno. Hoy los protege solo el espejo. Para verlo:
  `git -C despacho count-objects -vH` y `du -sh despacho/documentos`.
- 2026-12-07 · **Falta la ventana, y el autor la volvió a pedir** (dueño: autor, pedida de nuevo el 2026-12-07:
  «Waqaychay debe ser programa de escritorio también»): ver de un golpe qué copia está al día, qué hizo cada timer y
  cuándo, qué hay en la papelera y cuándo rota, y qué repos no tienen remoto. Hoy eso solo se sabe leyendo registros.
  Es un studio de la familia (QML + Kirigami sobre `gui-comun` como paquete de pip), como `filesystem-studio` y
  `pichay/studio`.

## Futuro

- La ventana (ver §Por hacer), que es lo que el autor pidió.
- Publicarlo, una vez elegida la licencia: la herramienta ya no lleva nada del autor.
