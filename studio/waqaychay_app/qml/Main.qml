// Main.qml — Waqaychay Studio sobre GuiComun.VentanaStudio: una bitácora de copias. Arriba, las cinco cifras que
// contestan de un golpe (copias al día, próxima corrida, papelera, repos sin remoto, copia fuera de casa); debajo,
// tres vistas: las copias —cada una con su sello, su edad frente al umbral y su próxima corrida, porque una copia y
// su timer son la misma cosa—, la papelera del espejo y los repos. A la derecha, el detalle de la copia sobre la que
// actúan «Simular» y «Correr», que por eso nunca dependen de una selección que no se ve.
// Ningún aviso en franja: lo que pide atención va en su fila, en su cifra y, si cambia, a la barra de estado (con la
// ventana delante) o a las notificaciones de KDE (con la ventana detrás). Cero colores propios: los del tema. Ninguna
// llamada al disco ni a systemd aquí: todo lo hace el controlador de Python (studio.panel) leyendo `respaldar.sh datos`.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import QtCore
import org.kde.kirigami as Kirigami
import GuiComun
import GuiComun.Diseno
import "componentes"

VentanaStudio {
    id: ventana

    readonly property var panel: studio.panel
    readonly property var vistas: ["copias", "papelera", "repos"]
    property string vista: "copias"
    readonly property int indiceVista: Math.max(0, vistas.indexOf(ventana.vista))

    // Una cifra de la tira lleva a donde se explica: a su vista y, si nombra una copia, a esa copia.
    function irA(clave) {
        const cifra = ventana.panel.indicadores.find(i => i.clave === clave)
        ventana.vista = ventana.vistas.indexOf(clave) >= 0 ? clave : "copias"
        if (cifra && cifra.ir) ventana.panel.elegirOrden(cifra.ir)
    }

    title: (panel.hayDatos ? panel.resumenCopias + " — " : "") + "Waqaychay"
    width: 1280
    height: 800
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
    resumen: panel.cargando ? "Mirando los respaldos…"
                            : (panel.hayDatos ? "Leído " + panel.generado : "Sin datos todavía")
    contexto: panel.hayDatos ? panel.resumenSede : ""

    onVistaChanged: {
        // una vista guardada por una versión anterior («tareas») ya no existe: se abre en las copias
        if (vistas.indexOf(vista) < 0) vista = "copias"
        else panel.fijarVista(vista)
    }

    Settings {
        category: "respaldos"
        property alias vista: ventana.vista
    }

    // ------------------------------------------------------------------ lo que Python pide a la interfaz
    Connections {
        target: studio.interfaz
        function onPedir(nombre, datos) {
            switch (nombre) {
            case "vista":
                ventana.vista = datos.nombre
                break
            case "confirmar_copia":
                ventana.confirmar({
                    titulo: "Correr la copia «" + ventana.panel.orden + "»",
                    consecuencias: "Escribe en el disco de respaldos. Si es el espejo, aparta en la papelera lo que "
                                 + "haya cambiado y borra las carpetas de más de " + ventana.panel.papeleraDias
                                 + " días. Va con --forzar, así que la guarda de periodo no la salta. "
                                 + "Al terminar sella registro/" + ventana.panel.orden + ".ultimo.",
                    operacionTexto: "escritura", textoAceptar: "Correr la copia", icono: "document-save"
                }, () => ventana.panel.correr(true))
                break
            case "abrir_papelera":
                studio.escritorio.abrirCarpeta(ventana.panel.sede + "/papelera")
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
        // Lo que pide atención sin pedir una decisión, cuando cambia. Con la ventana delante no se molesta al
        // escritorio: lo dice la barra de estado y lleva a la copia. Con la ventana detrás, la notificación de KDE.
        function onAviso(titulo, cuerpo, orden) {
            if (ventana.active)
                ventana.mensajes.mostrarPista(titulo + ": " + cuerpo,
                    { texto: "Ver la copia", icono: "go-jump", ejecutar: () => { ventana.vista = "copias"; ventana.panel.elegirOrden(orden) } })
            else
                ventana.mensajes.mostrar(titulo + "\n" + cuerpo, "warn")
        }
    }

    // ------------------------------------------------------------------ el centro
    centro: ColumnLayout {
        spacing: 0

        // Las cifras de la página, en una tira de texto alineado (no tarjetas). «Copia fuera de casa» está siempre:
        // es un riesgo que el autor aceptó, no un error, así que se dice en su sitio y sin rojo; pero se dice.
        TiraIndicadores {
            objectName: "tira"
            Layout.fillWidth: true
            Layout.fillHeight: false
            Layout.margins: Diseno.separacion
            visible: ventana.panel.hayDatos
            anchoMinimo: Kirigami.Units.gridUnit * 9
            indicadores: ventana.panel.indicadores
            onPulsado: clave => ventana.irA(clave)
        }
        Kirigami.Separator { Layout.fillWidth: true; visible: ventana.panel.hayDatos }

        RowLayout {
            Layout.fillWidth: true
            Layout.margins: Diseno.separacion
            spacing: Diseno.separacion
            visible: ventana.panel.hayDatos
            // Los tres contadores cuentan lo mismo: lo que pide mirada en esa vista (nada, si no hay nada).
            SelectorSegmentado {
                objectName: "selectorVistas"
                Accessible.name: "Vistas"
                opciones: [
                    { clave: "copias", texto: "Copias", icono: "drive-harddisk", atajo: "Ctrl+1",
                      contador: ventana.panel.nCopiasConProblema > 0 ? ventana.panel.nCopiasConProblema : "",
                      descripcion: "Cada copia con su sello, su edad y su próxima corrida"
                                   + (ventana.panel.nCopiasConProblema > 0 ? " (" + ventana.panel.nCopiasConProblema + " con aviso)" : "") },
                    { clave: "papelera", texto: "Papelera", icono: "user-trash", atajo: "Ctrl+2",
                      contador: ventana.panel.nPapeleraRotaYa > 0 ? ventana.panel.nPapeleraRotaYa : "",
                      descripcion: "Qué apartó el espejo cada día y cuándo se borra"
                                   + (ventana.panel.nPapeleraRotaYa > 0 ? " (" + ventana.panel.nPapeleraRotaYa + " se van en la próxima corrida)" : "") },
                    { clave: "repos", texto: "Repos", icono: "folder-git", atajo: "Ctrl+3",
                      contador: ventana.panel.nReposDesprotegidos > 0 ? ventana.panel.nReposDesprotegidos : "",
                      descripcion: "Qué repos no tienen remoto y si su bundle existe"
                                   + (ventana.panel.nReposDesprotegidos > 0 ? " (" + ventana.panel.nReposDesprotegidos + " sin copia)" : "") }
                ]
                actual: ventana.vista
                onElegida: clave => ventana.vista = clave
            }
            Item { Layout.fillWidth: true }
            QQC2.Label {
                objectName: "conteo"
                text: ventana.panel.conteo
                color: Kirigami.Theme.disabledTextColor
                elide: Text.ElideRight
                Layout.maximumWidth: Kirigami.Units.gridUnit * 24
                Accessible.name: "En esta vista: " + text
            }
        }
        Kirigami.Separator { Layout.fillWidth: true; visible: ventana.panel.hayDatos }

        // Las listas, sobre el fondo de lectura; el marco (cifras, selector, detalle) queda en el de la ventana.
        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Kirigami.Theme.colorSet: Kirigami.Theme.View
            Kirigami.Theme.inherit: false
            color: Kirigami.Theme.backgroundColor

            StackLayout {
                anchors.fill: parent
                visible: ventana.panel.hayDatos
                currentIndex: ventana.indiceVista
                VistaCopias { panel: ventana.panel; activa: ventana.vista === "copias" }
                VistaPapelera { panel: ventana.panel }
                VistaRepos { panel: ventana.panel }
            }

            // Sin datos: se está leyendo, o el guion no pudo darlos. El error dice qué pasó y ofrece volver a mirar.
            Kirigami.PlaceholderMessage {
                objectName: "sinDatos"
                anchors.centerIn: parent
                width: Math.min(parent.width - Diseno.holgado * 2, Diseno.anchoLectura)
                visible: !ventana.panel.hayDatos
                icon.name: ventana.panel.error !== "" ? "dialog-error" : "view-refresh"
                text: ventana.panel.error !== "" ? "No se pudo leer el estado de los respaldos"
                                                 : (ventana.panel.cargando ? "Mirando los respaldos…" : "Sin datos todavía")
                explanation: ventana.panel.error !== ""
                             ? ventana.panel.error + "\nLa ventana solo lee lo que dice «respaldar.sh datos»: pruébelo en una terminal."
                             : (ventana.panel.cargando ? "Leyendo los sellos, los timers, la papelera y los repos."
                                                       : "Pulse F5 para mirar los respaldos.")
                helpfulAction: Kirigami.Action {
                    enabled: !ventana.panel.cargando
                    icon.name: "view-refresh"
                    text: "Mirar otra vez"
                    onTriggered: ventana.panel.actualizar()
                }
            }
        }
    }

    detalles: DetalleCopia {
        panel: ventana.panel
        enPapelera: ventana.vista === "papelera"
    }

    inferior: PanelInferior {
        consola: studio.consola
        onCerrar: ventana.mostrarInferior = false
    }
}
