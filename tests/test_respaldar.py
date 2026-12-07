"""meta/respaldos/tests/test_respaldar.py — respaldar.sh: --dry-run no escribe; un destino de solo lectura sale ≠ 0 y no
sella «hecho» (ola 1, M11; normativa 10.5, RQ-PRE-04).

Raíz temporal con `core/env.*` y `core/shell-lib`; el «SSD» es un directorio temporal (RESPALDAR_PRUEBA_MONTADO=1).

    python3 -m pytest -q meta/respaldos/tests
"""
from __future__ import annotations

import os
import shutil
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path

RESPALDAR = Path(__file__).resolve().parents[1] / "bin" / "respaldar.sh"


def _raiz_real() -> Path:
    """La raíz del workspace: el primer ancestro que tiene `core/env.sh`.

    Se busca en vez de contarse (antes: `RESPALDAR.parents[3]`), porque contar carpetas ata las pruebas a dónde viva
    el repo: al salir de `meta/respaldos` a `waqaychay/` la cuenta cambió y las cinco pruebas se rompieron.
    """
    for p in RESPALDAR.parents:
        if (p / "core" / "env.sh").is_file():
            return p
    raise RuntimeError(f"no se encontró core/env.sh subiendo desde {RESPALDAR}")


RAIZ_REAL = _raiz_real()
SUBCARPETAS = ("espejo", "papelera", "manifiestos", "git-bundles", "sqlite", "cliente", "registro")


def foto(raiz: Path) -> dict[str, tuple]:
    out = {}
    for d, dirs, files in os.walk(raiz):
        for n in dirs + files:
            p = Path(d) / n
            st = os.lstat(p)
            out[str(p.relative_to(raiz))] = (st.st_size if not p.is_dir() else 0, st.st_mtime_ns)
    return out


class Respaldar(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="respaldar-prueba-"))
        self.addCleanup(self.limpiar)
        # Desde el 2026-12-07 el espejo exige que todo origen cuelgue de $HOME (copia `espejo/home/<ruta relativa>`),
        # así que la raíz de la prueba va dentro del $HOME falso, como en la máquina real (~/Documents).
        self.raiz = self.tmp / "home" / "Documents"
        self.disco = self.tmp / "disco"
        (self.raiz / "core").mkdir(parents=True)
        for f in ("env.sh", "env.py"):
            shutil.copy2(RAIZ_REAL / "core" / f, self.raiz / "core" / f)
        shutil.copytree(RAIZ_REAL / "core" / "shell-lib", self.raiz / "core" / "shell-lib")
        (self.raiz / "meta" / "respaldos").mkdir(parents=True)
        shutil.copy2(RESPALDAR.parents[1] / "excluir-espejo.txt", self.raiz / "meta" / "respaldos" / "excluir-espejo.txt")
        (self.raiz / "nota.md").write_text("# nota\n", encoding="utf-8")
        (self.tmp / "home").mkdir(exist_ok=True)   # ya la creó self.raiz con parents=True
        self.disco.mkdir()
        self.sello = self.raiz / "meta" / "respaldos" / "registro" / "espejo.ultimo"

    def limpiar(self):
        for d, dirs, _ in os.walk(self.tmp):
            for n in dirs:
                os.chmod(Path(d) / n, stat.S_IRWXU)
        shutil.rmtree(self.tmp, ignore_errors=True)

    def correr(self, *args: str, montado: bool = True) -> subprocess.CompletedProcess:
        casa = self.tmp / "home"
        env = {"PATH": os.environ.get("PATH", "/usr/bin:/bin"), "HOME": str(casa),
               "DOCS_ROOT": str(self.raiz), "ARCHDISK_DIR": str(self.disco), "LANG": "C.UTF-8", "NO_COLOR": "1",
               # sin ~/.config/user-dirs.dirs, `xdg-user-dir` devuelve $HOME a secas: se fijan a mano para que la
               # prueba vea lo mismo que la máquina real (~/Music, ~/Templates, ~/Downloads) y no dependa de xdg-utils
               "MUSIC_DIR": str(casa / "Music"), "TEMPLATES_DIR": str(casa / "Templates"),
               "DESCARGAS_DIR": str(casa / "Downloads"),
               "RESPALDAR_PRUEBA_MONTADO": "1" if montado else "0"}
        return subprocess.run(["bash", str(RESPALDAR), *args], capture_output=True, text=True, env=env, timeout=120)

    def test_dry_run_no_escribe_nada(self):
        antes = foto(self.tmp)
        r = self.correr("--dry-run", "espejo")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(foto(self.tmp), antes)
        self.assertFalse(self.sello.exists())

    def test_espejo_sella_cuando_copia(self):
        r = self.correr("espejo")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertTrue((self.disco / "respaldos" / "espejo" / "home" / "Documents" / "nota.md").is_file())
        self.assertTrue(self.sello.is_file())

    def test_destino_de_solo_lectura_sale_distinto_de_0_y_no_sella(self):
        sede = self.disco / "respaldos"
        for s in SUBCARPETAS:
            (sede / s).mkdir(parents=True)
        os.chmod(sede / "espejo", stat.S_IRUSR | stat.S_IXUSR)            # 500: el SSD no acepta la copia
        r = self.correr("espejo")
        self.assertNotEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertFalse(self.sello.exists(), "un espejo fallido no puede registrarse como hecho")
        self.assertFalse((sede / "registro" / "espejo.ultimo").exists())

    def test_ssd_no_montado_no_copia_ni_sella(self):
        r = self.correr("espejo", montado=False)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertFalse((self.disco / "respaldos").exists())
        self.assertFalse(self.sello.exists())

    def test_argumento_desconocido_sale_1(self):
        self.assertEqual(self.correr("--no-existe").returncode, 1)


if __name__ == "__main__":
    unittest.main()
