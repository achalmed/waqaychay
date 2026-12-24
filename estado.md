---
tipo: estado
estado: activo
actualizado: 2026-12-24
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

**La ventana, modernizada (2026-12-24; rama `claude/modernizacion-8804f8`, sin empujar ni fusionar).** Parte del
programa `meta/programa/08-mantenimiento/modernizacion-escritorio-2026-12-24/` (allí el diagnóstico, las capturas
de antes y después y las decisiones con su fundamento). Sin perder ninguna función: **«Copias» y «Tareas» son una
sola lista** —el estado de la fila es el peor de los dos niveles del contrato, como `verificar`; `datos` sigue en la
versión 1—; cinco cifras arriba, la edad del sello en una barra, panel de detalle con simular y correr, y el
calendario y el timer en palabras. Lo engañoso, corregido: `verificar` dice **qué** avisa en vez de «lea la salida»
cada vez, mirar los respaldos no abre el panel inferior, la fila elegida se ve, ningún atajo pisa pegar, guardar
ni imprimir, y el aviso sale cuando algo cambia (barra de estado con la ventana delante, KDE con ella detrás).
`studio/muestra.py` y `studio/capturar.py` permiten enseñarla sin nada del autor, y `tests/test_ventana.py` la
**pulsa**. Todo se hizo y se probó sobre la muestra: no se corrió ninguna copia ni se abrió sobre los datos reales.
Lo que se ve y los atajos, en `studio/README.md`.

## En curso

Nada: los timers habilitados corren desde aquí, los de la nube están apagados a propósito y la ventana solo lee.

## Por hacer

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
- 2026-12-24 · **Mirar la ventana modernizada sobre los datos reales y fusionar la rama** (dueño: autor, con la
  sesión de integración del programa): solo se vio sobre la muestra. Antes de fusionar, abrirla de verdad y
  comprobar que dice lo mismo que `bin/respaldar.sh verificar`.
- 2026-12-24 · **Sin probar con lector de pantalla** (dueño: sesión de accesibilidad del programa): los nombres
  accesibles se probaron como texto y el teclado con teclas simuladas; nadie la oyó con Orca.
- 2026-12-24 · **Estrecheces** (dueño: sesión principal del programa, son del marco): por debajo de unos 900 px el
  panel de detalle tapa la lista hasta pulsar `F11`; a 1024 × 640 con el detalle abierto las cifras bajan a dos
  renglones y la sexta copia pide desplazar.
- 2026-12-24 · **El historial de corridas no está en el contrato** (dueño: autor): la ventana dice la última corrida
  y cuántas se saltaron, no qué días corrió; un calendario de corridas exigiría ampliar `datos`.

## Futuro

- Una captura de la ventana en su README: ya se puede hacer sin enseñar nada del autor
  (`studio/capturar.py`, sobre la muestra). Falta decidir si el README la lleva.
