// DialogoAjustar.qml — la hora, cuánto se guarda y si corre sola, de la copia elegida. No decide qué vale ni qué se
// borraría: «Ver qué cambia» y «Aplicar» llaman a `respaldar.sh ajustar`, y su respuesta sale en el panel inferior.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

Kirigami.Dialog {
    id: dialogo
    objectName: "dialogoAjustar"
    required property var panel
    property var a: ({})
    readonly property bool ajeno: (a.ajeno ?? "") !== ""
    readonly property string hora: String(horas.value).padStart(2, "0") + ":" + String(minutos.value).padStart(2, "0")
    readonly property bool cambia: hora !== a.hora || (a.rota === true && guarda.value !== a.guarda)
                                   || (a.programa === true && encendida.checked !== a.encendida)
    title: "Ajustar «" + (a.orden ?? "") + "»"
    showCloseButton: false
    dim: false                          // «Ver qué cambia» contesta en el panel de abajo: tiene que leerse
    standardButtons: Kirigami.Dialog.Cancel
    padding: Kirigami.Units.largeSpacing
    preferredWidth: Kirigami.Units.gridUnit * 26
    customFooterActions: [
        Kirigami.Action {
            text: "Ver qué cambia"
            icon.name: "view-preview"
            enabled: dialogo.cambia
            onTriggered: dialogo.pedir(false)
        },
        Kirigami.Action {
            text: "Aplicar"
            icon.name: "dialog-ok-apply"
            enabled: dialogo.cambia
            onTriggered: { dialogo.pedir(true); dialogo.close() }
        }
    ]

    function abrir() {
        a = panel.ajuste
        if (a.orden === undefined) return
        horas.value = parseInt(a.hora.slice(0, 2), 10)
        minutos.value = parseInt(a.hora.slice(3), 10)
        guarda.value = a.guarda
        encendida.checked = a.encendida
        open()
    }
    function pedir(aplicar) { panel.ajustar(hora, guarda.value, encendida.checked, aplicar) }

    component DosCifras: QQC2.SpinBox {
        editable: true
        wrap: true
        textFromValue: v => String(v).padStart(2, "0")
        valueFromText: t => parseInt(t, 10) || 0
    }

    Kirigami.FormLayout {
        QQC2.Switch {
            id: encendida
            objectName: "ajusteEncendida"
            visible: dialogo.a.programa === true
            Kirigami.FormData.label: "Corre sola:"
            text: checked ? "Cada día" : "Apagada"
        }
        RowLayout {
            Kirigami.FormData.label: "Hora:"
            enabled: !dialogo.ajeno
            DosCifras { id: horas; objectName: "ajusteHoras"; from: 0; to: 23; Accessible.name: "Hora" }
            QQC2.Label { text: ":" }
            DosCifras { id: minutos; objectName: "ajusteMinutos"; from: 0; to: 59; stepSize: 5; Accessible.name: "Minutos" }
        }
        QQC2.Label {
            visible: dialogo.a.compartida === true
            text: "La comparten manifiesto, git y sqlite"
            color: Kirigami.Theme.disabledTextColor
        }
        RowLayout {
            Kirigami.FormData.label: "Guardar:"
            visible: dialogo.a.rota === true
            enabled: !dialogo.ajeno
            QQC2.SpinBox { id: guarda; objectName: "ajusteGuarda"; from: dialogo.a.rota === true ? 1 : 0; to: 999; editable: true; Accessible.name: "Cuánto guardar" }
            QQC2.Label { text: dialogo.a.que ?? "" }
        }
        QQC2.Label {
            visible: dialogo.a.rota === false
            Kirigami.FormData.label: "Guardar:"
            text: "Lo decide su propio guion"
            color: Kirigami.Theme.disabledTextColor
        }
        QQC2.Label {
            visible: dialogo.ajeno
            Layout.fillWidth: true
            wrapMode: Text.WrapAnywhere
            text: "La hora y la rotación las fija otro archivo: " + dialogo.a.ajeno
        }
    }
}
