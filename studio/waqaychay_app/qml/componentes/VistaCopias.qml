// VistaCopias.qml — ¿qué copia está al día y cuál no? Los seis sellos de `registro/*.ultimo` con su edad y los
// umbrales que vigilan `verificar` y el doctor. La fila elegida es la que corren Ctrl+S (simular) y Ctrl+Intro.
// Ningún cálculo aquí: el nivel de cada copia lo decide `respaldar.sh` y llega en el JSON de `datos`.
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
        Kirigami.Heading { level: 3; text: "Copias" }
        Item { Layout.fillWidth: true }
        EtiquetaNivel {
            nivel: raiz.panel.hayCopiasConProblema ? "negativo" : "positivo"
            icono: raiz.panel.hayCopiasConProblema ? "dialog-warning" : "dialog-ok"
            text: raiz.panel.resumenCopias
            visible: raiz.panel.hayDatos
        }
    }

    // El hallazgo que da sentido a esta ventana: systemd cuenta una tarea saltada como «Result=success», así que
    // una copia perdida y una copia correcta se ven idénticas en el sello y en el estado del servicio.
    Kirigami.InlineMessage {
        Layout.fillWidth: true
        visible: raiz.panel.haySaltadas
        type: Kirigami.MessageType.Warning
        text: "systemd saltó una copia porque el disco no estaba puesto, y lo contó como éxito: " + raiz.panel.resumenSaltadas
    }

    QQC2.ScrollView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        ListView {
            id: lista
            model: raiz.panel.copias
            currentIndex: -1
            delegate: QQC2.ItemDelegate {
                id: fila
                required property var model
                required property int index
                // La elegida lleva el tinte con marca de la familia (FondoSeleccion), no el bloque lleno del acento:
                // el texto y las píldoras conservan su color y se leen igual en claro y en oscuro.
                readonly property bool elegida: model.orden === raiz.panel.orden
                readonly property color colorSecundario: Kirigami.Theme.disabledTextColor
                width: ListView.view.width
                highlighted: false
                background: FondoSeleccion { elegida: fila.elegida; sobre: fila.hovered; pulsada: fila.pressed; foco: fila.visualFocus }
                Accessible.name: model.orden + ": " + model.edad
                onClicked: raiz.panel.elegirOrden(model.orden)
                contentItem: ColumnLayout {
                    spacing: 0
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.largeSpacing
                        QQC2.Label {
                            text: model.orden
                            font.family: "monospace"
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 8
                            elide: Text.ElideRight
                        }
                        Item {
                            Layout.preferredWidth: Kirigami.Units.gridUnit * 9
                            implicitHeight: pildora.implicitHeight
                            EtiquetaNivel {
                                id: pildora
                                anchors.verticalCenter: parent.verticalCenter
                                nivel: model.nivel
                                text: model.apagada ? "apagada" : model.edad
                            }
                        }
                        QQC2.Label {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            color: fila.colorSecundario
                            text: model.apagada ? model.unidad : model.ultimo + " · " + model.unidad
                        }
                        QQC2.Label {
                            visible: model.saltadas > 0
                            text: "saltada " + model.saltadas + "×"
                            color: Kirigami.Theme.neutralTextColor
                        }
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        visible: model.porque !== ""
                        wrapMode: Text.WordWrap
                        font: Kirigami.Theme.smallFont
                        color: model.nivel === "negativo" ? Kirigami.Theme.negativeTextColor
                                                          : Kirigami.Theme.disabledTextColor
                        text: model.porque
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        visible: model.orden === raiz.panel.orden && !model.apagada
                        font: Kirigami.Theme.smallFont
                        color: fila.colorSecundario
                        text: model.umbral
                    }
                }
            }
        }
    }
}
