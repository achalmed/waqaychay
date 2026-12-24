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


if __name__ == "__main__":
    unittest.main()
