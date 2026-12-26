"""tests/test_muestra.py — la muestra: que hable el contrato de verdad y que no pueda tocar nada.

La muestra es lo que se captura y lo que se enseña; si se aparta del contrato de `respaldar.sh datos`, las capturas
mienten. Y el motor de pega es lo que corre cuando alguien pulsa «Correr» sobre la muestra: no puede copiar nada.

    tests/run.sh
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
STUDIO = REPO / "studio"
sys.path.insert(0, str(STUDIO))

import muestra  # noqa: E402


def carpeta_de_prueba(prefijo: str) -> Path:
    """Los temporales van a la caché del usuario, no a /tmp, que comparten otras sesiones."""
    base = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "pytest" / "waqaychay"
    base.mkdir(parents=True, exist_ok=True)
    return Path(tempfile.mkdtemp(prefix=prefijo, dir=base))


class Contrato(unittest.TestCase):
    def test_cada_caso_lo_lee_el_motor_de_la_ventana(self):
        """Los cinco casos pasan por `leer_estado`: mismas claves y misma versión que el guion de verdad."""
        from waqaychay_app.services import motor
        for caso in muestra.CASOS:
            tmp = carpeta_de_prueba("muestra-")
            self.addCleanup(lambda t=tmp: shutil.rmtree(t, ignore_errors=True))
            e = motor.leer_estado(muestra.motor_de_pega(tmp, caso=caso, ahora=muestra.AHORA_DE_PRUEBA))
            self.assertEqual(len(e.copias), 8, caso)
            self.assertEqual([u.orden for u in e.unidades], [*motor.ORDENES, *e.ids_programas], caso)

    def test_las_claves_son_las_que_imprime_el_guion(self):
        """Cada clave de una copia y de una unidad de la muestra está en el `printf` de `respaldar.sh`."""
        guion = (REPO / "bin" / "respaldar.sh").read_text(encoding="utf-8")
        d = muestra.datos_de_muestra("normal", muestra.AHORA_DE_PRUEBA)
        for grupo in ("copias", "unidades"):
            for clave in d[grupo][0]:
                self.assertIn(f'"{clave}":%s', guion, f"{grupo}: «{clave}» no sale del guion")
        for clave in {**d["programas"][0], **d["programas"][0]["copias"][0], **d["ajustes"][0], **d["sistema"]}:
            self.assertIn(f'"{clave}":', guion, f"«{clave}» no sale del guion")
        self.assertEqual(d["version"], int(re.search(r"^DATOS_VERSION=(\d+)", guion, re.M).group(1)))

    def test_la_muestra_no_nombra_nada_del_autor(self):
        """Ni una carpeta de inicio, ni un repo, ni un cliente: todo lo que sale en una captura es inventado."""
        for caso in muestra.CASOS:
            texto = json.dumps(muestra.datos_de_muestra(caso, muestra.AHORA_DE_PRUEBA))
            for prohibido in ("/home/", "Documents", "despacho", str(Path.home())):
                self.assertNotIn(prohibido, texto, f"{caso}: la muestra lleva «{prohibido}»")

    def test_las_fechas_siguen_al_reloj(self):
        """Sin instante fijo, la próxima corrida queda en el futuro: la captura dice «en 3 h», no una fecha vieja."""
        from datetime import datetime, timezone
        d = muestra.datos_de_muestra("normal")
        ahora = datetime.now(timezone.utc)
        proxima = datetime.fromisoformat(d["unidades"][0]["proxima"].replace("Z", "+00:00"))
        self.assertGreater(proxima, ahora)

    def test_un_caso_que_no_existe_se_rechaza(self):
        with self.assertRaises(ValueError):
            muestra.datos_de_muestra("inventado")


class MotorDePega(unittest.TestCase):
    def setUp(self):
        self.tmp = carpeta_de_prueba("pega-")
        self.addCleanup(lambda: shutil.rmtree(self.tmp, ignore_errors=True))

    def correr(self, *argumentos: str, caso: str = "normal") -> subprocess.CompletedProcess:
        pega = muestra.motor_de_pega(self.tmp, caso=caso, ahora=muestra.AHORA_DE_PRUEBA)
        return subprocess.run(["bash", str(pega), *argumentos], capture_output=True, text=True, timeout=30)

    def test_verificar_sale_como_el_de_verdad(self):
        """1 con el aviso de siempre (no hay copia fuera), 2 si algo no corre: los mismos tres códigos."""
        self.assertEqual(self.correr("verificar", caso="al_dia").returncode, 1)
        self.assertEqual(self.correr("verificar", caso="normal").returncode, 1)
        self.assertEqual(self.correr("verificar", caso="rota").returncode, 2)

    def test_una_copia_pedida_no_copia_nada(self):
        """El guion de pega no nombra ningún programa que escriba: solo `cat`, `echo` y `printf`."""
        r = self.correr("--forzar", "espejo")
        self.assertEqual(r.returncode, 0)
        self.assertIn("no copia nada", r.stdout)
        fuente = (self.tmp / "respaldar.sh").read_text(encoding="utf-8")
        # se mira lo que EJECUTA (el principio de cada línea), no lo que nombran los datos que imprime
        ejecuta = re.findall(r"^\s*(rsync|restic|rm|cp|mv|dd|systemctl|git|sudo)\b", fuente, re.M)
        self.assertEqual(ejecuta, [], f"el motor de pega ejecuta {ejecuta}")

    def test_anota_lo_que_se_le_pidio(self):
        self.correr("--dry-run", "--forzar", "manifiesto")
        self.assertEqual((self.tmp / "llamadas.txt").read_text(encoding="utf-8").strip(), "--dry-run --forzar manifiesto")


if __name__ == "__main__":
    unittest.main()
