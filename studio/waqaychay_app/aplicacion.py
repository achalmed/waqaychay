"""waqaychay_app/aplicacion.py — arma Waqaychay Studio: la aplicación (gui_comun.nucleo), el controlador,
las acciones (menú, barra, paleta, atajos) y carga `qml/Main.qml`.

Una bitácora de copias: cada copia con su sello, su edad frente al umbral y su próxima corrida, en una sola
lista (una copia y su timer son la misma cosa); al lado, la papelera del espejo y los repos sin remoto. Arriba,
las cifras que contestan de un golpe lo que antes se sabía leyendo registros.

Toda operación existe una sola vez, aquí, en `Acciones`, con su estado. F5 relee (solo lee), Ctrl+Mayús+R
verifica (tampoco escribe), Ctrl+D simula y Ctrl+Intro corre, tras confirmar. «Simular» y «Correr» llevan en su
texto el nombre de la copia sobre la que actúan, para que nunca dependan de una selección que no se ve. Ningún
atajo pisa uno que en cualquier otro programa hace otra cosa (pegar, guardar, imprimir). Python no construye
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
APP_VERSION = "1.2.0"
ORG_NAME = "EdisonAchalma"
APP_NAME = "Waqaychay"
DESCRIPCION = ("Qué copia está al día y si va a volver a correr, qué guarda la papelera del espejo y qué repos "
               "no tienen remoto. Lee «respaldar.sh datos»; no copia nada por su cuenta.")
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


TERMINAL = ("Lo mismo sin la ventana, desde la terminal:",
            "  bin/respaldar.sh verificar          # qué corre y qué no; sale 2 si algo dejó de correr",
            "  bin/respaldar.sh datos              # lo que lee esta ventana, en JSON",
            "  bin/respaldar.sh --dry-run espejo   # qué copiaría y qué rotaría, sin escribir",
            "  bin/respaldar.sh espejo             # la copia de verdad",
            "  bin/respaldar.sh ajustar espejo --hora 05:00 --guardar 30   # simula; con --aplicar lo cambia",
            "  sudo bin/clonar.sh capturar --aplicar   # el sistema operativo entero")


def construir(app: Aplicacion) -> dict:
    """Crea el controlador y las acciones, y los expone al QML. Devuelve lo creado (para las pruebas)."""
    consola = Consola()
    tareas = Tareas(consola, errores=app.errores)
    interfaz = Interfaz()
    panel = Panel(tareas, consola, errores=app.errores)
    # `panel.aviso` lo atiende Main.qml: con la ventana delante lo dice la barra de estado, y con la ventana detrás
    # va a las notificaciones de KDE. Nunca a una franja dentro de la ventana.

    acciones = Acciones()
    acciones.estandar(NOMBRE, atajos={"ventana.pantalla_completa": "Ctrl+Shift+F", "ventana.detalles": "F11"})
    # Esta ventana no tiene panel de navegación ni diálogo de ajustes: una orden que no hace nada no se ofrece.
    for sobra in ("ventana.navegacion", "app.ajustes"):
        acciones.fijar_atajo(sobra, "")
        acciones.accion(sobra).visible = False

    acciones.registrar("estado.actualizar", "&Mirar los respaldos", "view-refresh", "F5", "Respaldos",
                       al_disparar=lambda *_: panel.actualizar(),
                       descripcion="Relee los sellos, el estado de los timers, las copias guardadas y los repos")
    acciones.registrar("estado.verificar", "&Verificar", "dialog-ok-apply", "Ctrl+Shift+R", "Respaldos",
                       al_disparar=lambda *_: panel.verificar(),
                       descripcion="Corre «respaldar.sh verificar»: no escribe, y dice si algún respaldo dejó de correr")
    acciones.registrar("copia.simular", "&Simular", "view-preview", "Ctrl+D", "Respaldos",
                       al_disparar=lambda *_: panel.correr(False),
                       descripcion="Dice qué copiaría y qué rotaría, sin escribir, sin borrar y sin sellar")
    acciones.registrar("copia.correr", "&Correr…", "document-save", "Ctrl+Return", "Respaldos",
                       al_disparar=lambda *_: interfaz.pedir.emit("confirmar_copia", {}),
                       descripcion="Corre la copia de verdad; pregunta antes", operacion="escritura")
    acciones.registrar("copia.comprobar", "C&omprobar", "document-preview", "", "Respaldos",
                       al_disparar=lambda *_: panel.comprobar(),
                       descripcion="Vuelve a leer la última copia de ese programa y coteja sus sumas; no escribe")
    acciones.registrar("copia.ajustar", "&Ajustar…", "configure", "Ctrl+Shift+A", "Respaldos",
                       al_disparar=lambda *_: interfaz.pedir.emit("ajustar", {}),
                       descripcion="La hora, cuánto se guarda y si corre sola; dice qué cambiaría antes de aplicarlo")
    for i, (vista, texto, icono, que) in enumerate((
            ("copias", "&Copias", "drive-harddisk", "Cada copia con su sello, su edad y su próxima corrida"),
            ("programas", "P&rogramas", "view-list-details", "Las copias guardadas de cada programa y cuál se borra"),
            ("papelera", "&Papelera", "user-trash", "Qué apartó el espejo cada día y cuándo se borra"),
            ("repos", "&Repos", "folder-git", "Qué repos no tienen remoto y si su bundle existe"),
            ("sistema", "&Sistema", "computer-laptop", "La copia del sistema operativo entero y cómo llevarla a otra laptop")), start=1):
        acciones.registrar(f"vista.{vista}", texto, icono, f"Ctrl+{i}", "Ver", marcable=True, descripcion=que,
                           al_disparar=lambda *_, v=vista: interfaz.pedir.emit("vista", {"nombre": v}))
    acciones.registrar("sistema.revisar", "Re&visar el sistema", "document-preview", "", "Respaldos",
                       al_disparar=lambda *_: panel.revisarSistema(),
                       descripcion="Dice si este equipo se puede clonar, cuánto ocupa y si cabe; no escribe")
    acciones.registrar("sistema.copiar", "Copiar el sis&tema…", "computer-laptop", "", "Respaldos",
                       al_disparar=lambda *_: interfaz.pedir.emit("confirmar_sistema", {}),
                       descripcion="Copia el sistema entero al disco, en una terminal que pide su contraseña", operacion="escritura")
    acciones.registrar("papelera.abrir", "Abrir la &papelera", "folder-open",
                       "Ctrl+Shift+O", "Archivo",
                       al_disparar=lambda *_: interfaz.pedir.emit("abrir_papelera", {}),
                       descripcion="Abre en el gestor de archivos la papelera del espejo, en el disco")

    def terminal(*_) -> None:
        for linea in TERMINAL:
            consola.escribir(linea, "info")
        panel.salidaInteresa.emit()          # se escribe en la salida, de donde se puede copiar, y se abre
    acciones.registrar("estado.terminal", "Órdenes de &terminal", "utilities-terminal", "Ctrl+T",
                       "Herramientas", al_disparar=terminal,
                       descripcion="Escribe en la salida qué orden hace esto mismo desde la terminal")

    acciones.definir_menus([
        ("&Archivo", ["papelera.abrir", "|", "app.salir"]),
        ("&Respaldos", ["estado.actualizar", "estado.verificar", "|", "copia.simular", "copia.correr", "copia.comprobar",
                         "|", "copia.ajustar", "|", "sistema.revisar", "sistema.copiar"]),
        ("&Ver", ["vista.copias", "vista.programas", "vista.papelera", "vista.repos", "vista.sistema", "|", "ventana.detalles", "ventana.inferior",
                  "|", "ventana.pantalla_completa"]),
        ("&Herramientas", ["ventana.paleta", "estado.terminal"]),
        ("A&yuda", ["app.acerca"]),
    ])
    acciones.definir_barra(["estado.actualizar", "estado.verificar", "|", "copia.simular", "copia.correr", "|", "copia.ajustar"])

    def estado() -> None:
        libre = not tareas.activa
        acciones.habilitar("estado.actualizar", libre)
        acciones.habilitar("estado.verificar", libre)
        # Las dos de la nube están apagadas por decisión del autor: no se corren desde aquí, y la ventana
        # lo dice en vez de dejar un botón que fallaría por falta de la cuenta de restic.
        acciones.habilitar("copia.simular", libre and panel.hayDatos and panel.ordenSePuedeCorrer)
        acciones.habilitar("copia.correr", libre and panel.hayDatos and panel.ordenSePuedeCorrer)
        acciones.habilitar("copia.comprobar", libre and panel.esPrograma and panel.montada)
        acciones.habilitar("copia.ajustar", libre and bool(panel.ajuste))
        acciones.habilitar("sistema.revisar", libre)
        acciones.habilitar("sistema.copiar", libre and panel.hayDatos and panel.montada)
        acciones.habilitar("papelera.abrir", panel.hayDatos and panel.montada)
        # el nombre de la copia va en la orden: en el menú, la barra y la paleta se lee sobre qué actúa
        acciones.accion("copia.simular").texto = f"&Simular «{panel.orden}»"
        acciones.accion("copia.correr").texto = f"&Correr «{panel.orden}»…"
        for vista in ("copias", "programas", "papelera", "repos", "sistema"):
            acciones.marcar(f"vista.{vista}", panel.vista == vista)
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
