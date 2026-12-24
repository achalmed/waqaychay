// Main.qml — Waqaychay Studio sobre GuiComun.VentanaStudio. Cuatro vistas, que son las cuatro preguntas que el
// autor pidió poder responder de un golpe y que hoy solo se contestan leyendo registros: qué copia está al día,
// qué hizo cada timer y cuándo (y si systemd la SALTÓ sin dar fallo), qué hay en la papelera y cuándo rota, y qué
// repos no tienen remoto. Arriba, lo que manda sobre todo lo demás: que no hay ninguna copia fuera de casa.
// Cero colores propios: los del tema. Ninguna llamada al disco ni a systemd aquí: todo lo hace el controlador de
// Python (studio.panel) leyendo `respaldar.sh datos`. Los avisos sin decisión salen por las notificaciones de KDE.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtCore
import org.kde.kirigami as Kirigami
import GuiComun
import "componentes"

VentanaStudio {
    id: ventana

    readonly property var panel: studio.panel
    readonly property var vistas: [
        { nombre: "copias", texto: "Copias", icono: "drive-harddisk" },
        { nombre: "tareas", texto: "Tareas", icono: "chronometer" },
        { nombre: "papelera", texto: "Papelera", icono: "user-trash" },
        { nombre: "repos", texto: "Repos", icono: "folder-git" }
    ]
    property string vista: "copias"
    readonly property int indiceVista: Math.max(0, vistas.findIndex(v => v.nombre === ventana.vista))

    title: (panel.hayDatos ? panel.resumenCopias + " — " : "") + "Waqaychay"
    width: 1120
    height: 780
    minimumWidth: 720
    acciones: studio.acciones
    tareas: studio.tareas
    consola: studio.consola
    descripcion: descripcionStudio
    autor: "Edison Achalma (@achalmed)"
    claveAjustes: "ventana"
    // Mirar los respaldos (F5, y al abrir) no abre la salida: es una línea y se comía un cuarto de la ventana.
    // El panel inferior se abre cuando lo que se pidió es leerlo: una simulación, una copia o un fallo.
    abrirInferiorAlEmpezarTarea: false
    resumen: panel.cargando ? "mirando los respaldos…"
                            : (panel.hayDatos ? "leído " + panel.generado : "sin datos todavía")
    contexto: panel.hayDatos ? panel.resumenSede : ""

    Settings {
        category: "respaldos"
        property alias vista: ventana.vista
    }

    // ------------------------------------------------------------------ lo que Python pide a la interfaz
    Connections {
        target: studio.interfaz
        function onPedir(nombre, datos) {
            switch (nombre) {
            case "confirmar_copia":
                ventana.confirmar({
                    titulo: "Correr la copia «" + ventana.panel.orden + "»",
                    consecuencias: "Escribe en el SSD. Si es el espejo, aparta en la papelera lo que haya cambiado "
                                 + "y borra las carpetas de más de " + ventana.panel.papeleraDias + " días. "
                                 + "Va con --forzar, así que la guarda de periodo no la salta. "
                                 + "Al terminar sella registro/" + ventana.panel.orden + ".ultimo.",
                    operacionTexto: "escritura", textoAceptar: "Correr la copia", icono: "document-save"
                }, () => ventana.panel.correr(true))
                break
            case "abrir_papelera":
                studio.escritorio.abrirCarpeta(ventana.panel.sede + "/papelera")
                break
            case "ayuda_terminal":
                ventana.mensajes.mostrar("Lo mismo sin la ventana: respaldar.sh verificar · respaldar.sh datos · "
                                       + "respaldar.sh --dry-run espejo · respaldar.sh espejo", "informacion")
                break
            }
        }
    }

    // Lo que salió de `verificar` se dice en la barra de estado, ya con los datos releídos: qué avisa, no «lea la
    // salida». Sale 1 siempre mientras la nube esté apagada, y un aviso que aparece cada vez deja de leerse. El 2 ya
    // lo presentó el controlador como error. La salida entera queda a un clic.
    Connections {
        target: ventana.panel
        function onVerificado(codigo, texto) {
            ventana.mensajes.mostrarPista(texto, codigo === 0 ? null
                : { texto: "Ver la salida", icono: "utilities-terminal", ejecutar: () => ventana.mostrarInferior = true })
        }
        function onSalidaInteresa() { ventana.mostrarInferior = true }
    }

    // ------------------------------------------------------------------ qué mirar
    navegacion: PanelNavegacion {
        secciones: [{
            titulo: "Qué mirar",
            filas: [
                // Sin «nivel»: en PanelNavegacion ese campo es la profundidad en el árbol (un entero que
                // calcula la sangría), no el color de EtiquetaNivel. El aviso va en la vista, no aquí.
                { nombre: "copias", texto: "Copias", icono: "drive-harddisk",
                  contador: ventana.panel.nCopiasConProblema },
                { nombre: "tareas", texto: "Tareas", icono: "chronometer",
                  contador: ventana.panel.nUnidadesConProblema },
                { nombre: "papelera", texto: "Papelera", icono: "user-trash",
                  contador: ventana.panel.nPapelera },
                { nombre: "repos", texto: "Repos", icono: "folder-git",
                  contador: ventana.panel.nReposSinRemoto }
            ]
        }]
        actual: ventana.vista
        onElegida: nombre => ventana.vista = nombre
    }

    // ------------------------------------------------------------------ el centro
    centro: ColumnLayout {
        spacing: Kirigami.Units.largeSpacing

        // Lo primero que se ve, porque manda sobre todo lo demás: las dos copias que existen viven en la misma
        // habitación. Es un riesgo aceptado por el autor (apagó la nube el 2026-12-07), no un error, así que se
        // dice como información y no en rojo de fallo; pero se dice, porque callarlo sería esconderlo.
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            Layout.topMargin: Kirigami.Units.smallSpacing
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            visible: ventana.panel.hayDatos && !ventana.panel.hayCopiaFuera
            type: Kirigami.MessageType.Information
            text: "No hay ninguna copia fuera de casa: " + ventana.panel.resumenFuera
        }

        QQC2.Label {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            visible: ventana.panel.error !== ""
            wrapMode: Text.WordWrap
            color: Kirigami.Theme.negativeTextColor
            text: ventana.panel.error
        }

        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: Kirigami.Units.largeSpacing
            currentIndex: ventana.indiceVista

            VistaCopias { panel: ventana.panel }
            VistaUnidades { panel: ventana.panel }
            VistaPapelera { panel: ventana.panel }
            VistaRepos { panel: ventana.panel }
        }

        // Lo que se puede hacer. La copia elegida se corre de verdad solo tras confirmar; las dos de la nube
        // están apagadas por decisión del autor y la ventana lo dice en vez de dejar un botón que fallaría.
        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            Layout.bottomMargin: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.smallSpacing
            QQC2.Label {
                Layout.fillWidth: true
                elide: Text.ElideRight
                color: Kirigami.Theme.disabledTextColor
                text: ventana.panel.ordenApagada !== "" ? "«" + ventana.panel.orden + "»: " + ventana.panel.ordenApagada
                                                        : (ventana.panel.hayDatos ? "copia elegida: " + ventana.panel.orden : "")
            }
            BotonAccion { accion: studio.acciones.accion("estado.actualizar"); conTexto: true }
            BotonAccion { accion: studio.acciones.accion("estado.verificar"); conTexto: true }
            BotonAccion { accion: studio.acciones.accion("copia.simular"); conTexto: true }
            BotonPrincipal { accion: studio.acciones.accion("copia.correr") }
        }
    }

    inferior: PanelInferior {
        consola: studio.consola
        onCerrar: ventana.mostrarInferior = false
    }
}
