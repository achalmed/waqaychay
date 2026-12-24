#!/usr/bin/python3
"""
main.py — Punto de entrada de Waqaychay Studio. Sin lógica: la ventana se arma en waqaychay_app/aplicacion.py.

Corre con el Python del sistema (/usr/bin/python3), cuyo Qt es el que trae Kirigami; el PySide6 de un
entorno de pip o de conda no puede cargar los módulos QML de KDE.

Uso:
    /usr/bin/python3 studio/main.py                      # ejecución normal
    /usr/bin/python3 studio/main.py --smoke              # construye la interfaz y sale (prueba de humo)
    /usr/bin/python3 studio/main.py --muestra            # sobre datos inventados y un motor de pega: no toca nada real
    /usr/bin/python3 studio/main.py --instalar-lanzador  # el acceso directo del menú de aplicaciones
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))      # el paquete de la ventana

from waqaychay_app.aplicacion import main                      # noqa: E402  (localiza gui_comun al importarse)

if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
