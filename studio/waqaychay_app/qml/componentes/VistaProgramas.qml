// VistaProgramas.qml — las copias que cada programa externo dejó en el disco (una base de datos, un servicio): una fila
// por copia, agrupadas por programa y con la más reciente arriba. Cuál se borra lo decide el guion (`rotar`) y llega en
// el JSON. Elegir una fila elige su programa: sobre él actúan «Simular», «Correr», «Comprobar» y «Ajustar».
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import GuiComun
import GuiComun.Diseno

ColumnLayout {
    id: raiz
    required property var panel
    signal elegida()
    readonly property real anchoFecha: Kirigami.Units.gridUnit * 10
    readonly property real anchoTamano: Kirigami.Units.gridUnit * 6
    readonly property real anchoEdad: Kirigami.Units.gridUnit * 7
    readonly property bool vacia: raiz.panel.nGuardadas === 0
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
        Cabecera { text: "Copia"; Layout.preferredWidth: raiz.anchoFecha; Layout.minimumWidth: raiz.anchoFecha }
        Cabecera { text: "Tamaño"; horizontalAlignment: Text.AlignRight; Layout.preferredWidth: raiz.anchoTamano; Layout.minimumWidth: raiz.anchoTamano }
        Cabecera { text: "Edad"; Layout.preferredWidth: raiz.anchoEdad; Layout.minimumWidth: raiz.anchoEdad }
        Cabecera { text: "Rotación"; Layout.fillWidth: true }
    }
    Kirigami.Separator { Layout.fillWidth: true; visible: !raiz.vacia }

    QQC2.ScrollView {
        visible: !raiz.vacia
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        ListView {
            id: lista
            objectName: "listaProgramas"
            model: raiz.panel.guardadas
            activeFocusOnTab: true
            topMargin: Diseno.ajustado
            bottomMargin: Diseno.ajustado
            Accessible.role: Accessible.List
            Accessible.name: "Copias guardadas de cada programa"
            section.property: "grupo"
            section.delegate: QQC2.Label {
                required property string section
                width: ListView.view.width
                leftPadding: Diseno.separacion + Diseno.ajustado
                topPadding: Diseno.separacion
                bottomPadding: Diseno.ajustado
                text: section
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            delegate: QQC2.ItemDelegate {
                id: fila
                required property var model
                required property int index
                width: ListView.view.width - Diseno.ajustado * 2
                x: Diseno.ajustado
                highlighted: false
                leftPadding: Diseno.separacion
                rightPadding: Diseno.separacion
                Accessible.name: model.accesible
                onClicked: { lista.currentIndex = index; lista.forceActiveFocus(); raiz.panel.elegirOrden(model.programa); raiz.elegida() }
                QQC2.ToolTip.text: model.nombre
                QQC2.ToolTip.visible: hovered
                QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay
                background: FondoSeleccion {
                    sobre: fila.hovered
                    foco: fila.ListView.isCurrentItem && lista.activeFocus
                }
                contentItem: RowLayout {
                    spacing: Diseno.separacion
                    QQC2.Label {
                        Layout.leftMargin: Diseno.ajustado
                        text: model.fecha
                        font.features: { "tnum": 1 }
                        Layout.preferredWidth: raiz.anchoFecha; Layout.minimumWidth: raiz.anchoFecha
                        elide: Text.ElideRight
                    }
                    QQC2.Label {
                        text: model.tamano
                        font.features: { "tnum": 1 }
                        horizontalAlignment: Text.AlignRight
                        Layout.preferredWidth: raiz.anchoTamano; Layout.minimumWidth: raiz.anchoTamano
                    }
                    QQC2.Label {
                        text: model.edad
                        color: Kirigami.Theme.disabledTextColor
                        Layout.preferredWidth: raiz.anchoEdad; Layout.minimumWidth: raiz.anchoEdad
                        elide: Text.ElideRight
                    }
                    QQC2.Label { text: model.salida; Layout.fillWidth: true; elide: Text.ElideRight }
                }
            }
        }
    }

    Item {
        visible: raiz.vacia
        Layout.fillWidth: true
        Layout.fillHeight: true
        Kirigami.PlaceholderMessage {
            objectName: "programasVacia"
            anchors.centerIn: parent
            width: Math.min(parent.width - Diseno.holgado * 2, Diseno.anchoLectura)
            icon.name: raiz.panel.montada ? "view-list-details" : "drive-removable-media"
            text: raiz.panel.montada ? "Ningún programa tiene copias todavía" : "El disco de respaldos no está puesto"
            helpfulAction: Kirigami.Action {
                icon.name: "view-refresh"
                text: "Mirar otra vez"
                enabled: !raiz.panel.cargando
                onTriggered: raiz.panel.actualizar()
            }
        }
    }
}
