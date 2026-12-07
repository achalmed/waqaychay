// VistaUnidades.qml — ¿qué hizo cada timer y cuándo? Las seis unidades: si están instaladas, si el timer está
// `enabled` y `active`, cuándo disparó y cuándo vuelve. Un .service correcto no basta: lo que dispara es el
// .timer, y un timer deshabilitado no se nota hasta que el sello envejece. Las dos de la nube salen como
// apagadas, que es lo que son por decisión del autor, y no como fallo.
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
        Kirigami.Heading { level: 3; text: "Tareas" }
        Item { Layout.fillWidth: true }
        EtiquetaNivel {
            nivel: raiz.panel.hayUnidadesConProblema ? "negativo" : "positivo"
            icono: raiz.panel.hayUnidadesConProblema ? "dialog-error" : "dialog-ok"
            text: raiz.panel.resumenUnidades
            visible: raiz.panel.hayDatos
        }
    }

    QQC2.ScrollView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        ListView {
            model: raiz.panel.unidades
            delegate: QQC2.ItemDelegate {
                required property var model
                width: ListView.view.width
                highlighted: false
                hoverEnabled: false
                Accessible.name: model.nombre + ": " + model.motivo
                contentItem: ColumnLayout {
                    spacing: 0
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.largeSpacing
                        Kirigami.Icon {
                            source: model.apagada ? "media-playback-pause"
                                                  : (model.corre ? "dialog-ok" : (model.instalada ? "dialog-warning" : "dialog-error"))
                            implicitWidth: Kirigami.Units.iconSizes.small
                            implicitHeight: Kirigami.Units.iconSizes.small
                        }
                        QQC2.Label {
                            text: model.nombre
                            font.family: "monospace"
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 14
                            elide: Text.ElideRight
                        }
                        QQC2.Label {
                            text: model.calendario
                            font.family: "monospace"
                            font.pointSize: Kirigami.Theme.smallFont.pointSize
                            color: Kirigami.Theme.disabledTextColor
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 11
                            elide: Text.ElideRight
                        }
                        Item { Layout.fillWidth: true }
                        QQC2.Label {
                            text: "última: " + model.ultima
                            font: Kirigami.Theme.smallFont
                            color: Kirigami.Theme.disabledTextColor
                        }
                        QQC2.Label {
                            text: "próxima: " + model.proxima
                            font: Kirigami.Theme.smallFont
                            color: model.apagada ? Kirigami.Theme.disabledTextColor : Kirigami.Theme.textColor
                        }
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        visible: model.motivo !== ""
                        wrapMode: Text.WordWrap
                        font: Kirigami.Theme.smallFont
                        // apagada a propósito no es un fallo: se dice en gris, no en rojo
                        color: model.apagada ? Kirigami.Theme.disabledTextColor
                                             : (model.corre ? Kirigami.Theme.disabledTextColor : Kirigami.Theme.negativeTextColor)
                        text: model.motivo + (model.apagada ? "" : " · " + model.habilitada + "/" + model.activa)
                    }
                }
            }
        }
    }
}
