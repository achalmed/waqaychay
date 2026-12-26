#!/usr/bin/python3
"""studio/capturar.py — una captura de la ventana de Waqaychay, SIEMPRE sobre la muestra (studio/muestra.py).

La ventana de verdad enseña las rutas del autor, sus repos y los nombres de su papelera: nada de eso entra en una
imagen. Aquí el motor es el de pega, las preferencias y la caché van a una carpeta temporal y el aspecto (iconos,
esquema, tipografía) es el del escritorio o el del esquema que se pida (`gui_comun.galeria.captura`).

    /usr/bin/python3 studio/capturar.py salida.png
    /usr/bin/python3 studio/capturar.py salida.png --vista papelera --esquema ~/Documents/lliphi/generado/esquema/LliphiOscuro.colors
    /usr/bin/python3 studio/capturar.py salida.png --caso sin_disco --ancho 1024 --alto 640
    /usr/bin/python3 studio/capturar.py salida.png --elegir manifiesto --simular      # con la salida de una simulación

`abrir()` también lo usan las pruebas de pulsación (tests/test_ventana.py): arma la ventana sobre la muestra y la
devuelve sin capturar nada.
"""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

AQUI = Path(__file__).resolve().parent
sys.path.insert(0, str(AQUI))

MARCA = "WAQAYCHAY_CAPTURA"            # la segunda pasada: el entorno ya está aislado


def carpeta_temporal(prefijo: str) -> Path:
    """Una carpeta temporal bajo la caché del usuario (no en /tmp: la comparten otras sesiones y se limpia sola)."""
    base = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "waqaychay"
    base.mkdir(parents=True, exist_ok=True)
    return Path(tempfile.mkdtemp(prefix=prefijo, dir=base))


def esperar(app, condicion, ms: int = 15000) -> bool:
    """Deja correr la aplicación hasta que `condicion()` sea cierta (o pasen `ms`)."""
    import time
    fin = time.monotonic() + ms / 1000
    while not condicion() and time.monotonic() < fin:
        app.app.processEvents()
        time.sleep(0.01)
    app.app.processEvents()
    return bool(condicion())


def abrir(caso: str = "normal", ancho: int = 1280, alto: int = 800, vista: str = "", carpeta: Path | None = None):
    """La ventana sobre la muestra, ya leída. Devuelve (app, raíz QML, piezas, carpeta del motor de pega).

    Quien llama debe haber aislado antes el entorno (`entorno_de_captura`): aquí ya se importa Qt."""
    import muestra
    from waqaychay_app import aplicacion
    from gui_comun.nucleo import Aplicacion

    carpeta = Path(carpeta) if carpeta else carpeta_temporal("motor-")
    muestra.activar(carpeta, caso)
    app = Aplicacion(aplicacion.APP_ID, aplicacion.NOMBRE, version=aplicacion.APP_VERSION,
                     organizacion=aplicacion.ORG_NAME, nombre_ajustes=aplicacion.APP_NAME)
    piezas = aplicacion.construir(app)
    app.exponer("descripcionStudio", aplicacion.DESCRIPCION)
    if not app.cargar(aplicacion.QML_DIR / "Main.qml"):
        raise RuntimeError("la ventana no cargó: " + app.mensaje_de_fallo())
    raiz = app.motor.rootObjects()[0]
    raiz.setProperty("width", ancho)
    raiz.setProperty("height", alto)
    panel, tareas = piezas["panel"], piezas["tareas"]
    panel.actualizar()
    esperar(app, lambda: not panel.cargando and not tareas.activa)
    if vista:
        raiz.setProperty("vista", vista)
    return app, raiz, piezas, carpeta


def main() -> int:
    parser = argparse.ArgumentParser(description="Captura de la ventana de Waqaychay con datos de muestra")
    parser.add_argument("salida")
    parser.add_argument("--vista", default="", help="copias · programas · papelera · repos (y «tareas» en la ventana anterior)")
    parser.add_argument("--caso", default="normal", help="normal · al_dia · sin_disco · vacia · rota")
    parser.add_argument("--esquema", help="archivo .colors de KDE; sin él, el esquema del escritorio")
    parser.add_argument("--elegir", default="", help="la copia que queda elegida (espejo, manifiesto, git…)")
    parser.add_argument("--simular", action="store_true", help="simula la copia elegida antes de capturar")
    parser.add_argument("--verificar", action="store_true", help="corre «verificar» (el de pega) antes de capturar")
    parser.add_argument("--ajustar", action="store_true", help="abre el diálogo de ajuste de la copia elegida")
    parser.add_argument("--paleta", default=None, help="abre la paleta de órdenes con este texto")
    parser.add_argument("--ancho", type=int, default=1280)
    parser.add_argument("--alto", type=int, default=800)
    args = parser.parse_args()

    if MARCA not in os.environ:           # primera pasada: entorno aislado (y esquema) y relanzarse
        from waqaychay_app import aplicacion  # noqa: F401  (localiza gui_comun)
        from gui_comun.galeria.captura import entorno_de_captura
        carpeta = carpeta_temporal("captura-")
        env = entorno_de_captura(carpeta, esquema=args.esquema)
        env[MARCA] = str(carpeta)
        env["GUI_COMUN_SIN_NOTIFICACIONES"] = "1"
        orden, saltar = [sys.executable, str(AQUI / "capturar.py")], False
        for a in sys.argv[1:]:
            if saltar:
                saltar = False
            elif a == "--esquema":
                saltar = True
            elif not a.startswith("--esquema="):
                orden.append(a)
        try:
            return subprocess.run(orden, env=env, timeout=120).returncode
        finally:
            shutil.rmtree(carpeta, ignore_errors=True)

    app, raiz, piezas, _ = abrir(args.caso, args.ancho, args.alto, args.vista, Path(os.environ[MARCA]) / "motor")
    panel, tareas = piezas["panel"], piezas["tareas"]
    if args.elegir:
        panel.elegirOrden(args.elegir)
    if args.simular:
        panel.correr(False)
        esperar(app, lambda: not panel.cargando and not tareas.activa)
    if args.verificar:
        panel.verificar()
        esperar(app, lambda: not panel.cargando and not tareas.activa)
    if args.ajustar:
        piezas["acciones"].ejecutar("copia.ajustar")
    if args.paleta is not None:
        raiz.property("paleta").abrir(args.paleta)
    Path(args.salida).resolve().parent.mkdir(parents=True, exist_ok=True)
    app.capturar(Path(args.salida).resolve(), espera_ms=900)
    return app.app.exec()


if __name__ == "__main__":
    sys.exit(main())
