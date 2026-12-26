"""tests/test_programas.py — las copias de programas externos (programas.tsv) y `ajustar`.

Lo que importa probar: que la rotación solo borre copias con fecha y nunca las tres últimas, que un guion que no deja
copia nueva no selle, y que un ajuste simule sin --aplicar y se niegue donde no regiría.

    tests/run.sh
"""
from __future__ import annotations

import hashlib
import os
import shutil
import subprocess
from datetime import datetime, timedelta

from test_datos import RESPALDAR, Datos as _Base

GUION = """#!/usr/bin/env bash
set -eu
[ "${1:-}" = --simular ] && { echo "simulo y no escribo"; exit 0; }
d="$RESPALDOS_DIR/cliente/tienda/$(date +%F_%H%M)"
mkdir -p "$d"; echo datos > "$d/base.sql"; ( cd "$d" && sha256sum base.sql > SHA256SUMS )
"""


class Programas(_Base):
    def setUp(self):
        super().setUp()
        self.declarar()
        self.sede = self.disco / "respaldos"
        self.carpeta = self.sede / "cliente" / "tienda"
        self.guion(GUION)

    def declarar(self, guarda=6, estado="encendida", hora="03:00", destino="cliente/tienda"):
        self.datos.mkdir(parents=True, exist_ok=True)
        (self.datos / "programas.tsv").write_text(
            "# id\tunidad\torden\tdestino\tpatron\thora\tguarda\testado\tsimular\n"
            f"tienda\trespaldo-tienda\ttienda/respaldar.sh\t{destino}\t@\t{hora}\t{guarda}\t{estado}\t--simular\n"
            "foro\trespaldo-foro\tforo/copia.sh --callado\tcliente/foro\tforo_@.tar.gz\t02:00\t0\tapagada\t-\n",
            encoding="utf-8")

    def guion(self, cuerpo: str):
        p = self.raiz / "tienda" / "respaldar.sh"
        p.parent.mkdir(exist_ok=True)
        p.write_text(cuerpo, encoding="utf-8")
        p.chmod(0o755)

    def copia(self, dias: int, hora="0300") -> str:
        n = f"{(datetime.now() - timedelta(days=dias)):%Y-%m-%d}_{hora}"
        d = self.carpeta / n
        d.mkdir(parents=True)
        (d / "base.sql").write_text("x")
        (d / "SHA256SUMS").write_text(hashlib.sha256(b"x").hexdigest() + "  base.sql\n")
        return n

    def quedan(self) -> set[str]:
        return {p.name for p in self.carpeta.iterdir()}

    def sello(self):
        return self.reg / "tienda.ultimo"

    # --- la copia ---------------------------------------------------------------------------------
    def test_corre_el_guion_comprueba_y_sella(self):
        r = self.correr("programa", "tienda")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertTrue(self.sello().is_file())
        self.assertEqual(self.correr("comprobar", "tienda").returncode, 0)

    def test_simular_no_escribe_ni_sella(self):
        r = self.correr("--dry-run", "programa", "tienda")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("simulo y no escribo", r.stdout)
        self.assertFalse(self.carpeta.exists() or self.sello().exists())

    def test_sin_copia_nueva_no_hay_sello_aunque_el_guion_salga_bien(self):
        self.copia(1)
        self.guion("#!/usr/bin/env bash\nexit 0\n")
        self.assertEqual(self.correr("programa", "tienda").returncode, 2)
        self.assertFalse(self.sello().exists())

    def test_un_guion_que_falla_o_una_suma_que_no_cuadra_no_sellan(self):
        self.guion("#!/usr/bin/env bash\nexit 1\n")
        self.assertEqual(self.correr("programa", "tienda").returncode, 2)
        self.guion(GUION + 'echo otra > "$d/base.sql"\n')
        self.assertEqual(self.correr("programa", "tienda").returncode, 2)
        self.assertFalse(self.sello().exists())

    def test_sin_el_disco_falla_a_la_vista(self):
        self.guion("#!/usr/bin/env bash\nexit 0\n")
        self.assertEqual(self.correr("programa", "tienda", montado=False).returncode, 2)

    # --- la rotación ------------------------------------------------------------------------------
    def test_rota_por_dias_y_respeta_lo_guardado_a_mano(self):
        viejas = [self.copia(9), self.copia(7)]
        nuevas = {self.copia(d) for d in (6, 2, 1, 0)}
        for a_mano in ("antes-de-mudar", f"{datetime.now() - timedelta(days=40):%Y-%m-%d}_0300_etiqueta"):
            (self.carpeta / a_mano).mkdir()
            nuevas.add(a_mano)
        antes = self.quedan()
        self.assertEqual(self.correr("--dry-run", "rotar", "tienda").returncode, 0)
        self.assertEqual(self.quedan(), antes)
        r = self.correr("rotar", "tienda")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.quedan(), nuevas, viejas)

    def test_nunca_deja_menos_de_tres(self):
        todas = [self.copia(d) for d in (50, 40, 30, 20)]
        self.correr("rotar", "tienda")
        self.assertEqual(self.quedan(), set(todas[1:]))

    def test_no_sale_de_la_sede_ni_sigue_enlaces(self):
        fuera = self.tmp / "fuera"
        for d in (50, 40, 30, 20):
            (fuera / f"{datetime.now() - timedelta(days=d):%Y-%m-%d}_0300").mkdir(parents=True)
        self.declarar(destino="../../fuera")
        self.assertNotEqual(self.correr("rotar", "tienda").returncode, 0)
        self.declarar()
        self.carpeta.parent.mkdir(parents=True)
        self.carpeta.symlink_to(fuera)
        self.assertNotEqual(self.correr("rotar", "tienda").returncode, 0)
        self.assertEqual(len(list(fuera.iterdir())), 4)

    def test_lo_que_rota_su_guion_no_se_toca(self):
        d = self.sede / "cliente" / "foro"
        d.mkdir(parents=True)
        for dia in range(1, 7):
            (d / f"foro_2020-01-0{dia}_0200.tar.gz").write_text("x")
        self.assertEqual(self.correr("rotar", "foro").returncode, 0)
        self.assertEqual(len(list(d.iterdir())), 6)

    # --- ajustar ----------------------------------------------------------------------------------
    def ajustar(self, *a):
        return self.correr("ajustar", *a, extra={"SYSTEMD_UNIDADES_DIR": str(self.unidades_dir)})

    def tsv(self):
        return (self.datos / "programas.tsv").read_text(encoding="utf-8")

    def test_ajustar_simula_sin_aplicar_y_dice_que_se_iria(self):
        for d in (5, 4, 2, 1, 0):
            self.copia(d)
        antes = self.tsv()
        r = self.ajustar("tienda", "--guardar", "3")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(r.stdout.count("borraría"), 2, r.stdout)
        self.assertEqual(self.tsv(), antes)

    def test_ajustar_un_programa_cambia_su_linea_y_su_timer(self):
        r = self.ajustar("tienda", "--hora", "22:30", "--guardar", "9", "--aplicar")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("\t22:30\t9\tencendida\t", self.tsv())
        self.assertIn("foro\trespaldo-foro", self.tsv())
        self.assertIn("OnCalendar=*-*-* 22:30:00", (self.unidades_dir / "respaldo-tienda.timer").read_text())
        s = (self.unidades_dir / "respaldo-tienda.service").read_text()
        self.assertIn("respaldar.sh rotar tienda", s)
        self.assertNotIn("@", s.replace("@.", ""))

    def test_ajustar_una_copia_propia(self):
        r = self.ajustar("espejo", "--hora", "04:15", "--guardar", "20", "--aplicar")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        d = self.leer()
        self.assertEqual(d["sede"]["papelera_dias"], 20)
        self.assertEqual(next(a for a in d["ajustes"] if a["orden"] == "espejo")["hora"], "04:15")
        self.assertIn("04:15:00", (self.unidades_dir / "respaldo-documents.timer").read_text())

    def test_la_hora_de_integridad_es_una_para_las_tres(self):
        self.assertEqual(self.ajustar("git", "--hora", "07:00", "--aplicar").returncode, 0)
        for u in ("manifiesto", "git", "sqlite"):
            self.assertIn("07:00:00", (self.unidades_dir / f"integridad-{u}.timer").read_text())

    def test_valores_que_no_valen_se_rechazan(self):
        antes = self.tsv()
        for a in (["--hora", "25:00"], ["--hora", "3:00; rm"], ["--guardar", "0"], ["--guardar", "-1"], []):
            self.assertEqual(self.ajustar("tienda", *a, "--aplicar").returncode, 1, a)
        self.assertEqual(self.ajustar("foro", "--guardar", "5", "--aplicar").returncode, 1)
        self.assertEqual(self.ajustar("espejo", "--apagar", "--aplicar").returncode, 1)
        self.assertEqual(self.ajustar("nube", "--hora", "03:00", "--aplicar").returncode, 1)
        self.assertEqual(self.tsv(), antes)

    def test_un_ajuste_escrito_a_mano_no_se_ejecuta(self):
        testigo = self.tmp / "testigo"
        (self.datos / "ajustes.txt").write_text(f"PAPELERA_DIAS=$(touch {testigo})\nHORA_ESPEJO=99:99\n")
        self.assertEqual(self.leer()["sede"]["papelera_dias"], 30)
        self.assertFalse(testigo.exists())

    def test_con_otro_dueno_de_la_hora_se_niega_y_lo_dice(self):
        d = self.unidades_dir / "respaldo-tienda.timer.d"
        d.mkdir(parents=True)
        (d / "otro.conf").write_text("[Timer]\nOnCalendar=\nOnCalendar=*-*-* 01:00:00\n")
        self.assertEqual(self.ajustar("tienda", "--hora", "04:00", "--aplicar").returncode, 1)
        a = next(a for a in self.leer()["ajustes"] if a["orden"] == "tienda")
        self.assertTrue(a["otro_dueno"].endswith("otro.conf"))

    def test_apagar_y_encender(self):
        self.assertEqual(self.ajustar("tienda", "--apagar", "--aplicar").returncode, 0)
        c = next(c for c in self.leer()["copias"] if c["orden"] == "tienda")
        self.assertEqual((c["apagada"], c["nivel"]), (True, "inactivo"))
        self.assertEqual(self.ajustar("tienda", "--encender", "--aplicar").returncode, 0)
        self.assertIn("\tencendida\t", self.tsv().splitlines()[1])

    # --- el contrato y la instalación ---------------------------------------------------------------
    def test_datos_trae_las_copias_con_su_fecha_y_cual_se_va(self):
        self.copia(9)
        for d in (2, 1, 0):
            self.copia(d)
        (self.carpeta / "antes-de-mudar").mkdir()
        p = {x["id"]: x for x in self.leer()["programas"]}
        self.assertEqual([c["rota_ya"] for c in p["tienda"]["copias"]], [True, False, False, False])
        self.assertEqual([c["edad_dias"] for c in p["tienda"]["copias"]], [9, 2, 1, 0])
        self.assertEqual(p["tienda"]["sueltas"], 1)
        self.assertEqual(p["foro"]["guarda_dias"], 0)

    def test_sin_disco_y_con_una_linea_rota_sigue_contestando(self):
        with (self.datos / "programas.tsv").open("a") as f:
            f.write("mal\tx\n")
        self.assertEqual([p["id"] for p in self.leer(montado=False)["programas"]], ["tienda", "foro"])

    def test_desde_un_worktree_no_se_tocan_las_unidades_reales(self):
        copia = self.raiz / "copia"
        for d in ("bin", "systemd"):
            shutil.copytree(RESPALDAR.parents[1] / d, copia / d)
        (copia / ".git").write_text("gitdir: /otra\n")
        reales = self.tmp / "home" / ".config" / "systemd" / "user"
        r = subprocess.run(["bash", str(copia / "bin" / "respaldar.sh"), "instalar", "--aplicar"], text=True,
                           capture_output=True, timeout=60,
                           env={"PATH": os.environ["PATH"], "HOME": str(self.tmp / "home"), "NO_COLOR": "1",
                                "DOCS_ROOT": str(self.raiz), "ARCHDISK_DIR": str(self.disco)})
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertFalse(reales.exists())

    def test_instalar_guarda_la_unidad_que_habia(self):
        self.unidades_dir.mkdir()
        (self.unidades_dir / "respaldo-tienda.service").write_text("[Service]\nExecStart=/vieja\n")
        r = self.correr("instalar", "--aplicar", extra={"SYSTEMD_UNIDADES_DIR": str(self.unidades_dir)})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("/vieja", (self.datos / "unidades-anteriores" / "respaldo-tienda.service").read_text())
        self.assertTrue((self.unidades_dir / "respaldo-foro.timer").is_file())


# las pruebas heredadas del andamiaje ya corren en test_datos.py: aquí solo las propias
for _n in [n for n in dir(_Base) if n.startswith("test_")]:
    setattr(Programas, _n, None)
del _Base

if __name__ == "__main__":
    import unittest
    unittest.main()
