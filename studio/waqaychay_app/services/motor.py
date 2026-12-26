"""waqaychay_app/services/motor.py — la única puerta de la ventana al programa de terminal.

Por qué la ventana no calcula nada por su cuenta: el motor es Bash y no se puede importar, así que las dos
opciones honestas eran portar a Python el veredicto sobre si el respaldo corre —la cifra que esta
herramienta existe para no dejar en duda, y que `verificar` ya calcula— o darle al motor un contrato de
datos. Se eligió lo segundo (`bin/respaldar.sh datos`): **una implementación, dos presentaciones**. La
terminal y la ventana leen lo mismo y no pueden discrepar sobre si una copia está al día.

Esta es la excepción declarada al «los servicios portan, no envuelven» de la familia de los studios, y está
acotada: aquí no se interpreta la salida para humanos de nadie; se lee `datos`, que es JSON con versión, y
se lanzan subcomandos para escribir. Si a una vista le falta un dato, se amplía el JSON del guion; no se
vuelve a calcular nada aquí.
"""

from __future__ import annotations

import json
import shutil
import subprocess
from dataclasses import dataclass, field
from pathlib import Path

from waqaychay_app.rutas import PROGRAMA

# `datos` mide la papelera con `du` sobre el SSD externo: decenas de segundos en frío es normal, y una copia
# lanzada desde la ventana (el espejo entero) puede tardar mucho más, así que cada una lleva su propio límite.
TIEMPO_LIMITE = 900
VERSION_CONTRATO = 3         # «version» de `respaldar.sh datos`; si sube, esta ventana ya no lo entiende

#: Los subcomandos que escriben, por orden de sello. `verificar` y `datos` no están: solo leen.
ORDENES = ("espejo", "manifiesto", "git", "sqlite", "nube", "nube-check")


class MotorError(RuntimeError):
    """El programa no pudo dar los datos. Lleva el texto que escribió, para poder enseñarlo."""


@dataclass(frozen=True)
class Copia:
    """Un sello: qué copia está al día y cuál no, con los umbrales que vigila `verificar` y el doctor.

    `saltadas` es el dato que no se ve en ningún otro sitio: cuando una unidad no corre porque el SSD no
    estaba puesto, systemd la cuenta como `Result=success`. Una tarea saltada y una tarea correcta se ven
    idénticas en el sello y en el estado del servicio, y distinguirlas exige leer el diario.
    """

    orden: str
    unidad: str
    ultimo: str | None
    edad_horas: int | None
    aviso_horas: int
    vencido_horas: int
    nivel: str
    nunca: bool
    apagada: bool
    saltadas: int
    motivo_salto: str
    porque: str

    @property
    def al_dia(self) -> bool:
        return self.nivel == "positivo"

    @property
    def se_salto(self) -> bool:
        return self.saltadas > 0

    @property
    def se_puede_correr(self) -> bool:
        """Las dos de la nube están apagadas por decisión del autor: correrlas desde aquí no es asunto de
        la ventana (pide una cuenta de restic que no existe) y las presentaría como un fallo que no son."""
        return not self.apagada


@dataclass(frozen=True)
class Unidad:
    """Una de las seis unidades: qué hizo el timer y cuándo, y si va a volver a disparar."""

    nombre: str
    orden: str
    instalada: bool
    ejecutable: str
    calendario: str
    habilitada: str
    activa: str
    ultima: str | None
    proxima: str | None
    apagada: bool
    nivel: str
    motivo: str

    @property
    def corre(self) -> bool:
        return self.nivel == "positivo"


@dataclass(frozen=True)
class CarpetaPapelera:
    """Un día de la papelera del espejo: lo que `rsync --backup` apartó y cuándo lo rota `espejo`."""

    fecha: str
    bytes: int
    edad_dias: int
    rota_en_dias: int
    rota_ya: bool


@dataclass(frozen=True)
class CopiaGuardada:
    """Una copia de un programa externo, tal como está en el disco."""

    nombre: str
    fecha: str
    bytes: int
    edad_dias: int
    rota_ya: bool


@dataclass(frozen=True)
class Programa:
    """Un programa con su propio guion de copia. `guarda_dias` 0 es que la rota él mismo; `sueltas`, lo que hay en
    su carpeta guardado a mano, que la rotación no toca."""

    id: str
    carpeta: str
    guarda_dias: int
    minimo: int
    copias: tuple[CopiaGuardada, ...]
    total_bytes: int
    sueltas: int


@dataclass(frozen=True)
class Ajuste:
    """Lo que se puede cambiar de una copia. `otro_dueno` es el archivo de systemd que hoy manda en su lugar."""

    orden: str
    hora: str
    hora_compartida: bool
    guarda: int
    que_guarda: str
    rota: bool
    programa: bool
    otro_dueno: str


@dataclass(frozen=True)
class Sistema:
    """La copia del sistema operativo entero (bin/clonar.sh). `pausa`: lo que el traslado deja sin encender."""

    fecha: str | None
    edad_dias: int | None
    aviso_dias: int
    a_medias: bool
    equipo: str
    nombre: str
    bytes: int
    inventario: bool
    pausa: tuple[str, ...]


@dataclass(frozen=True)
class Repo:
    """Un repo de la lista del autor. Sin remoto, su única copia es el bundle del SSD."""

    id: str
    ruta: str
    remoto: bool
    estado: str
    bundles: int
    ultimo_bundle: str | None

    @property
    def sin_copia_remota(self) -> bool:
        return not self.remoto

    @property
    def desprotegido(self) -> bool:
        """Sin remoto y sin bundle: nada de este repo vive fuera de su propia carpeta."""
        return not self.remoto and self.bundles == 0


@dataclass(frozen=True)
class Estado:
    """La foto completa: lo que `verificar` cuenta en palabras, más la papelera y los repos."""

    generado: str
    montada: bool
    archdisk: str
    respaldos: str
    papelera_dias: int
    datos: str
    copias: tuple[Copia, ...] = field(default_factory=tuple)
    unidades: tuple[Unidad, ...] = field(default_factory=tuple)
    papelera: tuple[CarpetaPapelera, ...] = field(default_factory=tuple)
    papelera_bytes: int = 0
    repos: tuple[Repo, ...] = field(default_factory=tuple)
    repos_sin_remoto: int = 0
    repos_con_bundle: int = 0
    bundles_por_repo: int = 0
    lista_repos_presente: bool = False
    programas: tuple[Programa, ...] = field(default_factory=tuple)
    ajustes: tuple[Ajuste, ...] = field(default_factory=tuple)
    sistema: Sistema | None = None
    copia_fuera: bool = False
    nube_apagada: bool = False
    motivo_fuera: str = ""

    # --- lo que la ventana pregunta -----------------------------------------
    @property
    def copias_vivas(self) -> tuple[Copia, ...]:
        """Las que el autor espera que corran: las apagadas a propósito no cuentan como copias."""
        return tuple(c for c in self.copias if not c.apagada)

    @property
    def copias_con_problema(self) -> tuple[Copia, ...]:
        return tuple(c for c in self.copias_vivas if not c.al_dia)

    @property
    def copias_saltadas(self) -> tuple[Copia, ...]:
        return tuple(c for c in self.copias if c.se_salto)

    @property
    def unidades_con_problema(self) -> tuple[Unidad, ...]:
        return tuple(u for u in self.unidades if not u.apagada and not u.corre)

    @property
    def papelera_rota_ya(self) -> tuple[CarpetaPapelera, ...]:
        return tuple(c for c in self.papelera if c.rota_ya)

    @property
    def dias_para_rotar(self) -> int | None:
        """Cuántos días faltan para que la próxima corrida del espejo borre algo. None si no hay nada."""
        if not self.papelera:
            return None
        return min(max(c.rota_en_dias, 0) for c in self.papelera)

    @property
    def ids_programas(self) -> tuple[str, ...]:
        return tuple(p.id for p in self.programas)

    def ajuste(self, orden: str) -> Ajuste | None:
        return next((a for a in self.ajustes if a.orden == orden), None)

    @property
    def repos_desprotegidos(self) -> tuple[Repo, ...]:
        return tuple(r for r in self.repos if r.desprotegido)


def _correr(argumentos: list[str], programa: Path | None = None) -> subprocess.CompletedProcess:
    orden = ["bash", str(programa or PROGRAMA), *argumentos]
    try:
        return subprocess.run(orden, capture_output=True, text=True, timeout=TIEMPO_LIMITE)
    except FileNotFoundError as e:                       # sin bash no hay nada que hacer
        raise MotorError(f"no se pudo ejecutar {orden[0]}: {e}") from e
    except subprocess.TimeoutExpired as e:
        raise MotorError(f"«{' '.join(argumentos)}» tardó más de {TIEMPO_LIMITE} s y se canceló") from e


def leer_estado(programa: Path | None = None, progress_cb=None, cancel_cb=None, message_cb=None, **_) -> Estado:
    """Lee `respaldar.sh datos`. Lanza MotorError si el programa falla o si el contrato no es el esperado.

    Los `*_cb` los inyecta `gui_comun.tareas.funcion` al correr esto en un hilo; se usan los que tienen
    sentido aquí. No hay progreso real que informar —el recorrido lo hace el motor en Bash y no dice por
    dónde va—, así que se avisa del principio y se deja la barra indeterminada.
    """
    if message_cb:
        message_cb("info", "leyendo los sellos, los timers y la papelera con el motor de terminal…")
    r = _correr(["datos"], programa)
    if r.returncode != 0:
        raise MotorError((r.stderr or r.stdout or "").strip() or f"«datos» salió {r.returncode}")
    try:
        d = json.loads(r.stdout)
    except json.JSONDecodeError as e:
        raise MotorError(f"«datos» no devolvió JSON: {e}") from e
    if d.get("version") != VERSION_CONTRATO:
        raise MotorError(f"el programa habla la versión {d.get('version')} y esta ventana la {VERSION_CONTRATO}")
    sede, pap, repos, fuera = d["sede"], d["papelera"], d["repos"], d["fuera_de_casa"]
    return Estado(
        generado=d["generado"],
        montada=sede["montada"], archdisk=sede["archdisk"], respaldos=sede["respaldos"],
        papelera_dias=sede["papelera_dias"], datos=sede["datos"],
        copias=tuple(Copia(**c) for c in d["copias"]),
        unidades=tuple(Unidad(**u) for u in d["unidades"]),
        papelera=tuple(CarpetaPapelera(**c) for c in pap["carpetas"]),
        papelera_bytes=pap["total_bytes"],
        repos=tuple(Repo(**r) for r in repos["lista"]),
        repos_sin_remoto=repos["sin_remoto"], repos_con_bundle=repos["con_bundle"],
        bundles_por_repo=repos["bundles_por_repo"], lista_repos_presente=repos["lista_presente"],
        programas=tuple(Programa(**{**p, "copias": tuple(CopiaGuardada(**c) for c in p["copias"])})
                        for p in d["programas"]),
        ajustes=tuple(Ajuste(**a) for a in d["ajustes"]),
        sistema=Sistema(**{**d["sistema"], "pausa": tuple(d["sistema"]["pausa"])}),
        copia_fuera=fuera["hay"], nube_apagada=fuera["apagada"], motivo_fuera=fuera["motivo"],
    )


def orden_copia(orden: str, aplicar: bool = False, forzar: bool = False) -> list[str]:
    """Los argumentos de una copia. Sin `aplicar` simula, que es lo que debe pasar por omisión (regla 3).

    `forzar` salta la guarda de periodo: `manifiesto`, `git` y `sqlite` se saltan solas si su trabajo del
    periodo está hecho, y correrlas a mano desde la ventana sin `--forzar` no haría nada visible.
    """
    if orden not in ORDENES:
        raise MotorError(f"«{orden}» no es una copia de este programa: {', '.join(ORDENES)}")
    argumentos = [] if aplicar else ["--dry-run"]
    if forzar:
        argumentos.append("--forzar")
    return [*argumentos, orden]


def orden_programa(accion: str, programa: str, conocidos: tuple[str, ...], aplicar: bool = False) -> list[str]:
    """Correr («programa») o comprobar la copia de un programa externo. Solo los que declaró el guion."""
    if accion not in ("programa", "comprobar") or programa not in conocidos:
        raise MotorError(f"«{programa}» no es un programa con copia declarada")
    return [*([] if aplicar or accion == "comprobar" else ["--dry-run"]), accion, programa]


def orden_ajustar(orden: str, hora: str = "", guardar: int = 0, encendida: bool | None = None,
                  aplicar: bool = False) -> list[str]:
    """`ajustar`: solo viaja lo que cambia, y sin `aplicar` el guion dice qué haría. Qué valores valen lo decide él."""
    argumentos = ["ajustar", orden]
    if hora:
        argumentos += ["--hora", hora]
    if guardar:
        argumentos += ["--guardar", str(guardar)]
    if encendida is not None:
        argumentos.append("--encender" if encendida else "--apagar")
    return [*argumentos, *(["--aplicar"] if aplicar else [])]


def orden_verificar() -> list[str]:
    """`verificar` no escribe nunca: es la comprobación, y sale 2 si algún respaldo no está corriendo."""
    return ["verificar"]


def programa_clonar() -> Path:
    """El guion del sistema entero vive junto al motor."""
    return PROGRAMA.with_name("clonar.sh")


def orden_en_terminal() -> list[str]:
    """La copia del sistema, en una terminal aparte: pide la contraseña de administrador, y la ventana no la toca."""
    orden = ["sudo", "bash", str(programa_clonar()), "capturar", "--aplicar"]
    if konsole := shutil.which("konsole"):
        return [konsole, "--hold", "-e", *orden]
    if otra := shutil.which("x-terminal-emulator"):
        return [otra, "-e", *orden]
    raise MotorError("no encuentro una terminal; corra: " + " ".join(orden))
