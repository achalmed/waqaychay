---
tipo: readme
estado: activo
---
# studio/ — Waqaychay Studio, la ventana (QML + Kirigami sobre `gui-comun` 4.x)

La ventana de Waqaychay. Existe por una razón concreta: hasta que la hubo, las cuatro preguntas de abajo
solo se contestaban leyendo registros, y la que importa —«¿sigue corriendo el respaldo?»— se contestaba
mal, porque **una tarea saltada y una tarea correcta se ven idénticas** en el sello y en el estado del
servicio. Cuando systemd no arranca una unidad porque falló una condición (`ConditionPathIsMountPoint`:
el SSD no estaba puesto), lo cuenta como `Result=success`. Distinguirlas exige leer el diario, y nadie
lee el diario. El 2026-12-01 el manifiesto se saltó por eso y estuvo 36 días sin correr, sin un aviso.

## Las cuatro vistas

| vista | la pregunta que contesta |
|---|---|
| **Copias** | qué copia está al día y cuál no: el sello de cada una (`registro/*.ultimo`), su edad y los umbrales a los que avisa y vence, los mismos que vigilan `verificar` y el doctor (P01–P06) |
| **Tareas** | qué hizo cada uno de los seis timers y cuándo vuelve a disparar; si está `enabled` y `active` (un `.service` correcto no basta: lo que dispara es el `.timer`); y **cuántas veces systemd la saltó** |
| **Papelera** | qué hay en la papelera del espejo, cuánto ocupa cada día y cuándo lo borra la próxima corrida de `espejo` |
| **Repos** | qué repos no tienen remoto —los que `respaldar.sh git` empaqueta en bundles— y si su bundle existe; sin remoto y sin bundle, de ese repo no hay copia en ninguna parte |

Arriba de todo, lo que manda sobre todo lo demás: **que no hay ninguna copia fuera de casa**, con su
motivo. Es un riesgo aceptado por el autor (apagó la copia 3a el 2026-12-07), no un error, así que se dice
como información y no en rojo de fallo; pero se dice, porque callarlo sería esconderlo. Las dos unidades de
la nube salen **apagadas**, que es lo que son, y no como fallo: no se corren desde aquí.

## La ventana no reimplementa nada

`bin/respaldar.sh` sigue siendo la **única puerta de escritura**. La ventana lee `respaldar.sh datos` —JSON
con versión— y lanza subcomandos. Nada más.

Por qué así, y no portando la lógica a Python como hace un studio normal con sus servicios: este programa
es Bash y no se puede importar. Las dos opciones honestas eran duplicar en Python el veredicto sobre si el
respaldo corre —y tener entonces dos respuestas posibles a la única pregunta que esta herramienta existe
para contestar— o darle al motor un contrato de datos. Se eligió lo segundo: `verificar` y `datos` llaman a
las **mismas** funciones (`estado_unidad`, `estado_sello`), así que la terminal y la ventana no pueden
discrepar. **Si a una vista le falta un dato, se amplía el JSON del guion**; no se calcula aquí.

Lo único que la ventana escribe es correr la copia elegida, y lo confirma antes. `verificar` y `datos` no
escriben nunca. Va con `--forzar`, porque `manifiesto`, `git` y `sqlite` se saltan solas si su trabajo del
periodo está hecho y una copia pedida a mano que no hiciera nada parecería una ventana que no funciona.

## Atajos

| atajo | qué hace |
|---|---|
| `F5` | relee los sellos, los timers, la papelera y los repos (solo lee) |
| `Ctrl+V` | `respaldar.sh verificar` (tampoco escribe) |
| `Ctrl+S` | simula la copia elegida: ni escribe, ni borra, ni sella |
| `Ctrl+Intro` | corre la copia elegida de verdad, tras confirmar |
| `Ctrl+P` | abre la papelera del espejo en el gestor de archivos |

Las tres salidas de `verificar` no se aplastan a «bien» y «mal»: 0 es todo en pie, **1 es «nada roto, pero
lea los avisos»** —y hoy sale 1 siempre, porque avisa de que no hay copia fuera de casa— y 2 es que algún
respaldo no está corriendo. Solo el 2 se presenta como error. Tomar el 1 por un fallo pondría un diálogo
en cada corrida y enseñaría a cerrarlo sin leerlo, que es exactamente cómo se pierde el aviso que importa.

## Estructura

| archivo | qué es |
|---|---|
| `main.py` | el punto de entrada; sin lógica |
| `waqaychay_app/aplicacion.py` | la aplicación, el controlador y las acciones (menú, paleta, atajos) |
| `waqaychay_app/services/motor.py` | la única puerta al guion: lee `datos` y construye los subcomandos |
| `waqaychay_app/controladores/panel.py` | propiedades y modelos para el QML; redacta, no decide |
| `waqaychay_app/qml/` | `Main.qml` y las cuatro vistas en `componentes/` |

## Verificar

```bash
QT_QPA_PLATFORM=offscreen /usr/bin/python3 studio/main.py --smoke   # se construye y sale
/usr/bin/python3 studio/main.py                                      # la ventana de verdad
bin/respaldar.sh datos | python3 -m json.tool                        # el contrato que lee
tests/run.sh                                                         # el contrato, la ventana y lo demás
```

Corre con el Python del sistema (`/usr/bin/python3`), el único cuyo Qt carga los módulos QML de KDE; el
PySide6 de un entorno de pip o de conda no sirve. `gui_comun` entra como paquete de pip (`pip install
gui-comun`) y, en el espacio de trabajo, se encuentra el repo `gui-comun/` subiendo carpetas.
