// DetalleCopia.qml — el panel de detalle: la copia sobre la que actúan «Simular» y «Correr», entera. Su sello y su
// edad frente a los dos plazos, por qué está como está, y lo que systemd va a hacer con ella (calendario y estado
// del timer, en palabras; cuándo disparó y cuándo vuelve; cuántas veces la saltó). En la papelera y en los repos
// enseña la copia que hace el trabajo de esa vista (`espejo`, `git`) y dice por qué.
// Las acciones van aquí, junto al nombre de la copia, y no en un pie lejos de una selección que no se veía.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami
import GuiComun
import GuiComun.Diseno

PanelDetalles {
    id: raiz
    required property var panel
    property bool enPapelera: false
    readonly property var d: panel.detalle
    readonly property bool hay: d.orden !== undefined

    titulo: hay ? d.orden : ""
    subtitulo: hay ? "Unidad " + d.unidad : ""
    icono: hay ? d.icono : ""
    mensajeVacio: panel.cargando ? "Mirando los respaldos…" : "Sin datos todavía"
    iconoVacio: "drive-harddisk"
    anchoPreferido: Kirigami.Units.gridUnit * 21
    anchoMinimo: Kirigami.Units.gridUnit * 17

    component Dato: QQC2.Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
    }
    component Rotulo: QQC2.Label {
        Layout.alignment: Qt.AlignTop | Qt.AlignRight
        color: Kirigami.Theme.disabledTextColor
    }

    QQC2.ScrollView {
        id: hoja
        contentWidth: availableWidth
        clip: true
        ColumnLayout {
            width: hoja.availableWidth
            spacing: Diseno.separacion

            QQC2.Label {
                objectName: "notaDeVista"
                visible: raiz.panel.notaDeVista !== ""
                text: raiz.panel.notaDeVista
                wrapMode: Text.WordWrap
                color: Kirigami.Theme.disabledTextColor
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
            }

            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Diseno.separacion
                EtiquetaNivel { objectName: "estadoDetalle"; nivel: raiz.d.nivel ?? ""; text: raiz.d.estado ?? "" }
                QQC2.Label {
                    Layout.fillWidth: true
                    text: raiz.d.apagada ? "" : (raiz.d.sello ?? "")
                    elide: Text.ElideRight
                }
            }
            ColumnLayout {
                visible: raiz.hay && !raiz.d.apagada
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                spacing: Diseno.fino
                BarraMedida {
                    Layout.fillWidth: true
                    valor: raiz.d.fraccion ?? 0
                    nivel: raiz.d.nivel ?? ""
                    descripcion: "Edad del sello frente a su vencimiento"
                }
                QQC2.Label {
                    Layout.fillWidth: true
                    font: Kirigami.Theme.smallFont
                    color: Kirigami.Theme.disabledTextColor
                    wrapMode: Text.WordWrap
                    text: "Aviso: " + (raiz.d.avisaA ?? "") + " · vencimiento: " + (raiz.d.venceA ?? "")
                          + ". Los mismos plazos que vigilan «verificar» y el doctor."
                }
            }
            QQC2.Label {
                objectName: "porqueDetalle"
                visible: (raiz.d.porque ?? "") !== ""
                text: raiz.d.porque ?? ""
                wrapMode: Text.WordWrap
                color: raiz.d.nivel === "negativo" ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
            }

            Kirigami.Separator { Layout.fillWidth: true }

            GridLayout {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                columns: 2
                columnSpacing: Diseno.separacion
                rowSpacing: Diseno.ajustado
                Rotulo { text: "Sellada" }
                Dato { text: raiz.d.ultimo ?? "—" }
                Rotulo { text: "Próxima corrida" }
                Dato { text: (raiz.d.proxima ?? "—") + (raiz.d.proximaEn ? " (" + raiz.d.proximaEn + ")" : "") }
                Rotulo { text: "Calendario" }
                Dato { text: raiz.d.calendario ?? "—" }
                Rotulo { text: "Timer" }
                Dato { objectName: "timerDetalle"; text: raiz.d.timer ?? "—" }
                Rotulo { text: "Último disparo" }
                Dato { text: raiz.d.ultimoDisparo ?? "—" }
                Rotulo { text: "Saltadas"; visible: (raiz.d.saltadas ?? 0) > 0 }
                Dato {
                    visible: (raiz.d.saltadas ?? 0) > 0
                    text: (raiz.d.saltadasTexto ?? "") + ". systemd lo cuenta como éxito; por eso se mira el diario."
                }
            }

            Kirigami.Separator { Layout.fillWidth: true }

            QQC2.Label {
                visible: raiz.panel.ordenApagada !== ""
                text: raiz.panel.ordenApagada
                wrapMode: Text.WordWrap
                color: Kirigami.Theme.disabledTextColor
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
            }
            // Simular no escribe; correr sí, y pregunta antes. Separadas por más de un botón de ancho no hace falta:
            // ninguna de las dos destruye nada sin confirmar.
            Flow {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing
                Layout.rightMargin: Kirigami.Units.largeSpacing
                Layout.bottomMargin: Kirigami.Units.largeSpacing
                spacing: Diseno.separacion
                BotonAccion { objectName: "botonSimular"; accion: studio.acciones.accion("copia.simular"); plano: false }
                BotonPrincipal { objectName: "botonCorrer"; accion: studio.acciones.accion("copia.correr") }
                BotonAccion {
                    visible: raiz.enPapelera
                    accion: studio.acciones.accion("papelera.abrir")
                    plano: false
                }
            }
        }
    }
}
