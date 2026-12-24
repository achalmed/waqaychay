"""tests/test_ventana.py — la ventana pulsada, no solo cargada: qué pasa al mirar, verificar, simular y correr.

La prueba de humo dice que el QML carga; no dice que una orden haga algo. Aquí se abre la ventana de verdad (sin
pantalla, con el Python del sistema) sobre la muestra y su motor de pega, se pulsan las órdenes y se mira qué le
pidió la ventana al guion (`llamadas.txt`) y qué quedó en pantalla. Nada toca los respaldos de nadie.

    tests/run.sh
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
STUDIO = REPO / "studio"
sys.path.insert(0, str(STUDIO))

PRELUDIO = '''
import json, os, sys
sys.path.insert(0, {studio!r})
import capturar
from pathlib import Path
from gui_comun.qt import QObject
app, raiz, piezas, carpeta = capturar.abrir({caso!r}, {ancho}, {alto}, carpeta=Path({motor!r}))
panel, tareas, acciones = piezas["panel"], piezas["tareas"], piezas["acciones"]
informe = {{}}
def quieta():
    return capturar.esperar(app, lambda: not panel.cargando and not tareas.activa)
def pasar(ms=150):
    import time
    fin = time.monotonic() + ms / 1000
    while time.monotonic() < fin:
        app.app.processEvents(); time.sleep(0.01)
def llamadas():
    f = carpeta / "llamadas.txt"
    return f.read_text(encoding="utf-8").splitlines() if f.is_file() else []
def hijo(nombre):
    return raiz.findChild(QObject, nombre)
def pista():
    return raiz.property("mensajes").property("pista")
'''
EPILOGO = '''
pasar(50)
print("INFORME " + json.dumps(informe, ensure_ascii=False))
sys.stdout.flush(); sys.stderr.flush()
os._exit(0)          # sin desmontar la ventana: el cierre de QML escribe ruido que no es de la prueba
'''
RUIDO = ("TypeError", "ReferenceError", "is not a function", "no está disponible", "Unable to assign",
         "is not defined", "Binding loop", "Cannot assign")


def carpeta_de_prueba(prefijo: str) -> Path:
    base = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "pytest" / "waqaychay"
    base.mkdir(parents=True, exist_ok=True)
    return Path(tempfile.mkdtemp(prefix=prefijo, dir=base))


class VentanaPulsada(unittest.TestCase):
    def recorrer(self, guion: str, caso: str = "normal", ancho: int = 1280, alto: int = 800) -> dict:
        """Abre la ventana sobre la muestra, corre `guion` (Python, con `raiz`, `panel`, `acciones`, `informe`…) y
        devuelve el `informe` que el guion llenó. Falla si QML escribió un error mientras tanto."""
        import waqaychay_app  # noqa: F401  (localiza gui_comun)
        from gui_comun.galeria.captura import entorno_de_captura
        tmp = carpeta_de_prueba("ventana-")
        self.addCleanup(lambda: shutil.rmtree(tmp, ignore_errors=True))
        env = entorno_de_captura(tmp)
        env["GUI_COMUN_SIN_NOTIFICACIONES"] = "1"
        codigo = PRELUDIO.format(studio=str(STUDIO), caso=caso, ancho=ancho, alto=alto, motor=str(tmp / "motor")) \
            + guion + EPILOGO
        r = subprocess.run(["/usr/bin/python3", "-c", codigo], capture_output=True, text=True, timeout=120, env=env)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        for ruido in RUIDO:
            self.assertNotIn(ruido, r.stderr, f"QML se quejó ({ruido}):\n{r.stderr}")
        linea = next((x for x in r.stdout.splitlines() if x.startswith("INFORME ")), None)
        self.assertIsNotNone(linea, r.stdout + r.stderr)
        return json.loads(linea[len("INFORME "):])

    # --- lo roto o engañoso que señaló el diagnóstico ----------------------------------------------------------
    def test_mirar_los_respaldos_no_abre_el_panel_inferior(self):
        """Antes cada F5 —y el arranque— abría la salida para una línea y se comía un cuarto de la ventana."""
        i = self.recorrer('''
informe["al_abrir"] = raiz.property("mostrarInferior")
acciones.ejecutar("estado.actualizar"); quieta(); pasar()
informe["tras_f5"] = raiz.property("mostrarInferior")
informe["llamadas"] = llamadas()
''')
        self.assertFalse(i["al_abrir"])
        self.assertFalse(i["tras_f5"])
        self.assertEqual(i["llamadas"], ["datos", "datos"])

    def test_simular_abre_la_salida_y_no_escribe(self):
        """La salida de una simulación es lo que se pidió leer: ahí sí se abre el panel. Y va con --dry-run."""
        i = self.recorrer('''
acciones.ejecutar("copia.simular"); quieta(); pasar()
informe["inferior"] = raiz.property("mostrarInferior")
informe["llamadas"] = llamadas()
informe["salida"] = piezas["consola"].salida.texto
''')
        self.assertTrue(i["inferior"])
        self.assertIn("--dry-run --forzar espejo", i["llamadas"])
        self.assertNotIn("--forzar espejo", i["llamadas"])              # la de verdad no se pidió
        self.assertIn("no se escribió", i["salida"])

    def test_verificar_dice_que_avisa_en_vez_de_mandar_a_leer_la_salida(self):
        """`verificar` sale 1 siempre (no hay copia fuera): el aviso de cada vez dejaba de leerse. Ahora nombra lo
        que avisa de nuevo, en la barra de estado, y no abre nada."""
        i = self.recorrer('''
acciones.ejecutar("estado.verificar"); quieta(); pasar()
informe["pista"] = pista()
informe["inferior"] = raiz.property("mostrarInferior")
informe["llamadas"] = llamadas()
''')
        self.assertEqual(i["pista"], "Verificado con avisos: manifiesto hace 35 d")
        self.assertFalse(i["inferior"])
        self.assertIn("verificar", i["llamadas"])

    def test_verificar_con_todo_al_dia_no_grita(self):
        i = self.recorrer('''
acciones.ejecutar("estado.verificar"); quieta(); pasar()
informe["pista"] = pista()
''', caso="al_dia")
        self.assertEqual(i["pista"], "Verificado: nada roto; sigue sin haber copia fuera de casa")

    def test_verificar_con_un_respaldo_roto_es_un_error_y_abre_la_salida(self):
        i = self.recorrer('''
acciones.ejecutar("estado.verificar"); quieta(); pasar()
informe["inferior"] = raiz.property("mostrarInferior")
informe["error"] = hijo("dialogoError").property("visible")
''', caso="rota")
        self.assertTrue(i["inferior"])
        self.assertTrue(i["error"])

    def test_correr_pregunta_antes_y_no_llama_al_motor_hasta_confirmar(self):
        i = self.recorrer('''
acciones.ejecutar("copia.correr"); pasar(300)
informe["pregunta"] = hijo("confirmacion").property("visible")
informe["antes"] = llamadas()
hijo("confirmacion").accept(); quieta(); pasar()
informe["despues"] = llamadas()
''')
        self.assertTrue(i["pregunta"])
        self.assertEqual(i["antes"], ["datos"])
        self.assertIn("--forzar espejo", i["despues"])

    def test_ningun_atajo_pisa_la_costumbre_ni_se_repite(self):
        """Ctrl+V era «Verificar», Ctrl+S «Simular» y Ctrl+P abría la papelera: pegar, guardar e imprimir."""
        i = self.recorrer('''
informe["atajos"] = {n: acciones.accion(n).atajo for n in acciones.nombres()}
informe["conflictos"] = acciones.conflictos()
''')
        costumbre = {"ctrl+v", "ctrl+c", "ctrl+x", "ctrl+z", "ctrl+s", "ctrl+p", "ctrl+a", "ctrl+f", "ctrl+n",
                     "ctrl+o", "ctrl+w"}
        propias = {n: a for n, a in i["atajos"].items() if not n.startswith(("app.", "ventana."))}
        for nombre, atajo in propias.items():
            self.assertNotIn(atajo.lower(), costumbre, f"{nombre} usa {atajo}")
        self.assertEqual(i["conflictos"], {})

    def test_cada_orden_propia_hace_algo_sin_que_qml_se_queje(self):
        """Pulsar todas las órdenes de la ventana, una tras otra: ninguna puede quedarse sin atender."""
        i = self.recorrer('''
propias = [n for n in acciones.nombres() if not n.startswith(("app.", "ventana."))]
for n in propias:
    if acciones.accion(n).habilitada:
        acciones.ejecutar(n); pasar(200)
        d = hijo("confirmacion")
        if d.property("visible"):
            d.reject(); pasar(100)
        quieta()
informe["propias"] = propias
''')
        self.assertGreaterEqual(len(i["propias"]), 6)

    # --- la reorganización: una copia y su timer son una fila; las cifras, arriba ---------------------------------
    def test_copias_y_tareas_son_una_sola_lista(self):
        """Antes había que cruzar dos vistas para saber si una copia con el sello al día iba a volver a correr."""
        i = self.recorrer('''
m = panel.copias
informe["filas"] = [m.fila(n) for n in range(m.filas)]
ops = hijo("selectorVistas").property("opciones")
informe["vistas"] = [o["clave"] for o in (ops.toVariant() if hasattr(ops, "toVariant") else ops)]
informe["detalle"] = panel.detalle
''')
        filas = {f["orden"]: f for f in i["filas"]}
        self.assertEqual(list(filas), ["espejo", "manifiesto", "git", "sqlite", "nube", "nube-check"])
        self.assertEqual(i["vistas"], ["copias", "papelera", "repos"])
        self.assertEqual(filas["espejo"]["estado"], "al día")
        self.assertEqual(filas["espejo"]["timer"], "en marcha")
        self.assertEqual(filas["espejo"]["calendario"], "cada día a las 05:00")
        self.assertNotEqual(filas["espejo"]["proxima"], "—")
        self.assertEqual(filas["manifiesto"]["estado"], "con aviso")
        self.assertIn("systemd la saltó 3 veces", filas["manifiesto"]["saltadasTexto"])
        self.assertEqual(filas["nube"]["estado"], "apagada")
        self.assertEqual(filas["nube"]["proxima"], "—")
        self.assertEqual(filas["nube"]["timer"], "apagada a propósito")
        for f in filas.values():                       # el lector de pantalla oye la fila entera de una vez
            self.assertTrue(f["accesible"].startswith(f["orden"] + ": " + f["estado"]), f["accesible"])
        self.assertEqual(i["detalle"]["orden"], "espejo")

    def test_un_timer_parado_se_ve_en_la_fila_y_en_la_cifra(self):
        """El caso que la separación en dos vistas escondía (las combinaciones, en test_studio.Fusion)."""
        i = self.recorrer('''
informe["espejo"] = panel.copias.fila(0)
informe["n"] = panel.nCopiasConProblema
informe["cifra"] = panel.indicadores[0]
''', caso="rota")
        self.assertEqual(i["espejo"]["estado"], "timer parado")
        self.assertEqual(i["espejo"]["nivel"], "negativo")
        self.assertFalse(i["espejo"]["alDia"])
        self.assertIn("deshabilitada", i["espejo"]["porque"])
        self.assertGreaterEqual(i["n"], 1)
        self.assertEqual(i["cifra"]["nivel"], "negativo")
        self.assertIn("espejo", i["cifra"]["detalle"])

    def test_las_cinco_cifras_y_a_donde_llevan(self):
        i = self.recorrer('''
from PySide6.QtCore import QMetaObject, Q_ARG, Qt
informe["cifras"] = panel.indicadores
informe["tira"] = hijo("tira") is not None
QMetaObject.invokeMethod(raiz, "irA", Qt.DirectConnection, Q_ARG("QVariant", "papelera")); pasar()
informe["a_papelera"] = [raiz.property("vista"), panel.vista]
QMetaObject.invokeMethod(raiz, "irA", Qt.DirectConnection, Q_ARG("QVariant", "fuera")); pasar()
informe["a_fuera"] = [raiz.property("vista"), panel.ordenElegida]
informe["correr"] = acciones.accion("copia.correr").habilitada
''')
        cifras = {c["clave"]: c for c in i["cifras"]}
        self.assertEqual(list(cifras), ["copias", "proxima", "papelera", "repos", "fuera"])
        self.assertTrue(i["tira"])
        self.assertEqual(cifras["copias"]["valor"], "3 de 4")
        self.assertEqual(cifras["copias"]["detalle"], "manifiesto hace 35 d")
        self.assertEqual(cifras["repos"]["valor"], "3 de 6")
        self.assertEqual(cifras["repos"]["nivel"], "negativo")
        self.assertEqual(cifras["fuera"]["valor"], "ninguna")
        self.assertEqual(cifras["fuera"]["nivel"], "neutro")         # un riesgo aceptado: se dice, no se pinta de fallo
        self.assertEqual(i["a_papelera"], ["papelera", "papelera"])
        self.assertEqual(i["a_fuera"], ["copias", "nube"])
        self.assertFalse(i["correr"])                                 # una copia apagada no se corre desde la ventana

    def test_simular_y_correr_dicen_siempre_sobre_que_actuan(self):
        """En la papelera actúan sobre `espejo` (quien la rota) y en los repos sobre `git` (quien empaqueta)."""
        i = self.recorrer('''
def textos():
    pasar(80)
    return [panel.orden, acciones.accion("copia.simular").texto, acciones.accion("copia.correr").texto]
panel.elegirOrden("manifiesto"); informe["copias"] = textos()
acciones.ejecutar("vista.papelera"); informe["papelera"] = textos()
informe["nota"] = panel.notaDeVista
acciones.ejecutar("vista.repos"); informe["repos"] = textos()
acciones.ejecutar("copia.simular"); quieta(); pasar()
informe["llamadas"] = llamadas()
acciones.ejecutar("vista.copias"); informe["vuelta"] = textos()
informe["marcada"] = [n for n in ("vista.copias", "vista.papelera", "vista.repos") if acciones.accion(n).marcada]
''')
        self.assertEqual(i["copias"][0], "manifiesto")
        self.assertIn("«manifiesto»", i["copias"][1]); self.assertIn("«manifiesto»", i["copias"][2])
        self.assertEqual(i["papelera"][0], "espejo")
        self.assertIn("«espejo»", i["papelera"][1])
        self.assertIn("espejo", i["nota"])
        self.assertEqual(i["repos"][0], "git")
        self.assertIn("--dry-run --forzar git", i["llamadas"])
        self.assertEqual(i["vuelta"][0], "manifiesto")                # la elegida en la lista no se pierde
        self.assertEqual(i["marcada"], ["vista.copias"])

    def test_una_vista_guardada_que_ya_no_existe_abre_las_copias(self):
        """Quien cerró la versión anterior en «Tareas» no puede abrir una ventana en blanco."""
        i = self.recorrer('''
raiz.setProperty("vista", "tareas"); pasar()
informe["vista"] = [raiz.property("vista"), panel.vista]
''')
        self.assertEqual(i["vista"], ["copias", "copias"])

    def test_sin_el_disco_la_papelera_lo_dice_en_su_sitio(self):
        i = self.recorrer('''
acciones.ejecutar("vista.papelera"); pasar()
v = hijo("papeleraVacia")
informe["vacia"] = [v.property("visible"), v.property("text"), v.property("explanation")]
informe["conteo"] = hijo("conteo").property("text")
informe["abrir"] = acciones.accion("papelera.abrir").habilitada
informe["contexto"] = raiz.property("contexto")
''', caso="sin_disco")
        self.assertTrue(i["vacia"][0])
        self.assertIn("disco", (i["vacia"][1] + " " + i["vacia"][2]).lower())
        self.assertEqual(i["conteo"], "sin el disco puesto")
        self.assertFalse(i["abrir"])
        self.assertIn("no está puesto", i["contexto"])

    def test_recien_instalado_cada_vista_dice_que_falta(self):
        i = self.recorrer('''
informe["copias"] = [panel.copias.fila(n)["estado"] for n in range(panel.copias.filas)]
acciones.ejecutar("vista.papelera"); pasar()
informe["papelera"] = hijo("papeleraVacia").property("visible")
acciones.ejecutar("vista.repos"); pasar()
v = hijo("reposVacia")
informe["repos"] = [v.property("visible"), v.property("text") + " " + v.property("explanation")]
''', caso="vacia")
        self.assertIn("nunca corrió", i["copias"])
        self.assertTrue(i["papelera"])
        self.assertTrue(i["repos"][0])
        self.assertIn("lista", i["repos"][1])

    def test_ningun_aviso_en_franja_dentro_de_la_ventana(self):
        """Los avisos sin decisión van a la notificación de KDE o a la barra de estado, no a una franja (R28)."""
        for f in sorted((STUDIO / "waqaychay_app" / "qml").rglob("*.qml")):
            texto = f.read_text(encoding="utf-8")
            for prohibido in ("InlineMessage", "PanelNavegacion"):
                self.assertNotIn(prohibido, texto, f"{f.name} lleva {prohibido}")

    def test_un_aviso_no_se_repite_en_cada_relectura(self):
        i = self.recorrer('''
vistos = []
panel.aviso.connect(lambda t, c, o: vistos.append(t))
for _ in range(3):
    acciones.ejecutar("estado.actualizar"); quieta(); pasar(80)
informe["avisos"] = vistos
''')
        self.assertEqual(i["avisos"], [])              # el de arranque ya se dio; releer no lo vuelve a notificar

    def test_con_la_ventana_delante_el_aviso_va_a_la_barra_de_estado(self):
        """R28: con la ventana en primer plano no se emite una notificación del sistema. Y nunca una franja."""
        fuente = (STUDIO / "waqaychay_app" / "qml" / "Main.qml").read_text(encoding="utf-8")
        self.assertIn("function onAviso", fuente)
        self.assertIn("ventana.active", fuente)
        py = (STUDIO / "waqaychay_app" / "aplicacion.py").read_text(encoding="utf-8")
        self.assertNotIn("notificador.notificar", py, "el aviso volvió a ir directo a KDE, esté o no la ventana delante")
        i = self.recorrer('''
vistos = []
panel.aviso.connect(lambda t, c, o: vistos.append([t, c, o]))
panel._ultimo_aviso = ""                         # como recién abierta
acciones.ejecutar("estado.actualizar"); quieta(); pasar()
informe["avisos"] = vistos
informe["pista"] = pista()
informe["activa"] = raiz.property("active")
''')
        self.assertEqual(i["avisos"], [["systemd saltó una copia", "manifiesto: 3 veces", "manifiesto"]])
        if i["activa"]:
            self.assertEqual(i["pista"], "systemd saltó una copia: manifiesto: 3 veces")

    # --- accesibilidad y teclado ---------------------------------------------------------------------------------
    TECLAS = '''
from PySide6.QtCore import QCoreApplication, QEvent, Qt
from PySide6.QtGui import QKeyEvent
def tecla(k, mod=Qt.NoModifier):
    for tipo in (QEvent.KeyPress, QEvent.KeyRelease):
        QCoreApplication.sendEvent(raiz, QKeyEvent(tipo, k, mod))
    pasar(80)
'''

    def test_la_lista_de_copias_se_recorre_y_se_usa_sin_raton(self):
        """Flechas, Inicio y Fin eligen la copia; Intro simula la elegida. Las flechas no dan la vuelta."""
        i = self.recorrer(self.TECLAS + '''
lista = hijo("listaCopias")
lista.forceActiveFocus(); pasar()
informe["foco"] = lista.property("activeFocus")
pasos = []
for k in (Qt.Key_Down, Qt.Key_End, Qt.Key_Down, Qt.Key_Home, Qt.Key_Up, Qt.Key_Down):
    tecla(k); pasos.append(panel.ordenElegida)
informe["pasos"] = pasos
informe["marcada"] = lista.property("currentIndex")
informe["detalle"] = panel.detalle["orden"]
tecla(Qt.Key_Return); quieta(); pasar()
informe["llamadas"] = llamadas()
''')
        self.assertTrue(i["foco"])
        self.assertEqual(i["pasos"], ["manifiesto", "nube-check", "nube-check", "espejo", "espejo", "manifiesto"])
        self.assertEqual(i["marcada"], 1)
        self.assertEqual(i["detalle"], "manifiesto")                  # el detalle sigue a la fila elegida
        self.assertIn("--dry-run --forzar manifiesto", i["llamadas"])
        self.assertNotIn("--forzar manifiesto", i["llamadas"])        # Intro simula; correr de verdad pide Ctrl+Intro

    def test_cada_fila_se_nombra_entera_y_distinta_para_el_lector_de_pantalla(self):
        i = self.recorrer('''
informe["copias"] = [panel.copias.fila(n)["accesible"] for n in range(panel.copias.filas)]
informe["papelera"] = [panel.papelera.fila(n)["accesible"] for n in range(panel.papelera.filas)]
informe["repos"] = [panel.repos.fila(n)["accesible"] for n in range(panel.repos.filas)]
''')
        for nombre in ("copias", "papelera", "repos"):
            self.assertEqual(len(set(i[nombre])), len(i[nombre]), f"hay filas de {nombre} que se oyen igual")
            for texto in i[nombre]:
                self.assertIn(": ", texto)
        self.assertIn("sello hace 35 d", i["copias"][1])
        self.assertIn("systemd la saltó 3 veces", i["copias"][1])

    def test_el_estado_nunca_se_dice_solo_con_color(self):
        """Cada nivel lleva su palabra y su icono: quien no distingue el rojo del verde lee lo mismo."""
        i = self.recorrer('''
informe["filas"] = [[f["nivel"], f["estado"], f["icono"]] for f in (panel.copias.fila(n) for n in range(panel.copias.filas))]
''')
        por_nivel = {}
        for nivel, estado, icono in i["filas"]:
            self.assertTrue(estado and icono)
            por_nivel.setdefault(nivel, set()).add((estado, icono))
        # dos niveles distintos no comparten palabra ni icono
        vistos = [par for pares in por_nivel.values() for par in pares]
        self.assertEqual(len({e for e, _ in vistos}), len(vistos))

    def test_a_1024_por_640_cabe_y_no_se_queja(self):
        i = self.recorrer('''
pasar(200)
lista = hijo("listaCopias")
informe["lista"] = [lista.property("width"), lista.property("height"), lista.property("contentHeight")]
informe["tira"] = hijo("tira").property("height")
informe["ventana"] = [raiz.property("width"), raiz.property("height")]
''', ancho=1024, alto=640)
        self.assertEqual(i["ventana"], [1024, 640])
        ancho, alto, contenido = i["lista"]
        self.assertGreater(ancho, 400)
        # Con el panel de detalle abierto las cifras bajan a dos renglones y la sexta copia pide desplazar unos
        # píxeles: se alcanza con la rueda y con las flechas. Lo que no puede pasar es que la lista se quede en nada.
        self.assertGreaterEqual(alto, contenido * 0.8, f"a 1024×640 la lista se queda en {alto} de {contenido}")
        self.assertGreater(i["tira"], 0)


if __name__ == "__main__":
    unittest.main()
