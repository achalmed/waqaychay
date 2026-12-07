// VistaRepos.qml — ¿qué repos no tienen remoto? Son los que `respaldar.sh git` empaqueta en bundles, y el
// bundle del SSD es su única copia fuera de su propia carpeta. Primero los que no tienen remoto, y entre ellos
// primero los que tampoco tienen bundle: esos no están en ningún otro sitio. `remoto` lo declara la lista del
// autor (WAQAYCHAY_DATOS/repos.txt) y `estado` sale del git.tsv de la última corrida de `git`.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import GuiComun

ColumnLayout {
    id: raiz
    required property var panel
    spacing: Kirigami.Units.smallSpacing

    RowLayout {
        Layout.fillWidth: true
        Kirigami.Heading { level: 3; text: "Repos" }
        Item { Layout.fillWidth: true }
        EtiquetaNivel {
            nivel: raiz.panel.hayReposDesprotegidos ? "neutro" : "positivo"
            icono: raiz.panel.hayReposDesprotegidos ? "dialog-warning" : "dialog-ok"
            text: raiz.panel.resumenRepos
            visible: raiz.panel.hayDatos
        }
    }

    Kirigami.InlineMessage {
        Layout.fillWidth: true
        visible: raiz.panel.hayReposDesprotegidos
        type: Kirigami.MessageType.Warning
        text: "Hay repos sin remoto y sin bundle: de esos no existe ninguna copia fuera de su propia carpeta. "
              + "Corra «git» con el SSD puesto."
    }

    QQC2.ScrollView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        ListView {
            model: raiz.panel.repos
            delegate: QQC2.ItemDelegate {
                required property var model
                width: ListView.view.width
                highlighted: false
                hoverEnabled: false
                Accessible.name: model.id + ": " + (model.remoto ? "con remoto" : "sin remoto")
                contentItem: RowLayout {
                    spacing: Kirigami.Units.largeSpacing
                    QQC2.Label {
                        text: model.id
                        font.family: "monospace"
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 13
                        elide: Text.ElideRight
                    }
                    Item {
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 12
                        implicitHeight: marca.implicitHeight
                        // «bundle» es el estado NORMAL de un repo sin remoto: va en azul informativo, no en
                        // el naranja de aviso. El rojo se reserva para el que no está en ninguna parte.
                        EtiquetaNivel {
                            id: marca
                            anchors.verticalCenter: parent.verticalCenter
                            nivel: model.remoto ? "positivo" : (model.desprotegido ? "negativo" : "activo")
                            text: model.remoto ? "remoto" : (model.desprotegido ? "sin remoto, sin bundle" : "bundle")
                        }
                    }
                    QQC2.Label {
                        text: model.remoto ? "" : (model.bundles > 0 ? "último: " + model.ultimoBundle : "ningún bundle")
                        color: Kirigami.Theme.disabledTextColor
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 11
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        color: Kirigami.Theme.disabledTextColor
                        // la ruta solo cuando dice algo que el id no dice ya (casi todas son «id» a secas)
                        text: (model.ruta === model.id ? "" : model.ruta + (model.estado === "—" ? "" : " · "))
                              + (model.estado === "—" ? "" : "fsck " + model.estado)
                    }
                }
            }
        }
    }
}
