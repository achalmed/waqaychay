"""waqaychay_app/rutas.py — rutas canónicas de la ventana de Waqaychay.

Las propias (qml/, recursos/) cuelgan de studio/; el programa de terminal, de la raíz del repo. Ninguna
carpeta de inicio escrita a mano (N 5.1): lo que depende de la máquina —dónde está el SSD, dónde están los
datos del autor— lo resuelve `core/env.sh` dentro del guion, y llega a la ventana en el JSON de `datos`.
"""

from pathlib import Path

STUDIO_DIR = Path(__file__).resolve().parents[1]           # waqaychay/studio
REPO = STUDIO_DIR.parent                                    # waqaychay
APP_DIR = STUDIO_DIR / "waqaychay_app"
QML_DIR = APP_DIR / "qml"
RECURSOS_DIR = APP_DIR / "recursos"

PROGRAMA = REPO / "bin" / "respaldar.sh"                    # la única puerta: la ventana no copia ni borra nada
