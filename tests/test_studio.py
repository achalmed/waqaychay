"""tests/test_studio.py — la ventana: que lea el contrato, que no invente y que se construya.

Nada de esto abre una ventana de verdad: la prueba de humo usa QT_QPA_PLATFORM=offscreen. Y nada toca los
respaldos del autor: el motor se sustituye por un guion de pega que imprime un JSON fijo.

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
from datetime import datetime
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
STUDIO = REPO / "studio"
sys.path.insert(0, str(STUDIO))

DATOS_DE_PEGA = {
    "version": 1,
    "generado": "2026-12-07T11:00:00Z",
    "sede": {"montada": True, "archdisk": "/disco", "respaldos": "/disco/respaldos",
             "papelera_dias": 30, "datos": "/datos"},
    "copias": [
        {"orden": "espejo", "unidad": "respaldo-documents", "ultimo": "2026-12-07T10:09:19Z",
         "edad_horas": 1, "aviso_horas": 24, "vencido_horas": 72, "nivel": "positivo",
         "nunca": False, "apagada": False, "saltadas": 0, "motivo_salto": "", "porque": ""},
        {"orden": "manifiesto", "unidad": "integridad-manifiesto", "ultimo": "2026-11-01T06:00:00Z",
         "edad_horas": 860, "aviso_horas": 840, "vencido_horas": 1680, "nivel": "neutro",
         "nunca": False, "apagada": False, "saltadas": 3, "motivo_salto": "el disco no estaba puesto",
         "porque": "systemd la saltó 3 veces desde entonces porque el disco no estaba puesto"},
        {"orden": "nube", "unidad": "respaldo-nube", "ultimo": None, "edad_horas": None,
         "aviso_horas": 192, "vencido_horas": 384, "nivel": "inactivo", "nunca": True,
         "apagada": True, "saltadas": 0, "motivo_salto": "",
         "porque": "NUNCA ha corrido: no hay ninguna copia fuera de casa"},
    ],
    "unidades": [
        {"nombre": "respaldo-documents", "orden": "espejo", "instalada": True,
         "ejecutable": "/bin/true", "calendario": "*-*-* 05:00:00", "habilitada": "enabled",
         "activa": "active", "ultima": "2026-12-07T05:09:11-05:00", "proxima": "2026-12-08T05:00:16-05:00",
         "apagada": False, "nivel": "positivo", "motivo": ""},
        {"nombre": "integridad-sqlite", "orden": "sqlite", "instalada": False, "ejecutable": "",
         "calendario": "", "habilitada": "", "activa": "", "ultima": None, "proxima": None,
         "apagada": False, "nivel": "neutro", "motivo": "no hay unidad instalada"},
        {"nombre": "respaldo-nube", "orden": "nube", "instalada": True, "ejecutable": "/bin/true",
         "calendario": "Sun *-*-* 06:00:00", "habilitada": "disabled", "activa": "inactive",
         "ultima": None, "proxima": None, "apagada": True, "nivel": "inactivo",
         "motivo": "apagado a propósito (disabled/inactive)"},
    ],
    "papelera": {
        "dias": 30,
        "carpetas": [
            {"fecha": "2026-11-06", "bytes": 1024, "edad_dias": 31, "rota_en_dias": 0, "rota_ya": True},
            {"fecha": "2026-12-07", "bytes": 2048, "edad_dias": 0, "rota_en_dias": 31, "rota_ya": False},
        ],
        "total_bytes": 3072, "carpetas_n": 2,
    },
    "repos": {
        "lista": [
            {"id": "conremoto", "ruta": "conremoto", "remoto": True, "estado": "OK",
             "bundles": 0, "ultimo_bundle": None},
            {"id": "sinremoto", "ruta": "sinremoto", "remoto": False, "estado": "OK+bundle",
             "bundles": 2, "ultimo_bundle": "2026-12"},
            {"id": "sinnada", "ruta": "sinnada", "remoto": False, "estado": "OK",
             "bundles": 0, "ultimo_bundle": None},
        ],
        "total": 3, "sin_remoto": 2, "con_bundle": 1, "bundles_por_repo": 2, "lista_presente": True,
    },
    "fuera_de_casa": {"hay": False, "apagada": True,
                      "motivo": "la copia 3a está apagada por decisión del autor (2026-12-07)"},
}


def motor_de_pega(carpeta: Path, cuerpo: str = "", salida: int = 0) -> Path:
    """Un `respaldar.sh` que imprime lo que se le diga: así la prueba no toca los respaldos de nadie."""
    p = carpeta / "respaldar.sh"
    p.write_text("#!/usr/bin/env bash\n"
                 f"cat <<'JSON'\n{cuerpo or json.dumps(DATOS_DE_PEGA)}\nJSON\n"
                 f"exit {salida}\n", encoding="utf-8")
    p.chmod(0o755)
    return p


class Motor(unittest.TestCase):
    """El contrato con el programa de terminal."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="waqaychay-studio-"))
        self.addCleanup(lambda: shutil.rmtree(self.tmp, ignore_errors=True))

    def estado(self, cuerpo: str = "", salida: int = 0):
        from waqaychay_app.services import motor
        return motor.leer_estado(motor_de_pega(self.tmp, cuerpo, salida))

    def test_lee_el_contrato_completo(self):
        e = self.estado()
        self.assertTrue(e.montada)
        self.assertEqual(e.papelera_dias, 30)
        self.assertEqual(len(e.copias), 3)
        self.assertEqual(len(e.unidades), 3)
        self.assertEqual(len(e.papelera), 2)
        self.assertEqual(e.papelera_bytes, 3072)
        self.assertEqual(e.repos_sin_remoto, 2)

    def test_un_contrato_de_otra_version_no_se_interpreta(self):
        """Antes negarse que adivinar: si el guion cambia de contrato, la ventana lo dice, no inventa."""
        from waqaychay_app.services import motor
        d = json.loads(json.dumps(DATOS_DE_PEGA)); d["version"] = 99
        with self.assertRaises(motor.MotorError):
            self.estado(json.dumps(d))

    def test_salida_que_no_es_json_se_dice(self):
        from waqaychay_app.services import motor
        with self.assertRaises(motor.MotorError):
            self.estado("esto no es json")

    def test_si_el_motor_falla_se_dice(self):
        from waqaychay_app.services import motor
        with self.assertRaises(motor.MotorError):
            self.estado("{}", salida=2)

    # --- lo que la ventana pregunta ---------------------------------------------------------------
    def test_una_copia_apagada_no_cuenta_como_copia_con_problema(self):
        """Las dos de la nube están apagadas por decisión del autor: pintarlas como fallo sería mentir,
        y esconderlas, peor. Se cuentan aparte."""
        e = self.estado()
        self.assertEqual([c.orden for c in e.copias_vivas], ["espejo", "manifiesto"])
        self.assertEqual([c.orden for c in e.copias_con_problema], ["manifiesto"])

    def test_una_copia_saltada_se_distingue_de_una_copia_al_dia(self):
        """El hallazgo que da sentido a la ventana: systemd cuenta la saltada como `Result=success`."""
        e = self.estado()
        self.assertEqual([c.orden for c in e.copias_saltadas], ["manifiesto"])
        self.assertEqual(e.copias[1].saltadas, 3)

    def test_una_unidad_apagada_no_es_una_unidad_con_problema(self):
        e = self.estado()
        self.assertEqual([u.nombre for u in e.unidades_con_problema], ["integridad-sqlite"])

    def test_un_repo_sin_remoto_y_sin_bundle_no_esta_en_ninguna_parte(self):
        """Sin remoto y sin bundle, de ese repo no existe copia fuera de su propia carpeta."""
        e = self.estado()
        self.assertEqual([r.id for r in e.repos_desprotegidos], ["sinnada"])

    def test_la_cuenta_atras_de_la_papelera_es_la_de_la_proxima_corrida(self):
        e = self.estado()
        self.assertEqual([c.fecha for c in e.papelera_rota_ya], ["2026-11-06"])
        self.assertEqual(e.dias_para_rotar, 0)

    def test_sin_papelera_no_hay_cuenta_atras_que_inventar(self):
        d = json.loads(json.dumps(DATOS_DE_PEGA))
        d["papelera"]["carpetas"] = []
        self.assertIsNone(self.estado(json.dumps(d)).dias_para_rotar)

    # --- las órdenes: la ventana no reimplementa nada ----------------------------------------------
    def test_la_orden_simula_por_omision(self):
        """Regla 3 del espacio de trabajo: sin --aplicar no se escribe. La ventana no puede saltársela."""
        from waqaychay_app.services import motor
        self.assertIn("--dry-run", motor.orden_copia("espejo", False))
        self.assertNotIn("--dry-run", motor.orden_copia("espejo", True))
        self.assertEqual(motor.orden_copia("espejo", True, forzar=True), ["--forzar", "espejo"])

    def test_una_orden_que_no_es_del_programa_se_rechaza(self):
        """La ventana lanza subcomandos del guion, no órdenes arbitrarias."""
        from waqaychay_app.services import motor
        for malo in ("desinstalar", "rm", "", "espejo; rm -rf /"):
            with self.assertRaises(motor.MotorError, msg=malo):
                motor.orden_copia(malo, True)

    def test_verificar_no_lleva_nada_que_escriba(self):
        from waqaychay_app.services import motor
        self.assertEqual(motor.orden_verificar(), ["verificar"])

    def test_una_copia_apagada_no_se_corre_desde_la_ventana(self):
        e = self.estado()
        porden = {c.orden: c for c in e.copias}
        self.assertFalse(porden["nube"].se_puede_correr)
        self.assertTrue(porden["espejo"].se_puede_correr)


class Redaccion(unittest.TestCase):
    """Lo único que la ventana añade al contrato: decirlo en palabras. Que no mienta al redondear."""

    def test_la_edad_se_dice_en_horas_hasta_dos_dias_y_luego_en_dias(self):
        from waqaychay_app.controladores.panel import edad_legible
        self.assertEqual(edad_legible(None), "nunca")
        self.assertEqual(edad_legible(0), "hace menos de 1 h")
        self.assertEqual(edad_legible(26), "hace 26 h")
        self.assertEqual(edad_legible(860), "hace 35 d")

    def test_una_fecha_que_no_se_puede_analizar_se_enseña_tal_cual(self):
        """Antes enseñar el dato crudo que inventar una fecha o dejar un hueco."""
        from waqaychay_app.controladores.panel import fecha_corta
        self.assertEqual(fecha_corta(None), "—")
        self.assertEqual(fecha_corta("ni idea"), "ni idea")
        # el año se dice cuando no es el de hoy: «mar 7 dic» a secas no distingue una semana de un año
        self.assertIn("2019", fecha_corta("2019-12-07T05:09:11-05:00"))
        hoy = datetime.now().astimezone()
        self.assertNotIn(str(hoy.year), fecha_corta(hoy.isoformat()))


class Frontera(unittest.TestCase):
    """La ventana lee y lanza subcomandos; no copia, no borra y no habla con systemd por su cuenta.

    Si alguna de estas aparece en el controlador, la frontera se borró y hay dos implementaciones del
    mismo criterio: justo lo que el contrato de datos existe para evitar.
    """

    def test_el_controlador_no_reimplementa_el_motor(self):
        from waqaychay_app.controladores.panel import Panel
        for prohibido in ("copiar", "rotar", "borrar", "sellar", "instalar", "habilitar_timer",
                          "leer_journal", "calcular_edad"):
            self.assertFalse(hasattr(Panel, prohibido), f"{prohibido} no debería estar en la ventana")
        for suyo in ("actualizar", "correr", "verificar", "copias", "unidades", "papelera", "repos"):
            self.assertTrue(hasattr(Panel, suyo), f"falta {suyo}")

    def test_el_motor_solo_ejecuta_el_guion(self):
        """La ventana no habla con systemd, ni con rsync, ni con el disco: lanza subcomandos del guion.

        Se mira lo que EJECUTA, no lo que su prosa nombra: los comentarios explican el motor y es bueno
        que lo nombren. Lo que no puede haber es un segundo programa que pregunte por su cuenta, porque
        entonces habría dos respuestas posibles a «¿está corriendo el respaldo?».
        """
        from waqaychay_app.services import motor
        tmp = Path(tempfile.mkdtemp(prefix="waqaychay-frontera-"))
        self.addCleanup(lambda: shutil.rmtree(tmp, ignore_errors=True))
        visto = []
        real = motor.subprocess.run

        def espia(orden, *a, **kw):
            visto.append(list(orden))
            return real(orden, *a, **kw)

        motor.subprocess.run = espia
        self.addCleanup(lambda: setattr(motor.subprocess, "run", real))
        motor.leer_estado(motor_de_pega(tmp))
        self.assertEqual(len(visto), 1, visto)
        self.assertEqual(visto[0][0], "bash")
        self.assertEqual(visto[0][2:], ["datos"])

    def test_el_motor_no_nombra_a_systemd_en_su_codigo(self):
        """Quien le pregunta a systemd es el guion, en las mismas funciones que usa `verificar`."""
        fuente = (STUDIO / "waqaychay_app" / "services" / "motor.py").read_text(encoding="utf-8")
        for prohibido in ("systemctl", "journalctl"):
            self.assertNotIn(prohibido, fuente, f"el motor de la ventana nombra {prohibido}")

    def test_ninguna_carpeta_de_inicio_literal_en_el_studio(self):
        """N 5.1: las rutas de la máquina llegan en el JSON de `datos`, no escritas en el código."""
        for f in sorted(STUDIO.rglob("*.py")) + sorted(STUDIO.rglob("*.qml")):
            texto = f.read_text(encoding="utf-8")
            self.assertNotIn("/home/", texto, f"{f.relative_to(REPO)} lleva una ruta de inicio literal")


class Ventana(unittest.TestCase):
    """Que se construya de verdad, con el Python del sistema y sin pantalla."""

    def test_humo(self):
        entorno = {**os.environ, "QT_QPA_PLATFORM": "offscreen", "GUI_COMUN_SIN_NOTIFICACIONES": "1"}
        r = subprocess.run(["/usr/bin/python3", str(STUDIO / "main.py"), "--smoke"],
                           capture_output=True, text=True, timeout=300, env=entorno)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        # un TypeError o un «is not a function» de QML no hacen fallar la salida: se miran a mano
        for ruido in ("TypeError", "is not a function", "ReferenceError", "no está disponible"):
            self.assertNotIn(ruido, r.stderr, f"QML se quejó: {ruido}")


if __name__ == "__main__":
    unittest.main()
