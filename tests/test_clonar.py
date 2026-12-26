# tests/test_clonar.py — el clonador sobre un sistema de juguete: un espacio de usuario propio (unshare) donde este
# usuario es root de mentira, `/` es una carpeta temporal y el «SSD» un tmpfs. Nada de aquí toca el equipo. El arranque
# (particiones, GRUB, initramfs) no cabe en este ensayo: se prueba en una máquina virtual (README §Llevar el sistema).
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

CLONAR = Path(__file__).resolve().parents[1] / "bin" / "clonar.sh"
UNSHARE = ["unshare", "--user", "--map-root-user", "--map-auto", "--mount", "--pid", "--fork"]
PUEDE = shutil.which("unshare") and subprocess.run(UNSHARE + ["true"], capture_output=True).returncode == 0
USR = "home/ana/.config/systemd/user/timers.target.wants"
SIS = "etc/systemd/system/multi-user.target.wants"


@unittest.skipUnless(PUEDE, "este equipo no deja crear espacios de usuario")
class Clonar(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="clonar-", dir="/var/tmp"))
        self.addCleanup(lambda: subprocess.run(UNSHARE + ["rm", "-rf", str(self.tmp)], check=False))
        self.raiz = self.tmp / "vieja"
        for d in ("usr dev proc sys run tmp ssd mnt media boot/efi var/lib/docker/volumes/base var/tmp root nueva herramienta "
                  f"etc/ssh etc/alternatives {USR} {SIS}").split():
            (self.raiz / d).mkdir(parents=True)
        for n in ("bin", "sbin", "lib", "lib64"):
            (self.raiz / n).symlink_to(f"usr/{n}")
        self.pon("etc/fstab", "UUID=vieja / ext4 defaults 0 1\nUUID=efi /boot/efi vfat umask=0077 0 1\ntmpfs /tmp tmpfs defaults 0 0\n")
        self.pon("etc/passwd", "root:x:0:0:root:/root:/bin/bash\nana:x:1000:1000::/home/ana:/bin/bash\n")
        self.pon("etc/os-release", 'PRETTY_NAME="Linux de juguete"\nID=juguete\nVERSION_ID=1\n')
        self.pon("etc/hostname", "vieja\n"); self.pon("etc/machine-id", "aaaa\n")
        self.pon("etc/hosts", "127.0.0.1 localhost\n127.0.1.1 vieja\n")
        self.pon("etc/shadow", "ana:clave\n"); (self.raiz / "etc/shadow").chmod(0o600)
        self.pon("home/ana/carta.txt", "hola"); os.link(self.raiz / "home/ana/carta.txt", self.raiz / "home/ana/otra.txt")
        self.pon("var/lib/docker/volumes/base/datos", "base"); self.pon("swap.img", "x" * 10); self.pon("tmp/basura", "x")
        (self.raiz / USR / "copia.timer").symlink_to("/home/ana/.config/systemd/user/copia.timer")
        (self.raiz / SIS / "tailscaled.service").symlink_to("/usr/lib/systemd/system/tailscaled.service")
        (self.raiz / SIS / "red.service").symlink_to("/usr/lib/systemd/system/red.service")
        shutil.copy(CLONAR, self.raiz / "herramienta" / "clonar.sh")
        # findmnt diría «tmpfs»: aquí el SSD es de memoria. docker no existe dentro, y df mide la carpeta de verdad.
        falsos = self.raiz / "herramienta" / "falsos"; falsos.mkdir()
        self.pon("herramienta/falsos/findmnt", "#!/bin/sh\necho ${TIPO_SSD:-ext4}\n")
        self.pon("herramienta/falsos/df", "#!/bin/sh\necho x\ncase \"$2\" in /) echo d 9 ${USADO:-100} 9;; *) echo d 999999999 9 ${LIBRE:-99999999};; esac\n")
        self.pon("herramienta/falsos/docker", "#!/bin/sh\necho \"$@\" >> /ssd/docker.log\n[ \"$1\" = ps ] && echo c1\nexit 0\n")
        for f in falsos.iterdir():
            f.chmod(0o755)

    def pon(self, ruta, texto):
        f = self.raiz / ruta; f.parent.mkdir(parents=True, exist_ok=True); f.write_text(texto)

    def corre(self, dentro, ssd=True, **entorno):
        """`dentro` se ejecuta con bash en el sistema de juguete, como su root."""
        montar = 'mount --rbind /usr "$1/usr" && mount --rbind /dev "$1/dev" && mount --bind /etc/alternatives "$1/etc/alternatives" && mount -t proc proc "$1/proc" && mount -t tmpfs t "$1/run" && '
        if ssd:
            montar += 'mount -t tmpfs t "$1/ssd" && '
        env = {"PATH": "/herramienta/falsos:/usr/bin:/usr/sbin", "CLONAR_SISTEMA_DIR": "/ssd/sistema", "HOME": "/root", "LC_ALL": "C.UTF-8", **entorno}
        r = subprocess.run(UNSHARE + ["bash", "-c", f'PATH=/usr/bin:/usr/sbin; {montar} exec env -i "${{@:3}}" chroot "$1" /bin/bash -c "$2"', "_",
                                      str(self.raiz), "C=/herramienta/clonar.sh\n" + dentro] + [f"{k}={v}" for k, v in env.items()],
                           text=True, capture_output=True, timeout=60)
        r.todo = r.stdout + r.stderr
        return r

    def test_captura_entera_y_sin_lo_que_no_viaja(self):
        r = self.corre('$C capturar --aplicar || exit 9; I=/ssd/sistema/imagen/raiz; cd $I; stat -c %a /ssd/sistema/imagen; stat -c %a etc/shadow;'
                       'stat -c %h home/ana/carta.txt; ls usr dev proc run tmp ssd; ls swap.img; cat /ssd/sistema/captura.txt; ls /ssd/sistema; cat /ssd/docker.log')
        self.assertIn("700\n600\n2\n", r.stdout, r.todo)
        self.assertIn("cannot access 'swap.img'", r.stderr)
        self.assertNotIn("basura", r.stdout)
        self.assertIn("EQUIPO=", r.stdout)
        self.assertIn("clonar.sh", r.stdout)
        self.assertNotIn("EN-CURSO", r.stdout)
        self.assertLess(r.stdout.index("pause c1"), r.stdout.index("unpause c1"))

    def test_sin_aplicar_no_escribe(self):
        r = self.corre('$C capturar; ls -A /ssd')
        self.assertIn("[simulación]", r.stdout, r.todo)
        self.assertTrue(r.stdout.rstrip().endswith("--aplicar"), r.stdout)

    def test_se_niega_sin_ssd_sin_espacio_o_con_otras_particiones(self):
        self.assertIn("SSD no está conectado", self.corre("$C capturar --aplicar", ssd=False).stderr)
        self.assertIn("no guarda dueños", self.corre("$C capturar --aplicar", TIPO_SSD="exfat").stderr)
        self.assertIn("no cabe", self.corre("$C capturar --aplicar", USADO="100", LIBRE="50").stderr)
        self.pon("etc/fstab", "UUID=a / ext4 d 0 1\nUUID=b /home ext4 d 0 2\n")
        r = self.corre("$C capturar --aplicar; ls -A /ssd")
        self.assertIn("quedarían fuera: /home", r.stderr)
        self.assertEqual(r.stdout.strip(), "")

    def test_si_rsync_falla_queda_marcada_y_descongela(self):
        self.pon("herramienta/falsos/rsync", '#!/bin/sh\ncase "$*" in *--checksum*) exit 11;; esac\nexec /usr/bin/rsync "$@"\n')
        (self.raiz / "herramienta/falsos/rsync").chmod(0o755)
        r = self.corre("$C capturar --aplicar; echo rc=$?; ls /ssd/sistema; tail -1 /ssd/docker.log")
        self.assertIn("rc=2", r.stdout, r.todo)
        self.assertIn("EN-CURSO", r.stdout)
        self.assertIn("unpause c1", r.stdout)

    NUEVA = ('$C capturar --aplicar >/dev/null || exit 9; N=/nueva; mkdir -p $N/etc $N/home/bob $N/boot/efi; echo UUID=nueva / ext4 > $N/etc/fstab;'
             'echo nueva > $N/etc/hostname; echo bbbb > $N/etc/machine-id; echo zz > $N/boot/efi/windows; echo sw > $N/swap.img; echo f > $N/home/bob/foto;'
             'export CLONAR_BIBLIOTECA=1; source /ssd/sistema/clonar.sh; verter $N >/dev/null; cd $N;')

    def test_el_traslado_conserva_lo_de_la_nueva_y_trae_lo_demas(self):
        r = self.corre(self.NUEVA + 'cat etc/fstab etc/hostname etc/machine-id etc/hosts boot/efi/windows swap.img home/ana/carta.txt; ls home; stat -c %a etc/shadow')
        self.assertEqual(r.stdout.split("\n")[:3], ["UUID=nueva / ext4", "nueva", "bbbb"], r.todo)
        self.assertIn("127.0.1.1 nueva\nzz\nsw\nhola", r.stdout)
        self.assertTrue(r.stdout.endswith("ana\n600\n"), r.stdout)

    def test_lo_unico_queda_en_pausa_y_despierta(self):
        r = self.corre(self.NUEVA + f'ls {USR} {SIS}; find var/lib/waqaychay -type l')
        self.assertIn("red.service", r.stdout, r.todo)
        self.assertIn(f"en-pausa/{USR}/copia.timer", r.stdout)
        self.assertIn(f"en-pausa/{SIS}/tailscaled.service", r.stdout)
        r = self.corre(f'$C dormir --aplicar && ls /{USR} /{SIS} && echo -- && $C despertar && echo -- && $C despertar --aplicar && readlink /{USR}/copia.timer /{SIS}/tailscaled.service; ls /var/lib/waqaychay')
        antes, simulado, despues = r.stdout.split("--\n", 2) if r.stdout.count("--\n") == 2 else ("", "", r.todo)
        self.assertNotIn("copia.timer", antes.split("deshacerlo")[-1], r.todo)
        self.assertIn("[simulación]", simulado)
        self.assertIn("/usr/lib/systemd/system/tailscaled.service", despues)

    def test_un_menu_sin_nucleo_no_pasa_por_bueno(self):
        """update-grub sale 0 aunque no encuentre ningún núcleo: el traslado no puede decir «listo»."""
        r = self.corre("export CLONAR_BIBLIOTECA=1; mkdir -p /ssd/sistema /nueva/boot/grub /nueva/boot/efi/EFI/ubuntu; cp $C /ssd/sistema/; source /ssd/sistema/clonar.sh; set +e;"
                       "cd /nueva/boot; echo search U-1 > efi/EFI/ubuntu/grub.cfg; echo s > efi/EFI/ubuntu/shimx64.efi; echo 'search U-1' > grub/grub.cfg;"
                       "arranque_sano /nueva U-1; echo a=$?; printf '\tlinux\t/boot/vmlinuz-7 root=UUID=U-1 ro\n' >> grub/grub.cfg; arranque_sano /nueva U-1; echo b=$?;"
                       "echo k > vmlinuz-7; arranque_sano /nueva U-1; echo c=$?; echo i > initrd.img-7; arranque_sano /nueva U-1; echo d=$?; arranque_sano /nueva U-2; echo e=$?")
        self.assertEqual(r.stdout.split(), ["a=1", "b=1", "c=1", "d=0", "e=1"], r.todo)

    def test_la_lista_propia_manda(self):
        self.pon("datos/pausar-en-clon.txt", "# mía\nsistema red.service\n")
        r = self.corre("$C dormir", WAQAYCHAY_DATOS="/datos")
        self.assertIn("red.service", r.stdout, r.todo)
        self.assertNotIn("tailscaled", r.stdout)

    def test_trasplantar_se_niega_si_no_es_una_particion(self):
        r = self.corre("$C trasplantar /etc/fstab --aplicar")
        self.assertEqual(r.returncode, 1)
        self.assertIn("no es una partición", r.stderr)


if __name__ == "__main__":
    unittest.main()
