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

import muestra  # noqa: E402  (studio/muestra.py: los datos inventados y el motor de pega)

# La muestra en un instante fijo: lo que se redacta en las pruebas no depende del día en que corren.
DATOS_DE_PEGA = muestra.datos_de_muestra("normal", muestra.AHORA_DE_PRUEBA)


def motor_de_pega(carpeta: Path, cuerpo: str = "", salida: int = 0, caso: str = "normal") -> Path:
    """El `respaldar.sh` de pega de la muestra, en el instante de las pruebas."""
    return muestra.motor_de_pega(carpeta, cuerpo, salida, caso=caso, ahora=muestra.AHORA_DE_PRUEBA)


class Motor(unittest.TestCase):
    """El contrato con el programa de terminal."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="waqaychay-studio-"))
        self.addCleanup(lambda: shutil.rmtree(self.tmp, ignore_errors=True))

    def estado(self, cuerpo: str = "", salida: int = 0, caso: str = "normal"):
        from waqaychay_app.services import motor
        return motor.leer_estado(motor_de_pega(self.tmp, cuerpo, salida, caso))

    def test_lee_el_contrato_completo(self):
        e = self.estado()
        self.assertTrue(e.montada)
        self.assertEqual(e.papelera_dias, 30)
        self.assertEqual(len(e.copias), 8)
        self.assertEqual(len(e.unidades), 8)
        self.assertEqual(len(e.papelera), 8)
        self.assertEqual(e.papelera_bytes, sum(c["bytes"] for c in DATOS_DE_PEGA["papelera"]["carpetas"]))
        self.assertEqual(e.repos_sin_remoto, 3)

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
        self.assertEqual([c.orden for c in e.copias_vivas], ["espejo", "manifiesto", "git", "sqlite", "tienda"])
        self.assertEqual([c.orden for c in e.copias_con_problema], ["manifiesto"])

    def test_una_copia_saltada_se_distingue_de_una_copia_al_dia(self):
        """El hallazgo que da sentido a la ventana: systemd cuenta la saltada como `Result=success`."""
        e = self.estado()
        self.assertEqual([c.orden for c in e.copias_saltadas], ["manifiesto"])
        self.assertEqual(e.copias[1].saltadas, 3)

    def test_una_unidad_apagada_no_es_una_unidad_con_problema(self):
        self.assertEqual(self.estado().unidades_con_problema, ())
        e = self.estado(caso="rota")            # el timer del espejo deshabilitado; las dos de la nube, apagadas
        self.assertEqual([u.nombre for u in e.unidades_con_problema], ["respaldo-documents"])

    def test_un_repo_sin_remoto_y_sin_bundle_no_esta_en_ninguna_parte(self):
        """Sin remoto y sin bundle, de ese repo no existe copia fuera de su propia carpeta."""
        e = self.estado()
        self.assertEqual([r.id for r in e.repos_desprotegidos], ["borradores"])

    def test_la_cuenta_atras_de_la_papelera_es_la_de_la_proxima_corrida(self):
        e = self.estado()
        self.assertEqual([c.edad_dias for c in e.papelera_rota_ya], [31])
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

    def test_un_plazo_se_dice_en_la_unidad_en_que_se_piensa(self):
        """Los umbrales del guion están en horas; «840 h» no le dice a nadie que son 35 días."""
        from waqaychay_app.controladores.panel import plazo_legible
        self.assertEqual(plazo_legible(24), "24 h")
        self.assertEqual(plazo_legible(72), "3 d")
        self.assertEqual(plazo_legible(840), "35 d")

    def test_lo_que_falta_se_dice_sin_inventar_cuando_ya_paso(self):
        from datetime import timedelta
        from waqaychay_app.controladores.panel import dentro_de
        ahora = datetime(2026, 12, 7, 11, 0).astimezone()
        self.assertEqual(dentro_de((ahora + timedelta(minutes=20)).isoformat(), ahora), "en 20 min")
        self.assertEqual(dentro_de((ahora + timedelta(hours=3)).isoformat(), ahora), "en 3 h")
        self.assertEqual(dentro_de((ahora + timedelta(days=5)).isoformat(), ahora), "en 5 d")
        self.assertEqual(dentro_de((ahora - timedelta(hours=1)).isoformat(), ahora), "")
        self.assertEqual(dentro_de(None, ahora), "")
        self.assertEqual(dentro_de("ni idea", ahora), "")

    def test_el_calendario_de_systemd_se_dice_en_palabras(self):
        """Solo las formas que el programa escribe en sus plantillas; otra cualquiera se enseña tal cual."""
        from waqaychay_app.controladores.panel import calendario_legible
        self.assertEqual(calendario_legible("*-*-* 05:00:00"), "cada día a las 05:00")
        self.assertEqual(calendario_legible("Sun *-*-* 06:00:00"), "cada domingo a las 06:00")
        self.assertEqual(calendario_legible("*-*-03 06:00:00"), "el día 3 de cada mes a las 06:00")
        self.assertEqual(calendario_legible(""), "sin calendario")
        self.assertEqual(calendario_legible("Mon..Fri 08:00"), "Mon..Fri 08:00")
        self.assertEqual(calendario_legible("hourly"), "hourly")

    def test_los_calendarios_del_guion_se_saben_decir(self):
        """Si el guion estrena una forma de calendario, la ventana tiene que aprender a decirla."""
        import re
        from waqaychay_app.controladores.panel import calendario_legible
        guion = (REPO / "bin" / "respaldar.sh").read_text(encoding="utf-8")
        guion = re.sub(r'\$\(ajuste \w+ (\S+) "\$RE_HORA"\)', r"\1", guion)      # la hora por omisión de cada ajuste
        vistos = re.findall(r'^CAL_[A-Z_]+="\$\{CAL_[A-Z_]+:-([^}]+)\}"$', guion, re.M)
        self.assertGreaterEqual(len(vistos), 4, vistos)
        for c in vistos:
            self.assertNotEqual(calendario_legible(c), c, f"«{c}» se enseña crudo")

    def test_el_estado_del_timer_se_dice_en_palabras(self):
        from waqaychay_app.controladores.panel import timer_legible
        from waqaychay_app.services import motor
        tmp = Path(tempfile.mkdtemp(prefix="waqaychay-redaccion-"))
        self.addCleanup(lambda: shutil.rmtree(tmp, ignore_errors=True))
        u = {x.orden: x for x in motor.leer_estado(motor_de_pega(tmp)).unidades}
        self.assertEqual(timer_legible(u["espejo"]), "en marcha")
        self.assertEqual(timer_legible(u["nube"]), "apagado")
        self.assertEqual(timer_legible(None), "sin unidad")
        from dataclasses import replace
        self.assertEqual(timer_legible(replace(u["espejo"], habilitada="disabled", activa="inactive")),
                         "deshabilitado")
        self.assertEqual(timer_legible(replace(u["espejo"], habilitada="masked", activa="inactive")),
                         "enmascarado")
        self.assertEqual(timer_legible(replace(u["espejo"], activa="inactive")), "habilitado, parado")
        self.assertEqual(timer_legible(replace(u["espejo"], instalada=False)), "sin instalar")


class Fusion(unittest.TestCase):
    """Una copia y su timer son una sola fila: el estado es el peor de los dos niveles que da el contrato.

    La ventana no decide si algo va bien —los niveles llegan en `datos`—; solo elige cuál de los dos enseñar, con
    la misma regla que `verificar`, que sale con el peor."""

    def fila(self, orden: str, caso: str = "al_dia", **unidad) -> dict:
        from waqaychay_app.controladores.panel import Panel
        from waqaychay_app.services import motor
        d = muestra.datos_de_muestra(caso, muestra.AHORA_DE_PRUEBA)
        for u in d["unidades"]:
            if u["orden"] == orden:
                u.update(unidad)
        tmp = Path(tempfile.mkdtemp(prefix="waqaychay-fusion-"))
        self.addCleanup(lambda: shutil.rmtree(tmp, ignore_errors=True))
        panel = Panel(None, None)
        panel._estado = motor.leer_estado(motor_de_pega(tmp, json.dumps(d)))
        self.panel = panel
        return panel._fila_copia(panel._copia(orden))

    def test_sello_al_dia_y_timer_en_marcha(self):
        f = self.fila("espejo")
        self.assertEqual((f["estado"], f["nivel"], f["alDia"]), ("al día", "positivo", True))
        self.assertEqual(f["porque"], "")

    def test_sello_al_dia_con_el_timer_deshabilitado_no_es_una_copia_al_dia(self):
        """El caso que dos vistas separadas escondían: nada avisaría hasta que el sello envejeciera."""
        f = self.fila("espejo", habilitada="disabled", activa="inactive", nivel="negativo", motivo="disabled/inactive")
        self.assertEqual((f["estado"], f["nivel"], f["alDia"]), ("timer deshabilitado", "negativo", False))
        self.assertEqual((f["nota"], f["porque"]), ("", ""))          # el estado ya lo dice: no se repite
        self.assertEqual(f["timer"], "deshabilitado")
        self.assertEqual(self.panel.nCopiasConProblema, 1)
        self.assertEqual(self.panel.indicadores[0]["nivel"], "negativo")

    def test_sello_vencido_y_timer_parado_nombra_la_causa(self):
        """A igual gravedad manda el timer: correr la copia a mano una vez no arregla que no vaya a dispararse."""
        f = self.fila("espejo", caso="rota")
        self.assertEqual((f["estado"], f["nivel"]), ("timer deshabilitado", "negativo"))
        self.assertTrue(f["porque"].startswith("sin rastro de que se saltara"))   # el del guion, tal cual
        self.assertEqual(self.panel.nCopiasConProblema, 1)          # cuenta una vez aunque fallen las dos cosas

    def test_sello_viejo_con_el_timer_bien_sigue_siendo_cosa_del_sello(self):
        f = self.fila("manifiesto", caso="normal")
        self.assertEqual((f["estado"], f["nivel"]), ("con aviso", "neutro"))
        self.assertTrue(f["porque"].startswith("systemd la saltó 3 veces"))
        self.assertEqual(f["nota"], "saltada 3 veces: el disco no estaba puesto")
        self.assertEqual(f["saltadasTexto"], "3 veces · el disco no estaba puesto")

    def test_sin_instalar_se_dice_sin_instalar(self):
        f = self.fila("espejo", instalada=False, nivel="negativo", motivo="no hay unidad instalada")
        self.assertEqual(f["estado"], "sin instalar")
        self.assertEqual(f["calendario"], "sin calendario")
        self.assertEqual(f["timer"], "sin instalar")

    def test_una_copia_sin_sello_no_dice_sello_sin_sello(self):
        f = self.fila("git", caso="vacia")
        self.assertEqual(f["sello"], "sin sello")
        self.assertEqual(f["accesible"].count("sello"), 1, f["accesible"])
        self.assertEqual(self.fila("espejo")["sello"], "sello hace 2 h")
        f = self.fila("git", caso="vacia")              # manda el sello (nunca corrió); la nota añade el timer
        self.assertEqual((f["estado"], f["nota"]), ("nunca corrió", "sin instalar"))

    def test_una_copia_apagada_no_hereda_el_nivel_de_su_timer(self):
        f = self.fila("nube")
        self.assertEqual((f["estado"], f["nivel"], f["proxima"]), ("apagada", "inactivo", "—"))

    def test_la_barra_se_llena_al_vencer_y_no_pasa_de_ahi(self):
        self.assertEqual(self.fila("espejo", caso="rota")["fraccion"], 1.0)      # 97 h frente a un plazo de 72
        f = self.fila("espejo")
        self.assertGreater(f["fraccion"], 0.0); self.assertLess(f["fraccion"], 0.5)

    def test_la_orden_sigue_a_la_vista(self):
        self.fila("espejo")
        p = self.panel
        p.elegirOrden("sqlite")
        self.assertEqual(p.orden, "sqlite")
        p.fijarVista("papelera"); self.assertEqual((p.orden, p.ordenElegida), ("espejo", "sqlite"))
        p.fijarVista("repos"); self.assertEqual(p.orden, "git")
        p.fijarVista("tareas"); self.assertEqual(p.vista, "repos")   # una vista que no existe no se acepta
        p.fijarVista("copias"); self.assertEqual(p.orden, "sqlite")
        p.elegirFila(99); self.assertEqual(p.ordenElegida, "sqlite")  # fuera de rango no hace nada
        p.elegirFila(0); self.assertEqual(p.ordenElegida, "espejo")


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
        for suyo in ("actualizar", "correr", "verificar", "copias", "papelera", "repos", "indicadores", "detalle"):
            self.assertTrue(hasattr(Panel, suyo), f"falta {suyo}")
        # «Tareas» dejó de ser una lista aparte: una copia y su timer son una sola fila (decisión W1)
        self.assertFalse(hasattr(Panel, "unidades"), "las unidades volvieron a ser un modelo aparte")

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
