// VistaPapelera.qml — ¿qué hay en la papelera del espejo y cuándo rota? Un día por carpeta: lo que `rsync
// --backup` apartó esa corrida. La rotación la hace `espejo`, que borra la carpeta cuyo nombre sea anterior al
// corte de PAPELERA_DIAS, así que «se va en la próxima corrida» es una advertencia, no un hecho ya ocurrido.
// Sin el SSD puesto no hay nada que medir, y eso también se dice.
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
        Kirigami.Heading { level: 3; text: "Papelera del espejo" }
        Item { Layout.fillWidth: true }
        QQC2.Label {
            text: raiz.panel.resumenPapelera
            color: Kirigami.Theme.disabledTextColor
            elide: Text.ElideRight
        }
        Kirigami.Heading { level: 3; text: raiz.panel.papeleraTotal; visible: raiz.panel.montada }
    }

    Kirigami.InlineMessage {
        Layout.fillWidth: true
        visible: raiz.panel.hayDatos && !raiz.panel.montada
        type: Kirigami.MessageType.Information
        text: "El SSD no está puesto, así que la papelera y los bundles no se pueden mirar. Los sellos sí: el "
              + "programa los guarda fuera del disco externo a propósito, para que esta pregunta tenga respuesta "
              + "aunque el disco no esté."
    }

    QQC2.ScrollView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        ListView {
            model: raiz.panel.papelera
            delegate: QQC2.ItemDelegate {
                required property var model
                width: ListView.view.width
                highlighted: false
                hoverEnabled: false
                Accessible.name: model.fecha + ": " + model.tamano
                contentItem: RowLayout {
                    spacing: Kirigami.Units.largeSpacing
                    QQC2.Label {
                        text: model.fecha
                        font.family: "monospace"
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 8
                    }
                    QQC2.Label {
                        text: model.tamano
                        horizontalAlignment: Text.AlignRight
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 6
                    }
                    QQC2.Label {
                        text: model.edadDias === 0 ? "de hoy"
                                                   : (model.edadDias === 1 ? "de ayer" : "hace " + model.edadDias + " días")
                        color: Kirigami.Theme.disabledTextColor
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 10
                    }
                    EtiquetaNivel {
                        nivel: model.rotaYa ? "neutro" : (model.rotaEnDias <= 3 ? "activo" : "inactivo")
                        text: model.rotaYa ? "se va en la próxima corrida"
                                           : (model.rotaEnDias === 1 ? "rota mañana" : "rota en " + model.rotaEnDias + " días")
                    }
                    Item { Layout.fillWidth: true }
                }
            }
        }
    }
}
