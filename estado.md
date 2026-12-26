---
tipo: estado
estado: activo
actualizado: 2026-12-25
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
nombran a su cliente, y este repo está pensado para publicarse. La historia completa sigue en `meta`, que es privado.

**Guarda de periodo, cadencia diaria y unidades versionadas (2026-12-07; el autor lo aprobó él mismo en sesión).**
`manifiesto`, `git` y `sqlite` ya no dependen de correr en un minuto concreto: disparan `*-*-* 06:00:00` y la guarda
decide, saltándose solas si su trabajo del periodo está hecho, así que lo hacen la primera vez que el disco esté
puesto. El motivo: el manifiesto mensual se saltó una vez por disco ausente y estuvo más de un mes sin correr, sin
que nada fallara ni avisara. Se vio funcionar en vivo: al habilitarlas, `enable --now` las arrancó y las dos dijeron
que no les tocaba («2026-12.sha256 ya existe», «ya corrió hace menos de 144 h»). De paso se cerró un hueco peor: las
seis unidades existían **solo** como archivos sueltos en `~/.config/systemd/user`, sin estar en ningún repo, así que
no se podían revisar en un diff ni reponer en una máquina nueva. Ahora son plantillas en `systemd/*.in`, con
`instalar` y `desinstalar` que simulan sin `--aplicar`.

**La copia en la nube queda apagada (2026-12-07), por decisión del autor:** «no quiero respaldos en nube por ahora».
Las dos unidades se instalan y no se habilitan (`APAGADAS`), el código se queda entero y `verificar` no las toma por
fallo, pero sigue avisando de que no hay ninguna copia fuera de casa. El riesgo es conocido y aceptado, no escondido.

**La ventana, hecha (2026-12-07).** Waqaychay Studio vive en `studio/` (QML + Kirigami sobre `gui_comun` como
paquete de pip) con las cuatro vistas que el autor pidió —Copias, Tareas, Papelera y Repos—, vista funcionar con
los datos de esta máquina. Arriba de todo dice que no hay copia fuera de casa, y las dos de la nube salen apagadas
y no como fallo. **No reimplementa nada**: para que no vuelva a calcular si una copia está al día, el guion ganó un
subcomando `datos` (JSON con versión, como el de `pichay`) y `verificar` se refactorizó para que los dos salgan de
las **mismas** funciones, `estado_unidad` y `estado_sello`; `verificar` da la misma salida y el mismo código que
antes, y las pruebas lo vigilan. Escribir el contrato destapó tres cifras que mentían —una clave repetida en el
JSON de la papelera, la rotación corrida un día y un «saltó 0 veces» sin saltos en el diario—: corregidas, con
prueba. Cada vista, los atajos y el porqué, en `studio/README.md`.

**Licencia MIT y repo público (2026-12-07).** El autor pidió ponerle `LICENSE` y subirlo: lleva el MIT de la casa,
el mismo archivo que `pichay`, `gui-comun` y los studios, y el remoto es `achalmed/waqaychay` (N 6.7 · RQ-SEC-06).

**La ventana, modernizada (2026-12-24; rama `claude/modernizacion-8804f8`, sin fusionar).** «Copias» y «Tareas» son
una sola lista (el peor de los dos niveles del contrato, que sigue en la versión 1), con cinco cifras, panel de
detalle y poco texto. Probada solo sobre `studio/muestra.py`; el detalle, en `studio/README.md`.

## En curso

Nada: los timers habilitados corren desde aquí, los de la nube están apagados a propósito y la ventana solo lee.
**Las copias de otros programas y los ajustes (2026-12-25; lo pidió el autor).** Dos programas llevaban su respaldo con
guion y timer propios que Waqaychay no conocía: si dejaban de correr, nadie lo decía aquí, y sus unidades no estaban en
ningún repo. Ahora se declaran en `programas.tsv`, con `programa`, `rotar` y `comprobar`, y `ajustar` cambia la hora,
cuánto se guarda y si corre sola, también en las copias propias. El contrato `datos` pasa a la versión 2. La ventana
gana la vista «Programas» y el diálogo «Ajustar».

**El sistema entero (2026-12-25; lo pidió el autor para su laptop nueva).** `bin/clonar.sh` captura el equipo en el SSD y lo
trasplanta sobre un Linux recién instalado, con lo que solo debe correr en un equipo en pausa. El espejo deja además el
inventario de programas. El contrato `datos` pasa a la versión 3 y la ventana gana la vista «Sistema». Se ensayó entero en
una máquina virtual con UEFI: captura, negativas, traslado, dos encendidos y despertar. El ensayo destapó dos defectos ya
corregidos: `update-grub` sale 0 con un menú sin núcleos (ahora se mira el resultado) y `update-initramfs -u` no crea el que falta.

## Por hacer

- 2026-12-25 · autor: la primera captura del sistema, `sudo bin/clonar.sh capturar --aplicar`.
- 2026-12-07 · **El manifiesto de sumas y el espejo no usan las mismas exclusiones** (dueño: autor): `manifiesto()`
  lleva su propia lista de `-name` y no excluye `.claude/worktrees/`, que el espejo sí excluye, así que RQ-PRE-01
  falla siempre en el doctor. Lo limpio es que `manifiesto()` lea `excluir-espejo.txt`, pero cambia qué queda bajo
  fijeza y eso es política.
- 2026-12-07 · **No hay ninguna copia fuera de casa, y es una decisión** (dueño: autor): el autor apagó la copia 3a
  («no quiero respaldos en nube por ahora»), así que las dos copias que existen viven en la misma habitación y
  `datafw/data` (297 GB en el SSD) no tiene segunda copia en ninguna parte. Queda anotado para cuando lo reconsidere:
  basta crear `~/.config/restic/env` y quitar las dos unidades de `APAGADAS`.
- 2026-12-07 · **Un repo privado del autor guarda sus binarios fuera de git** (dueño: autor): sus PDF, imágenes y
  video están ignorados a propósito (confirmarlos haría crecer su `.git` en un orden de magnitud y, sin remoto, no
  daría ninguna copia fuera del disco interno), así que hoy los protege solo el espejo. Decidir si basta.
- 2026-12-24 · **Ver la ventana modernizada sobre los datos reales** (dueño: autor): solo se vio sobre la muestra;
  abrirla y comprobar que dice lo mismo que `bin/respaldar.sh verificar`. Tampoco se oyó con Orca.
- 2026-12-24 · **Sin historial de corridas** (dueño: autor): un calendario de corridas exigiría ampliar `datos`.
