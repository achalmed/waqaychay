"""waqaychay_app/aplicacion.py — arma Waqaychay Studio: la aplicación (gui_comun.nucleo), el controlador,
las acciones (menú, paleta, atajos) y carga `qml/Main.qml`.

Cuatro vistas, a propósito, porque son las cuatro preguntas que el autor pidió poder responder de un golpe
y que hoy solo se contestan leyendo registros: qué copia está al día, qué hizo cada timer y cuándo (y si
systemd la **saltó** sin dar fallo), qué hay en la papelera y cuándo rota, y qué repos no tienen remoto.

Toda operación existe una sola vez, aquí, en `Acciones`, con su estado. F5 relee (solo lee), Ctrl+Mayús+R
verifica (tampoco escribe), Ctrl+D simula y Ctrl+Intro corre la copia elegida, tras confirmar. Ningún atajo pisa
uno que en cualquier otro programa hace otra cosa (pegar, guardar, imprimir). Python no construye
interfaz: el QML pinta y pide.
"""

from __future__ import annotations

from pathlib import Path

from gui_comun.acciones import Acciones
from gui_comun.consola import Consola
from gui_comun.nucleo import Aplicacion
from gui_comun.qt import QObject, Signal, Slot
from gui_comun.tareas import Tareas

from waqaychay_app.controladores.panel import Panel
from waqaychay_app.rutas import QML_DIR, RECURSOS_DIR

APP_ID = "waqaychay"
NOMBRE = "Waqaychay"
APP_VERSION = "1.0.0"
ORG_NAME = "EdisonAchalma"
APP_NAME = "Waqaychay"
DESCRIPCION = ("La copia y la integridad del ecosistema, de un golpe: qué copia está al día y cuál no, con "
               "la edad de su sello y el umbral al que vence; qué hizo cada uno de los seis timers y cuándo "
               "vuelve a disparar; qué hay en la papelera del espejo y cuándo rota; y qué repos no tienen "
               "remoto, cuya única copia fuera de su carpeta es el bundle del SSD. Enseña además lo que no "
               "se ve en ningún otro sitio: cuántas veces systemd **saltó** una copia porque el disco no "
               "estaba puesto, que cuenta como «Result=success» y por eso una tarea perdida y una tarea "
               "correcta se ven idénticas. El programa de terminal sigue funcionando por su cuenta.")
ACENTO = "azul"                           # el icono del lanzador: la única marca de la ventana


def datos_lanzador() -> dict:
    marca = RECURSOS_DIR / "marca.svg"
    return dict(app_id=APP_ID, nombre=NOMBRE, comentario="Qué copia está al día y qué timer dejó de correr",
                orden=["/usr/bin/python3", str(Path(__file__).resolve().parents[1] / "main.py")],
                logo_svg=marca.read_text(encoding="utf-8") if marca.is_file() else "",
                acento=ACENTO, categorias="Utility;Archiving;",
                palabras="respaldo;copia;integridad;espejo;bundles;")


class Interfaz(QObject):
    """Lo que Python pide a QML (abrir un diálogo, confirmar). Nada más."""

    pedir = Signal(str, "QVariantMap")

    @Slot(str)
    def abrir(self, nombre: str) -> None:
        self.pedir.emit(nombre, {})


def construir(app: Aplicacion) -> dict:
    """Crea el controlador y las acciones, y los expone al QML. Devuelve lo creado (para las pruebas)."""
    consola = Consola()
    tareas = Tareas(consola, errores=app.errores)
    interfaz = Interfaz()
    panel = Panel(tareas, consola, errores=app.errores)
    # los avisos sin decisión van a las notificaciones de KDE, nunca a una franja dentro de la ventana
    panel.aviso.connect(lambda titulo, cuerpo: app.notificador.notificar(f"{titulo}\n{cuerpo}", "warn"))

    acciones = Acciones()
    acciones.estandar(NOMBRE, paneles=False, atajos={"ventana.pantalla_completa": "F11"})

    acciones.registrar("estado.actualizar", "&Mirar los respaldos", "view-refresh", "F5", "Respaldos",
                       al_disparar=lambda *_: panel.actualizar(),
                       descripcion="Relee los sellos, el estado de los seis timers, la papelera y los repos")
    acciones.registrar("estado.verificar", "&Verificar", "dialog-ok-apply", "Ctrl+Shift+R", "Respaldos",
                       al_disparar=lambda *_: panel.verificar(),
                       descripcion="Corre «respaldar.sh verificar»: no escribe, y dice si algún respaldo dejó de correr")
    acciones.registrar("copia.simular", "&Simular la copia elegida", "view-preview", "Ctrl+D", "Respaldos",
                       al_disparar=lambda *_: panel.correr(False),
                       descripcion="Dice qué copiaría y qué rotaría, sin escribir, sin borrar y sin sellar")
    acciones.registrar("copia.correr", "&Correr la copia elegida…", "document-save", "Ctrl+Return", "Respaldos",
                       al_disparar=lambda *_: interfaz.pedir.emit("confirmar_copia", {}),
                       descripcion="Corre la copia de verdad; pregunta antes", operacion="escritura")
    acciones.registrar("papelera.abrir", "Abrir la &papelera del espejo", "folder-open", "Ctrl+Shift+O", "Ver",
                       al_disparar=lambda *_: interfaz.pedir.emit("abrir_papelera", {}),
                       descripcion="Abre en el gestor de archivos la papelera del espejo, en el SSD")
    acciones.registrar("estado.terminal", "Lo mismo sin la &ventana", "utilities-terminal", "Ctrl+T", "Ver",
                       al_disparar=lambda *_: interfaz.pedir.emit("ayuda_terminal", {}),
                       descripcion="Qué orden escribir para hacer esto mismo desde la terminal")

    def estado() -> None:
        libre = not tareas.activa
        acciones.habilitar("estado.actualizar", libre)
        acciones.habilitar("estado.verificar", libre)
        # Las dos de la nube están apagadas por decisión del autor: no se corren desde aquí, y la ventana
        # lo dice en vez de dejar un botón que fallaría por falta de la cuenta de restic.
        acciones.habilitar("copia.simular", libre and panel.hayDatos and panel.ordenSePuedeCorrer)
        acciones.habilitar("copia.correr", libre and panel.hayDatos and panel.ordenSePuedeCorrer)
        acciones.habilitar("papelera.abrir", panel.hayDatos and panel.montada)
    tareas.cambiada.connect(estado)
    panel.cambiado.connect(estado)
    estado()

    piezas = dict(consola=consola, tareas=tareas, interfaz=interfaz, panel=panel, acciones=acciones)
    for nombre, objeto in piezas.items():
        app.exponer(nombre, objeto)
    app._piezas = piezas                 # que vivan lo que la aplicación
    return piezas


def main(argv: list[str]) -> int:
    from gui_comun import lanzador
    atendido = lanzador.desde_main(argv, **datos_lanzador())         # --instalar-lanzador / --quitar-lanzador
    if atendido is not None:
        return atendido
    humo = "--smoke" in argv
    if "--muestra" in argv:
        # la ventana sobre datos inventados y un motor de pega: para enseñarla o probarla sin que salga una sola
        # ruta, repo o carpeta de la papelera del autor, y sin que «Correr» copie nada (studio/muestra.py)
        import tempfile
        import muestra
        muestra.activar(Path(tempfile.mkdtemp(prefix="waqaychay-muestra-")))
    app = Aplicacion(APP_ID, NOMBRE, version=APP_VERSION, organizacion=ORG_NAME, nombre_ajustes=APP_NAME)
    piezas = construir(app)
    app.exponer("descripcionStudio", DESCRIPCION)
    if not humo:
        # la ventana abre ya mirando los respaldos; en la prueba de humo no, porque sale enseguida y
        # dejaría el hilo de la lectura vivo detrás (QThread: Destroyed while thread is still running)
        piezas["panel"].actualizar()
    return app.ejecutar(QML_DIR / "Main.qml", humo=humo)
