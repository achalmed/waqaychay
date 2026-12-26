"""tests/test_datos.py — el contrato `respaldar.sh datos`: JSON válido y versionado, de solo lectura, y con
respuesta aunque falte todo (sin SSD, sin sellos, sin unidades y sin listas del autor).

Este contrato existe para que la ventana no vuelva a calcular si una copia está al día: lo decide el guion,
en las mismas funciones que usa `verificar`. Lo que se prueba aquí es que lo dice bien y que no escribe.

    tests/run.sh
"""
from __future__ import annotations

import json
import os
import shutil
import stat
import subprocess
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

RESPALDAR = Path(__file__).resolve().parents[1] / "bin" / "respaldar.sh"
UNIDADES = (("respaldo-documents", "espejo"), ("integridad-manifiesto", "manifiesto"),
            ("integridad-git", "git"), ("integridad-sqlite", "sqlite"),
            ("respaldo-nube", "nube"), ("respaldo-nube-check", "nube-check"))


def _raiz_real() -> Path:
    """La raíz del workspace: el primer ancestro que tiene `core/env.sh` (se busca, no se cuenta)."""
    for p in RESPALDAR.parents:
        if (p / "core" / "env.sh").is_file():
            return p
    raise RuntimeError(f"no se encontró core/env.sh subiendo desde {RESPALDAR}")


RAIZ_REAL = _raiz_real()


class Datos(unittest.TestCase):
    """Un árbol de mentira: ningún dato del autor y ninguna consulta a la máquina real."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="waqaychay-datos-"))
        self.addCleanup(self.limpiar)
        self.raiz = self.tmp / "home" / "Documents"
        self.disco = self.tmp / "disco"
        (self.raiz / "core").mkdir(parents=True)
        for f in ("env.sh", "env.py"):
            shutil.copy2(RAIZ_REAL / "core" / f, self.raiz / "core" / f)
        shutil.copytree(RAIZ_REAL / "core" / "shell-lib", self.raiz / "core" / "shell-lib")
        self.disco.mkdir()
        self.datos = self.tmp / "home" / ".local" / "share" / "waqaychay"
        self.reg = self.datos / "registro"
        self.unidades_dir = self.tmp / "systemd"

    def limpiar(self):
        for d, dirs, _ in os.walk(self.tmp):
            for n in dirs:
                os.chmod(Path(d) / n, stat.S_IRWXU)
        shutil.rmtree(self.tmp, ignore_errors=True)

    # --- armazón ----------------------------------------------------------------------------------
    def correr(self, *args: str, montado: bool = True, extra: dict | None = None) -> subprocess.CompletedProcess:
        casa = self.tmp / "home"
        env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": str(casa),
               "DOCS_ROOT": str(self.raiz), "ARCHDISK_DIR": str(self.disco), "LANG": "C.UTF-8", "NO_COLOR": "1",
               "MUSIC_DIR": str(casa / "Music"), "TEMPLATES_DIR": str(casa / "Templates"),
               "DESCARGAS_DIR": str(casa / "Downloads"),
               "SYSTEMD_USUARIO_DIR": str(self.unidades_dir),
               "RESPALDAR_PRUEBA_MONTADO": "1" if montado else "0"}
        env.update(extra or {})
        return subprocess.run(["bash", str(RESPALDAR), *args], capture_output=True, text=True, env=env, timeout=120)

    def leer(self, **kw) -> dict:
        r = self.correr("datos", **kw)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        try:
            return json.loads(r.stdout)
        except json.JSONDecodeError as e:   # pragma: no cover — el fallo se lee mejor con la salida entera
            self.fail(f"«datos» no devolvió JSON ({e}).\n--- stdout ---\n{r.stdout}\n--- stderr ---\n{r.stderr}")

    def sellar(self, orden: str, horas: int = 0) -> None:
        self.reg.mkdir(parents=True, exist_ok=True)
        t = datetime.now(timezone.utc) - timedelta(hours=horas)
        (self.reg / f"{orden}.ultimo").write_text(t.strftime("%Y-%m-%dT%H:%M:%SZ") + "\n", encoding="utf-8")

    def instalar_unidades(self, exe: str | None = None) -> None:
        self.unidades_dir.mkdir(exist_ok=True)
        for nombre, orden in UNIDADES:
            (self.unidades_dir / f"{nombre}.service").write_text(
                f"[Service]\nType=oneshot\nExecStart={exe or RESPALDAR} {orden}\n", encoding="utf-8")
            (self.unidades_dir / f"{nombre}.timer").write_text(
                "[Timer]\nOnCalendar=*-*-* 06:00:00\n", encoding="utf-8")

    # --- el contrato ------------------------------------------------------------------------------
    def test_json_valido_y_versionado(self):
        """Si el contrato cambia de forma, la ventana tiene que poder negarse: por eso lleva versión."""
        d = self.leer()
        self.assertEqual(d["version"], 3)
        self.assertEqual(set(d), {"version", "generado", "sede", "copias", "unidades",
                                  "papelera", "repos", "programas", "ajustes", "sistema", "fuera_de_casa"})

    def test_la_copia_del_sistema_se_cuenta(self):
        """Nunca, hecha y a medias: las tres cosas que la vista «Sistema» tiene que saber decir."""
        self.assertIsNone(self.leer()["sistema"]["fecha"])
        s = self.disco / "respaldos" / "sistema"; s.mkdir(parents=True)
        (s / "captura.txt").write_text("FECHA=2026-12-01T10:00:00-05:00\nEQUIPO=taller\nSISTEMA=Linux de juguete\nKB=2048\n")
        y = self.leer()["sistema"]
        self.assertEqual((y["equipo"], y["bytes"], y["a_medias"]), ("taller", 2048 * 1024, False))
        self.assertGreaterEqual(y["edad_dias"], 0)
        (s / "EN-CURSO").touch()
        self.assertTrue(self.leer()["sistema"]["a_medias"])

    def test_sale_0_y_da_json_aunque_no_haya_nada(self):
        """Sin SSD, sin sellos, sin unidades y sin listas: un dato que falta no es un error de `datos`.

        Importa de verdad: el fallo que esta ventana existe para hacer visible ocurre precisamente cuando
        el disco no está puesto, así que `datos` tiene que contestar justo en ese caso.
        """
        d = self.leer(montado=False)
        self.assertFalse(d["sede"]["montada"])
        self.assertEqual(d["papelera"]["carpetas"], [])
        self.assertFalse(d["repos"]["lista_presente"])
        self.assertEqual(len(d["copias"]), 6)
        self.assertEqual(len(d["unidades"]), 6)

    def test_la_salida_estandar_es_solo_json(self):
        """El logger avisa de cosas (el SSD sin montar, por ejemplo): si cayeran en stdout, nadie podría
        analizar el JSON. Van a stderr desde antes de la primera línea."""
        r = self.correr("datos", montado=False)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertTrue(r.stdout.startswith("{"), r.stdout[:200])
        json.loads(r.stdout)

    def test_no_crea_la_sede_ni_sella(self):
        """`datos` solo lee. Si creara las carpetas del SSD o sellara, mirar el estado lo cambiaría."""
        antes = sorted(p.name for p in self.disco.iterdir())
        self.leer()
        self.assertEqual(sorted(p.name for p in self.disco.iterdir()), antes)
        self.assertFalse(self.reg.exists(), "«datos» escribió en el registro")

    # --- los sellos: qué copia está al día --------------------------------------------------------
    def test_un_sello_fresco_es_positivo_y_uno_vencido_negativo(self):
        self.sellar("espejo", horas=1)          # umbral de espejo: aviso 24 h, vencido 72 h
        self.sellar("git", horas=2000)          # umbral de git: aviso 840 h, vencido 1680 h
        copias = {c["orden"]: c for c in self.leer()["copias"]}
        self.assertEqual(copias["espejo"]["nivel"], "positivo")
        self.assertEqual(copias["espejo"]["edad_horas"], 1)
        self.assertEqual(copias["git"]["nivel"], "negativo")
        self.assertFalse(copias["git"]["nunca"])

    def test_un_sello_en_la_franja_de_aviso_es_neutro(self):
        """Entre el aviso y el vencimiento no es «bien» ni «roto»: es «mírelo», y se dice aparte."""
        self.sellar("espejo", horas=40)         # 24 ≤ 40 < 72
        copias = {c["orden"]: c for c in self.leer()["copias"]}
        self.assertEqual(copias["espejo"]["nivel"], "neutro")

    def test_un_sello_que_nunca_existio_es_fallo_salvo_que_este_apagado(self):
        """La diferencia entre «el autor lo apagó» y «dejó de correr» no se puede perder: la decide
        APAGADAS, no una lista de nombres escrita en el código de la verificación."""
        copias = {c["orden"]: c for c in self.leer()["copias"]}
        self.assertEqual(copias["espejo"]["nivel"], "negativo")     # nunca corrió y nadie lo apagó
        self.assertTrue(copias["espejo"]["nunca"])
        self.assertEqual(copias["nube"]["nivel"], "inactivo")       # apagada a propósito
        self.assertTrue(copias["nube"]["apagada"])
        self.assertIsNone(copias["nube"]["edad_horas"])

    def test_sin_apagadas_la_nube_sin_sello_es_fallo(self):
        """APAGADAS es una decisión parametrizable: si el autor enciende la nube, no tenerla es un fallo."""
        copias = {c["orden"]: c for c in self.leer(extra={"APAGADAS": ""})["copias"]}
        self.assertEqual(copias["nube"]["nivel"], "negativo")
        self.assertFalse(copias["nube"]["apagada"])

    # --- las unidades: qué hizo cada timer --------------------------------------------------------
    def test_una_unidad_sin_instalar_se_distingue_de_una_rota(self):
        """No instalada (neutro) y apuntando a un ejecutable que no existe (negativo) son cosas
        distintas: la primera nunca se puso, la segunda se rompió y nadie se enteró."""
        sin = {u["nombre"]: u for u in self.leer()["unidades"]}
        self.assertEqual(sin["respaldo-documents"]["nivel"], "neutro")
        self.assertFalse(sin["respaldo-documents"]["instalada"])

        self.instalar_unidades(exe=str(self.tmp / "no-existe" / "respaldar.sh"))
        rota = {u["nombre"]: u for u in self.leer()["unidades"]}
        self.assertEqual(rota["respaldo-documents"]["nivel"], "negativo")
        self.assertTrue(rota["respaldo-documents"]["instalada"])
        self.assertIn("no existe", rota["respaldo-documents"]["motivo"])

    def test_las_apagadas_salen_apagadas_y_no_como_fallo(self):
        self.instalar_unidades()
        unidades = {u["nombre"]: u for u in self.leer()["unidades"]}
        for n in ("respaldo-nube", "respaldo-nube-check"):
            self.assertTrue(unidades[n]["apagada"], n)
            self.assertNotEqual(unidades[n]["nivel"], "negativo", n)

    def test_el_calendario_sale_de_la_plantilla_instalada(self):
        self.instalar_unidades()
        unidades = {u["nombre"]: u for u in self.leer()["unidades"]}
        self.assertEqual(unidades["integridad-git"]["calendario"], "*-*-* 06:00:00")

    # --- la papelera -------------------------------------------------------------------------------
    def _papelera(self, *dias_atras: int) -> None:
        for d in dias_atras:
            f = (datetime.now() - timedelta(days=d)).strftime("%Y-%m-%d")
            carpeta = self.disco / "respaldos" / "papelera" / f
            carpeta.mkdir(parents=True, exist_ok=True)
            (carpeta / "algo.txt").write_text("x" * 100, encoding="utf-8")

    def test_la_papelera_se_mide_y_se_ordena_por_fecha(self):
        self._papelera(1, 5, 20)
        p = self.leer()["papelera"]
        self.assertEqual(p["dias"], 30)
        self.assertEqual(p["carpetas_n"], 3)
        self.assertGreater(p["total_bytes"], 0)
        self.assertEqual([c["fecha"] for c in p["carpetas"]], sorted(c["fecha"] for c in p["carpetas"]))

    def test_la_carpeta_de_exactamente_30_dias_rota_manana_no_hoy(self):
        """`espejo` borra la carpeta ESTRICTAMENTE anterior al corte, así que la de hace 30 días sobrevive
        la corrida de hoy. Decir «rota en 0 días» de algo que hoy no se borra es una cifra que miente."""
        self._papelera(30, 31)
        porf = {c["edad_dias"]: c for c in self.leer()["papelera"]["carpetas"]}
        self.assertFalse(porf[30]["rota_ya"])
        self.assertEqual(porf[30]["rota_en_dias"], 1)
        self.assertTrue(porf[31]["rota_ya"])
        self.assertEqual(porf[31]["rota_en_dias"], 0)

    def test_la_lista_de_claves_de_la_papelera_no_se_pisa(self):
        """La lista y el recuento no pueden llamarse igual: un analizador se queda con el último y la
        lista desaparece sin ruido. Pasó mientras se escribía este contrato."""
        self._papelera(2)
        p = self.leer()["papelera"]
        self.assertIsInstance(p["carpetas"], list)
        self.assertIsInstance(p["carpetas_n"], int)

    # --- los repos ---------------------------------------------------------------------------------
    def test_los_repos_sin_remoto_se_cuentan_y_llevan_sus_bundles(self):
        """Los repos sin remoto son los que `git` empaqueta: el bundle del SSD es su única otra copia."""
        self.datos.mkdir(parents=True, exist_ok=True)
        (self.datos / "repos.txt").write_text(
            "# id\truta\tremoto\n"
            "conremoto\tconremoto\tsi\n"
            "sinremoto\tsinremoto\tno\n"
            "sinnada\tsinnada\tno\n", encoding="utf-8")
        bundles = self.disco / "respaldos" / "git-bundles"
        bundles.mkdir(parents=True)
        for mes in ("2026-11", "2026-12"):
            (bundles / f"sinremoto-{mes}.bundle").write_bytes(b"x")
        r = self.leer()["repos"]
        self.assertTrue(r["lista_presente"])
        self.assertEqual(r["total"], 3)
        self.assertEqual(r["sin_remoto"], 2)
        self.assertEqual(r["con_bundle"], 1)
        porid = {x["id"]: x for x in r["lista"]}
        self.assertTrue(porid["conremoto"]["remoto"])
        self.assertEqual(porid["sinremoto"]["bundles"], 2)
        self.assertEqual(porid["sinremoto"]["ultimo_bundle"], "2026-12")
        self.assertEqual(porid["sinnada"]["bundles"], 0)
        self.assertIsNone(porid["sinnada"]["ultimo_bundle"])

    def test_los_comentarios_de_la_lista_de_repos_no_son_repos(self):
        self.datos.mkdir(parents=True, exist_ok=True)
        (self.datos / "repos.txt").write_text("# comentario\n\nuno\tuno\tsi\n", encoding="utf-8")
        self.assertEqual(self.leer()["repos"]["total"], 1)

    # --- fuera de casa -----------------------------------------------------------------------------
    def test_sin_sello_de_nube_no_hay_copia_fuera_de_casa(self):
        """El aviso que la ventana tiene que repetir: las dos copias que existen viven en la misma casa.
        Es un riesgo aceptado por el autor, así que se dice con su motivo y no como fallo."""
        f = self.leer()["fuera_de_casa"]
        self.assertFalse(f["hay"])
        self.assertTrue(f["apagada"])
        self.assertTrue(f["motivo"])

    def test_con_sello_de_nube_si_la_hay(self):
        self.sellar("nube", horas=10)
        self.assertTrue(self.leer()["fuera_de_casa"]["hay"])

    # --- el texto que escapa ------------------------------------------------------------------------
    def test_una_ruta_con_comillas_no_rompe_el_json(self):
        """Sin jq ni python, el JSON se escribe a mano: una ruta rara tiene que escaparse, no romperlo."""
        self.datos.mkdir(parents=True, exist_ok=True)
        (self.datos / "repos.txt").write_text('raro\tcon "comillas" y \\barra\tno\n', encoding="utf-8")
        porid = {x["id"]: x for x in self.leer()["repos"]["lista"]}
        self.assertEqual(porid["raro"]["ruta"], 'con "comillas" y \\barra')


class VerificarSigueIgual(unittest.TestCase):
    """`datos` salió de refactorizar `verificar`: el veredicto se calcula una vez y las dos lo leen.

    Estas pruebas son la red de ese refactor: lo que no puede cambiar es que `verificar` cace la unidad
    rota y salga 2, porque un respaldo que deja de correr sin avisar es el peor fallo de este repo.
    """

    setUp = Datos.setUp
    limpiar = Datos.limpiar
    correr = Datos.correr
    sellar = Datos.sellar
    instalar_unidades = Datos.instalar_unidades

    def test_verificar_y_datos_coinciden_en_la_unidad_rota(self):
        self.instalar_unidades(exe=str(self.tmp / "no-existe" / "respaldar.sh"))
        for n in ("espejo", "manifiesto", "git", "sqlite"):
            self.sellar(n, horas=1)
        r = self.correr("verificar")
        self.assertEqual(r.returncode, 2, r.stdout + r.stderr)
        self.assertIn("NO está corriendo", r.stdout + r.stderr)
        d = json.loads(self.correr("datos").stdout)
        rotas = [u["nombre"] for u in d["unidades"] if u["nivel"] == "negativo"]
        self.assertIn("respaldo-documents", rotas)

    def test_verificar_y_datos_coinciden_en_la_maquina_sana(self):
        self.instalar_unidades()
        for n in ("espejo", "manifiesto", "git", "sqlite"):
            self.sellar(n, horas=1)
        r = self.correr("verificar")
        self.assertIn(r.returncode, (0, 1), r.stdout + r.stderr)
        self.assertNotIn("NO está corriendo", r.stdout + r.stderr)
        d = json.loads(self.correr("datos").stdout)
        self.assertEqual([c["nivel"] for c in d["copias"] if not c["apagada"]], ["positivo"] * 4)


if __name__ == "__main__":
    unittest.main()
