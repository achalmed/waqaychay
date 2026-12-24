// VistaPapelera.qml — ¿qué hay en la papelera del espejo y cuándo rota? Un día por carpeta: lo que `rsync
// --backup` apartó esa corrida, cuánto ocupa y cuánto le queda (la barra se llena al cumplir el plazo). La rotación
// la hace `espejo`, que borra la carpeta cuyo nombre sea anterior al corte de PAPELERA_DIAS, así que «se va en la
// próxima corrida» es una advertencia, no un hecho ya ocurrido. Sin el disco puesto no hay nada que medir, y eso se
// dice en el sitio de la lista, no en una franja.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import GuiComun
import GuiComun.Diseno

ColumnLayout {
    id: raiz
    required property var panel
    readonly property real anchoCarpeta: Kirigami.Units.gridUnit * 8
    readonly property real anchoTamano: Kirigami.Units.gridUnit * 6
    readonly property real anchoEdad: Kirigami.Units.gridUnit * 7
    readonly property real anchoRota: Kirigami.Units.gridUnit * 13
    readonly property bool vacia: raiz.panel.nPapelera === 0
    spacing: 0

    component Cabecera: QQC2.Label {
        font: Kirigami.Theme.smallFont
        color: Kirigami.Theme.disabledTextColor
        elide: Text.ElideRight
    }

    RowLayout {
        visible: !raiz.vacia
        Layout.fillWidth: true
        Layout.leftMargin: Diseno.separacion + Diseno.ajustado
        Layout.rightMargin: Diseno.separacion + Diseno.ajustado
        Layout.topMargin: Diseno.ajustado
        Layout.bottomMargin: Diseno.ajustado
        spacing: Diseno.separacion
        Cabecera { text: "Carpeta del día"; Layout.preferredWidth: raiz.anchoCarpeta }
        Cabecera { text: "Tamaño"; horizontalAlignment: Text.AlignRight; Layout.preferredWidth: raiz.anchoTamano }
        Cabecera { text: "Edad, hasta los " + raiz.panel.papeleraDias + " días del plazo"; Layout.fillWidth: true }
        Cabecera { text: "Rotación"; Layout.preferredWidth: raiz.anchoRota }
    }
    Kirigami.Separator { Layout.fillWidth: true; visible: !raiz.vacia }

    QQC2.ScrollView {
        visible: !raiz.vacia
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        ListView {
            id: lista
            objectName: "listaPapelera"
            model: raiz.panel.papelera
            activeFocusOnTab: true
            topMargin: Diseno.ajustado
            bottomMargin: Diseno.ajustado
            Accessible.role: Accessible.List
            Accessible.name: "Papelera del espejo, por día"
            delegate: QQC2.ItemDelegate {
                id: fila
                required property var model
                required property int index
                width: ListView.view.width - Diseno.ajustado * 2
                x: Diseno.ajustado
                highlighted: false
                leftPadding: Diseno.separacion          // con el margen de la fila, lo mismo que la cabecera
                rightPadding: Diseno.separacion
                Accessible.name: model.accesible
                onClicked: { lista.currentIndex = index; lista.forceActiveFocus() }
                background: FondoSeleccion {
                    sobre: fila.hovered
                    foco: fila.ListView.isCurrentItem && lista.activeFocus
                }
                contentItem: RowLayout {
                    spacing: Diseno.separacion
                    QQC2.Label {
                        text: model.fecha                 // el nombre de la carpeta, tal cual está en el disco
                        font: Kirigami.Theme.fixedWidthFont
                        Layout.preferredWidth: raiz.anchoCarpeta
                    }
                    QQC2.Label {
                        text: model.tamano
                        font.features: { "tnum": 1 }
                        horizontalAlignment: Text.AlignRight
                        Layout.preferredWidth: raiz.anchoTamano
                    }
                    QQC2.Label {
                        text: model.edad
                        font.features: { "tnum": 1 }
                        color: Kirigami.Theme.disabledTextColor
                        Layout.preferredWidth: raiz.anchoEdad
                    }
                    BarraMedida {
                        Layout.fillWidth: true
                        valor: model.fraccion
                        nivel: model.nivel
                        descripcion: "Edad de la carpeta " + model.fecha + " frente al plazo"
                    }
                    Item {
                        Layout.preferredWidth: raiz.anchoRota
                        implicitHeight: marca.implicitHeight
                        EtiquetaNivel {
                            id: marca
                            anchors.verticalCenter: parent.verticalCenter
                            nivel: model.nivel
                            text: model.rota
                        }
                    }
                }
            }
        }
    }

    // Vacía o sin disco: se dice aquí, donde iría la lista, con lo que se puede hacer.
    Item {
        visible: raiz.vacia
        Layout.fillWidth: true
        Layout.fillHeight: true
        Kirigami.PlaceholderMessage {
            objectName: "papeleraVacia"
            anchors.centerIn: parent
            width: Math.min(parent.width - Diseno.holgado * 2, Diseno.anchoLectura)
            icon.name: raiz.panel.montada ? "user-trash" : "drive-removable-media"
            text: raiz.panel.montada ? "La papelera del espejo está vacía" : "El disco de respaldos no está puesto"
            explanation: raiz.panel.montada
                ? "Cuando el espejo sobrescriba o quite un archivo, la versión anterior quedará aquí "
                  + raiz.panel.papeleraDias + " días, en una carpeta por día."
                : "Sin el disco no se pueden mirar la papelera ni los bundles. Los sellos sí: el programa los guarda "
                  + "fuera del disco a propósito, para que «¿está al día?» tenga respuesta aunque no esté puesto."
            helpfulAction: Kirigami.Action {
                icon.name: "view-refresh"
                text: raiz.panel.montada ? "Mirar otra vez" : "Ya lo puse: mirar otra vez"
                enabled: !raiz.panel.cargando
                onTriggered: raiz.panel.actualizar()
            }
        }
    }
}
