// VistaCopias.qml — la bitácora: una fila por copia con su estado, la edad de su sello frente al plazo al que vence,
// cuándo se selló y cuándo vuelve a correr. Una copia y su timer son la misma cosa, así que van en la misma fila
// (antes eran dos listas y había que saltar de una a otra para saber por qué un sello estaba viejo).
// La fila elegida es la que enseña el panel de detalle y sobre la que actúan «Simular» y «Correr». Con el teclado:
// ↑ ↓ eligen, Inicio y Fin van a los extremos, Intro simula.
// Ningún cálculo aquí: el nivel de cada copia lo decide `respaldar.sh` y llega en el JSON de `datos`; el color de la
// barra es ese nivel, no uno que se deduzca aquí de la edad.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import GuiComun
import GuiComun.Diseno

ColumnLayout {
    id: raiz
    required property var panel
    property bool activa: true
    signal elegida()                      // con el ratón: en una ventana estrecha abre el detalle
    readonly property bool estrecha: width < Kirigami.Units.gridUnit * 47
    // los anchos de las columnas, compartidos por la cabecera y las filas
    readonly property real anchoCopia: Kirigami.Units.gridUnit * 8
    readonly property real anchoEstado: Kirigami.Units.gridUnit * 9
    readonly property real anchoEdad: Kirigami.Units.gridUnit * 6
    readonly property real anchoFecha: Kirigami.Units.gridUnit * 9
    spacing: 0

    component Cabecera: QQC2.Label {
        font: Kirigami.Theme.smallFont
        color: Kirigami.Theme.disabledTextColor
        elide: Text.ElideRight
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.leftMargin: Diseno.separacion + Diseno.ajustado
        Layout.rightMargin: Diseno.separacion + Diseno.ajustado
        Layout.topMargin: Diseno.ajustado
        Layout.bottomMargin: Diseno.ajustado
        spacing: Diseno.separacion
        Cabecera { text: "Copia"; Layout.preferredWidth: raiz.anchoCopia; Layout.minimumWidth: raiz.anchoCopia }
        Cabecera { text: "Estado"; Layout.preferredWidth: raiz.anchoEstado; Layout.minimumWidth: raiz.anchoEstado }
        Cabecera { text: "Edad del sello"; Layout.fillWidth: true }
        Cabecera { text: "Sellada"; Layout.preferredWidth: raiz.anchoFecha; Layout.minimumWidth: raiz.anchoFecha; visible: !raiz.estrecha }
        Cabecera { text: "Próxima corrida"; Layout.preferredWidth: raiz.anchoFecha; Layout.minimumWidth: raiz.anchoFecha }
    }
    Kirigami.Separator { Layout.fillWidth: true }

    QQC2.ScrollView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        ListView {
            id: lista
            objectName: "listaCopias"
            model: raiz.panel.copias
            currentIndex: raiz.panel.indiceElegida
            keyNavigationEnabled: false          // las flechas eligen la copia en el controlador (una sola verdad)
            activeFocusOnTab: true
            focus: raiz.activa
            topMargin: Diseno.ajustado
            bottomMargin: Diseno.ajustado
            Accessible.role: Accessible.List
            Accessible.name: "Copias"
            Keys.onUpPressed: raiz.panel.elegirFila(raiz.panel.indiceElegida - 1)
            Keys.onDownPressed: raiz.panel.elegirFila(raiz.panel.indiceElegida + 1)
            Keys.onPressed: event => {
                if (event.key === Qt.Key_Home) { raiz.panel.elegirFila(0); event.accepted = true }
                else if (event.key === Qt.Key_End) { raiz.panel.elegirFila(lista.count - 1); event.accepted = true }
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                    const simular = studio.acciones.accion("copia.simular")
                    if (simular.habilitada) simular.disparar()
                    event.accepted = true
                }
            }

            delegate: QQC2.ItemDelegate {
                id: fila
                required property var model
                required property int index
                readonly property bool elegida: model.orden === raiz.panel.ordenElegida
                width: ListView.view.width - Diseno.ajustado * 2
                x: Diseno.ajustado
                highlighted: false
                leftPadding: Diseno.separacion          // con el margen de la fila, lo mismo que la cabecera
                rightPadding: Diseno.separacion
                Accessible.name: model.accesible
                Accessible.description: model.porque
                onClicked: { raiz.panel.elegirOrden(model.orden); lista.forceActiveFocus(); raiz.elegida() }
                // La elegida lleva el tinte con marca de la familia, no el bloque lleno del acento: el texto y las
                // píldoras conservan su color y se leen igual en claro y en oscuro.
                background: FondoSeleccion {
                    elegida: fila.elegida; sobre: fila.hovered; pulsada: fila.pressed
                    foco: fila.elegida && lista.activeFocus
                }
                QQC2.ToolTip.text: model.porque
                QQC2.ToolTip.visible: hovered && model.porque !== ""
                QQC2.ToolTip.delay: Kirigami.Units.toolTipDelay

                contentItem: ColumnLayout {
                    spacing: Diseno.fino
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.leftMargin: Diseno.ajustado
                        spacing: Diseno.separacion
                        QQC2.Label {
                            text: model.orden
                            font.weight: Font.DemiBold
                            opacity: model.apagada ? 0.7 : 1
                            Layout.preferredWidth: raiz.anchoCopia; Layout.minimumWidth: raiz.anchoCopia
                            elide: Text.ElideRight
                        }
                        Item {
                            Layout.preferredWidth: raiz.anchoEstado; Layout.minimumWidth: raiz.anchoEstado
                            implicitHeight: pildora.implicitHeight
                            EtiquetaNivel {
                                id: pildora
                                anchors.verticalCenter: parent.verticalCenter
                                nivel: model.nivel
                                text: model.estado
                            }
                        }
                        // La edad frente al plazo: la barra se llena al vencer. Su color es el nivel del contrato.
                        QQC2.Label {
                            text: model.edad
                            font.features: { "tnum": 1 }
                            color: model.apagada ? Kirigami.Theme.disabledTextColor : Kirigami.Theme.textColor
                            Layout.preferredWidth: raiz.anchoEdad; Layout.minimumWidth: raiz.anchoEdad
                            elide: Text.ElideRight
                        }
                        BarraMedida {
                            Layout.fillWidth: true
                            visible: !model.apagada
                            valor: model.fraccion
                            nivel: model.nivel
                            descripcion: "Edad del sello de " + model.orden + " (vence a los " + model.venceA + ")"
                            texto: ""
                        }
                        Item { Layout.fillWidth: true; visible: model.apagada }
                        QQC2.Label {
                            visible: !raiz.estrecha
                            text: model.ultimo
                            color: Kirigami.Theme.disabledTextColor
                            Layout.preferredWidth: raiz.anchoFecha; Layout.minimumWidth: raiz.anchoFecha
                            elide: Text.ElideRight
                        }
                        QQC2.Label {
                            text: model.proxima
                            color: model.proxima === "—" ? Kirigami.Theme.disabledTextColor : Kirigami.Theme.textColor
                            Layout.preferredWidth: raiz.anchoFecha; Layout.minimumWidth: raiz.anchoFecha
                            elide: Text.ElideRight
                        }
                    }
                    // la nota corta solo cuando algo pide mirada; el porqué entero va en el panel de detalle
                    QQC2.Label {
                        objectName: "notaFila"
                        visible: model.nota !== ""
                        Layout.fillWidth: true
                        Layout.leftMargin: Diseno.ajustado
                        font: Kirigami.Theme.smallFont
                        elide: Text.ElideRight
                        color: Kirigami.Theme.textColor     // el nivel lo dicen la píldora y la barra
                        text: model.nota
                    }
                }
            }
        }
    }
}
