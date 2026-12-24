---
tipo: readme
estado: activo
---
# studio/ — Waqaychay Studio, la ventana (QML + Kirigami sobre `gui-comun` 4.6 o posterior)

La ventana de Waqaychay. Existe por una razón concreta: hasta que la hubo, las cuatro preguntas de abajo
solo se contestaban leyendo registros, y la que importa —«¿sigue corriendo el respaldo?»— se contestaba
mal, porque **una tarea saltada y una tarea correcta se ven idénticas** en el sello y en el estado del
servicio. Cuando systemd no arranca una unidad porque falló una condición (`ConditionPathIsMountPoint`:
el SSD no estaba puesto), lo cuenta como `Result=success`. Distinguirlas exige leer el diario, y nadie
lee el diario. El 2026-12-01 el manifiesto se saltó por eso y estuvo 36 días sin correr, sin un aviso.

## Lo que se ve

Arriba, **cinco cifras** que contestan de un golpe (y llevan, al pulsarlas, a donde se explican): cuántas copias
están al día, cuándo es la próxima corrida y de cuál, cuánto ocupa la papelera del espejo, cuántos repos no tienen
remoto y si hay copia fuera de casa. Debajo, tres vistas:

| vista | la pregunta que contesta |
|---|---|
| **Copias** (`Ctrl+1`) | qué copia está al día y cuál no, **y si va a volver a correr**: una fila por copia con el sello (`registro/*.ultimo`), su edad en una barra que se llena al vencer —los mismos umbrales que vigilan `verificar` y el doctor (P01–P06)—, cuándo se selló y cuándo dispara su timer. Si algo pide mirada, una nota corta debajo («saltada 3 veces: el disco no estaba puesto»); el porqué entero y el calendario, en el panel de detalle |
| **Papelera** (`Ctrl+2`) | qué hay en la papelera del espejo, cuánto ocupa cada día y cuándo lo borra la próxima corrida de `espejo` |
| **Repos** (`Ctrl+3`) | qué repos no tienen remoto —los que `respaldar.sh git` empaqueta en bundles— y si su bundle existe; sin remoto y sin bundle, de ese repo no hay copia en ninguna parte |

**Una copia y su timer son una sola fila.** Hasta el 2026-12-24 eran dos vistas, «Copias» y «Tareas», y había que
cruzarlas a ojo para ver el caso que más importa: un sello al día cuyo timer está deshabilitado. Ahora el estado
de la fila es el **peor** de los dos niveles que da el contrato —como `verificar`, que sale con el peor—, y lo que
systemd reporta se dice en palabras («en marcha», «deshabilitado», «enmascarado»), no como
`enabled/active`. A la derecha, el **panel de detalle** (`F11`) de la copia elegida: sello, plazos, próxima
corrida, calendario, timer, último disparo, cuántas veces la saltó systemd y por qué, y los botones de simular y
correr. En la Papelera y en los Repos, simular y correr actúan sobre quien hace ese trabajo (`espejo` rota la
papelera; `git` hace los bundles) y **la orden lleva el nombre de la copia** en la barra, el menú y la paleta.

**Que no hay ninguna copia fuera de casa** es la quinta cifra, siempre a la vista. Es un riesgo aceptado por el
autor (apagó la copia 3a el 2026-12-07), no un error, así que se dice como aviso y no en rojo de fallo; pero se
dice, porque callarlo sería esconderlo. Las dos copias de la nube salen **apagadas**, que es lo que son: no se
corren desde aquí.

**Ningún aviso va en una franja dentro de la ventana.** Lo que pide atención ya está en su fila y en su cifra; si
cambia con la ventana detrás, va además a la **notificación de KDE**, una vez. El resultado de `verificar` va a la
barra de estado diciendo **qué** avisa («Verificado con avisos: manifiesto hace 35 d»). Mirar los respaldos no abre
el panel inferior; se abre cuando lo pedido es leer la salida: una simulación, una copia o un fallo.

**Poco texto.** La ventana dice el dato y el nombre; la explicación está en este archivo y en la ayuda emergente.
Los estados vacíos son una línea y una acción, los rótulos tienen de una a tres palabras y el texto no se pinta con
el color de un nivel (en Lliphi Claro el naranja de aviso da 2,83:1 sobre el fondo): el nivel lo dicen la píldora,
la barra y la palabra. `tests/test_ventana.py::PocoTexto` lo vigila.

**Estrecha.** A 1024 × 640 caben las cinco cifras en un renglón y las seis copias sin desplazar. Por debajo de
900 px el marco pasa el detalle a un cajón sobre la lista: ahí arranca cerrado y lo abre elegir una copia o `F11`.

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
| `Ctrl+Shift+R` | `respaldar.sh verificar` (tampoco escribe) |
| `Ctrl+D` | simula la copia elegida: ni escribe, ni borra, ni sella |
| `Ctrl+Intro` | corre la copia elegida de verdad, tras confirmar |
| `Ctrl+1` · `Ctrl+2` · `Ctrl+3` | Copias · Papelera · Repos |
| `↑` `↓` `Inicio` `Fin` · `Intro` | en la lista de copias: elegir · simular la elegida |
| `Ctrl+Shift+O` | abre la papelera del espejo en el gestor de archivos |
| `Ctrl+T` | escribe en la salida las órdenes de terminal equivalentes |
| `F11` · `Ctrl+Shift+F` | panel de detalle · pantalla completa |
| `F4` · `Ctrl+Alt+I` | panel inferior (la salida) · la paleta de órdenes: todo lo anterior, por su nombre |

Hasta el 2026-12-24 verificar era `Ctrl+V`, simular `Ctrl+S` y la papelera `Ctrl+P`: pegar, guardar e imprimir.
Ninguna orden propia pisa ya un atajo de costumbre, y una prueba lo vigila.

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
| `waqaychay_app/qml/` | `Main.qml` (cifras, selector y vistas) y, en `componentes/`, las tres vistas y el panel de detalle |
| `muestra.py` | datos inventados con la forma del contrato y un `respaldar.sh` de pega: cinco casos (`normal`, `al_dia`, `sin_disco`, `vacia`, `rota`) |
| `capturar.py` | fotografía la ventana sobre la muestra, sin pantalla, en el esquema que se le diga |

## Verificar

```bash
QT_QPA_PLATFORM=offscreen /usr/bin/python3 studio/main.py --smoke   # se construye y sale
/usr/bin/python3 studio/main.py                                      # la ventana de verdad
/usr/bin/python3 studio/main.py --muestra                            # sobre datos inventados: no toca nada real
/usr/bin/python3 studio/capturar.py salida.png --vista papelera --caso sin_disco --esquema <archivo.colors>
bin/respaldar.sh datos | python3 -m json.tool                        # el contrato que lee
tests/run.sh                                                         # el contrato, la ventana y lo demás
```

Corre con el Python del sistema (`/usr/bin/python3`), el único cuyo Qt carga los módulos QML de KDE; el
PySide6 de un entorno de pip o de conda no sirve. `gui_comun` entra como paquete de pip (`pip install
gui-comun`) y, en el espacio de trabajo, se encuentra el repo `gui-comun/` subiendo carpetas.

**La ventana real no se captura**: enseña las rutas, los repos y la papelera del autor, y este repo es público.
Para enseñarla —en un README, en un informe, en una prueba— se usa la muestra: `muestra.py` no nombra nada de
nadie y su motor de pega no copia, no borra y no sella aunque se pulse «Correr». Una captura con `--simular` o con el diálogo de error
enseña la ruta del motor de pega, que cuelga de la caché del usuario: esa no se guarda en ningún documento.

`tests/test_ventana.py` abre una ventana sin pantalla por prueba: con la máquina cargada la suite entera pasa de
los cuatro minutos. Se corre en segundo plano; no se recorta.
