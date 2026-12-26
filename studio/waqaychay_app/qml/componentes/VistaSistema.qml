// VistaSistema.qml — el sistema operativo entero: de cuándo es su copia y los pasos para llevarlo a otra laptop. Copiar y
// trasladar piden la contraseña de administrador, así que ocurren en una terminal; aquí se ve el estado y se abre esa puerta.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import GuiComun
import GuiComun.Diseno

QQC2.ScrollView {
    id: raiz
    required property var panel
    required property var acciones
    readonly property var s: raiz.panel.sistema
    contentWidth: availableWidth

    component Paso: RowLayout {
        property string numero
        property string texto
        property string orden: ""
        Layout.fillWidth: true
        spacing: Diseno.separacion
        QQC2.Label {
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: Kirigami.Units.gridUnit
            text: parent.numero
            color: Kirigami.Theme.disabledTextColor
            horizontalAlignment: Text.AlignRight
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Diseno.ajustado
            QQC2.Label { Layout.fillWidth: true; text: parent.parent.texto; wrapMode: Text.WordWrap }
            Kirigami.SelectableLabel {
                Layout.fillWidth: true
                visible: parent.parent.orden !== ""
                text: parent.parent.orden
                font: Kirigami.Theme.fixedWidthFont
                wrapMode: Text.WrapAnywhere
            }
        }
    }

    ColumnLayout {
        width: Math.min(raiz.availableWidth, Diseno.anchoLectura + Diseno.holgado * 2)
        spacing: Diseno.separacion

        ColumnLayout {
            Layout.fillWidth: true
            Layout.margins: Diseno.holgado
            spacing: Diseno.separacion

            Kirigami.Heading {
                objectName: "tituloSistema"
                Layout.fillWidth: true
                level: 2
                text: raiz.s.titulo ?? ""
                wrapMode: Text.WordWrap
            }
            QQC2.Label {
                Layout.fillWidth: true
                text: raiz.s.detalle ? raiz.s.detalle
                    : "Programas, ajustes, cuentas, llaves, bases y archivos."
                color: Kirigami.Theme.disabledTextColor
                wrapMode: Text.WordWrap
            }
            RowLayout {
                spacing: Diseno.separacion
                QQC2.Button {
                    objectName: "copiarSistema"
                    text: raiz.s.hay ? "Actualizar la copia…" : "Copiar el sistema…"
                    icon.name: "computer-laptop"
                    highlighted: true
                    enabled: raiz.panel.montada
                    onClicked: raiz.acciones.ejecutar("sistema.copiar")
                }
                QQC2.Button {
                    text: "Revisar antes"
                    icon.name: "document-preview"
                    onClicked: raiz.acciones.ejecutar("sistema.revisar")
                }
            }

            Kirigami.Heading { Layout.topMargin: Diseno.holgado; level: 3; text: "Llevarlo a la laptop nueva" }
            Paso { numero: "1"; texto: "Instale Kubuntu en la nueva: una partición ext4, sin cifrar." }
            Paso { numero: "2"; texto: "Aquí, duerma las tareas, reinicie y actualice la copia:"
                   orden: "sudo bin/clonar.sh dormir --aplicar" }
            Paso { numero: "3"; texto: "En la nueva, arranque del USB sin instalar y ubique Linux:"
                   orden: "lsblk -o NAME,SIZE,FSTYPE,MODEL" }
            Paso { numero: "4"; texto: "En la carpeta «sistema» del disco; repita con --aplicar:"
                   orden: "sudo bash clonar.sh trasplantar /dev/PARTICIÓN" }
            Paso { numero: "5"; texto: "Con la vieja ya apagada, despierte las tareas en la nueva:"
                   orden: "sudo bash clonar.sh despertar --aplicar" }

            Kirigami.Heading { Layout.topMargin: Diseno.holgado; level: 3; text: "En pausa hasta el paso 5" }
            QQC2.Label {
                objectName: "pausaSistema"
                Layout.fillWidth: true
                text: raiz.s.pausa ? raiz.s.pausa : "Nada: ninguna unidad coincide con la lista."
                wrapMode: Text.WordWrap
            }
        }
    }
}
