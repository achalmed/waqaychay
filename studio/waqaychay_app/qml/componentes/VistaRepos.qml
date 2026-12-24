// VistaRepos.qml — ¿qué repos no tienen remoto? Son los que `respaldar.sh git` empaqueta en bundles, y el bundle
// del disco es su única copia fuera de su propia carpeta. Primero los que no tienen remoto, y entre ellos primero
// los que tampoco tienen bundle: esos no están en ningún otro sitio. `remoto` lo declara la lista del autor
// (WAQAYCHAY_DATOS/repos.txt) y `estado` sale del git.tsv de la última corrida de `git`.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import GuiComun
import GuiComun.Diseno

ColumnLayout {
    id: raiz
    required property var panel
    readonly property real anchoRepo: Kirigami.Units.gridUnit * 12
    readonly property real anchoCopia: Kirigami.Units.gridUnit * 8
    readonly property real anchoFsck: Kirigami.Units.gridUnit * 7
    readonly property bool vacia: raiz.panel.nRepos === 0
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
        Cabecera { text: "Repo"; Layout.preferredWidth: raiz.anchoRepo }
        Cabecera { text: "Su otra copia"; Layout.preferredWidth: raiz.anchoCopia }
        Cabecera { text: "Detalle"; Layout.fillWidth: true }
        Cabecera { text: "Última comprobación"; Layout.preferredWidth: raiz.anchoFsck }
    }
    Kirigami.Separator { Layout.fillWidth: true; visible: !raiz.vacia }

    QQC2.ScrollView {
        visible: !raiz.vacia
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        ListView {
            id: lista
            objectName: "listaRepos"
            model: raiz.panel.repos
            activeFocusOnTab: true
            topMargin: Diseno.ajustado
            bottomMargin: Diseno.ajustado
            Accessible.role: Accessible.List
            Accessible.name: "Repos"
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
                        text: model.id
                        font.weight: model.remoto ? Font.Normal : Font.DemiBold
                        Layout.preferredWidth: raiz.anchoRepo
                        elide: Text.ElideRight
                    }
                    Item {
                        Layout.preferredWidth: raiz.anchoCopia
                        implicitHeight: marca.implicitHeight
                        // «con bundle» es el estado NORMAL de un repo sin remoto: no es un aviso. El rojo se reserva
                        // para el que no está en ninguna otra parte; lo dice además el texto.
                        EtiquetaNivel {
                            id: marca
                            anchors.verticalCenter: parent.verticalCenter
                            nivel: model.nivel
                            text: model.copia
                        }
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        color: model.desprotegido ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.disabledTextColor
                        // la ruta solo cuando dice algo que el id no dice ya (casi todas son «id» a secas)
                        text: model.detalle + (model.ruta === model.id ? "" : " · en " + model.ruta)
                    }
                    QQC2.Label {
                        text: model.estado === "—" ? "sin comprobar" : "fsck " + model.estado
                        color: Kirigami.Theme.disabledTextColor
                        Layout.preferredWidth: raiz.anchoFsck
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }

    Item {
        visible: raiz.vacia
        Layout.fillWidth: true
        Layout.fillHeight: true
        Kirigami.PlaceholderMessage {
            objectName: "reposVacia"
            anchors.centerIn: parent
            width: Math.min(parent.width - Diseno.holgado * 2, Diseno.anchoLectura)
            icon.name: "folder-git"
            text: raiz.panel.hayListaRepos ? "La lista de repos está vacía" : "Falta la lista de repos"
            explanation: "«respaldar.sh git» comprueba y empaqueta los repos que nombra repos.txt, en la carpeta de "
                         + "datos (WAQAYCHAY_DATOS). Sin esa lista no hay nada que comprobar ni que empaquetar."
            helpfulAction: Kirigami.Action {
                icon.name: "view-refresh"
                text: "Mirar otra vez"
                enabled: !raiz.panel.cargando
                onTriggered: raiz.panel.actualizar()
            }
        }
    }
}
