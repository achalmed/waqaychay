"""studio/muestra.py — los datos de muestra de la ventana: un estado inventado y un motor de pega que lo imprime.

Por qué existe: la ventana de verdad enseña las rutas del autor, sus repos y los nombres de su papelera, y nada de
eso entra en una captura ni en una prueba (regla 8 del espacio de trabajo; el repo es público). Aquí todo es
inventado: una sede en `/run/media/muestra`, repos con nombres de cuaderno y fechas calculadas desde «ahora», para que
la ventana de muestra diga «hace 2 h» y «próxima: mañana» igual que la de verdad.

    /usr/bin/python3 studio/main.py --muestra            # la ventana sobre la muestra, sin tocar nada real
    /usr/bin/python3 studio/capturar.py salida.png       # las capturas (siempre sobre la muestra)

`motor_de_pega(carpeta)` escribe un `respaldar.sh` falso que contesta a `datos`, a `verificar` y a una copia simulada
con texto fijo: ni copia, ni borra, ni sella, ni habla con systemd. Lo usan el capturador y las pruebas.

Los casos (`CASOS`) cubren lo que la ventana tiene que saber decir: lo de todos los días con un problema («normal»),
todo en orden («al_dia»), el disco sin poner («sin_disco»), la primera vez («vacia») y un respaldo roto («rota»).
"""

from __future__ import annotations

import json
from datetime import datetime, timedelta, timezone
from pathlib import Path

CASOS = ("normal", "al_dia", "sin_disco", "vacia", "rota")

#: El instante de las pruebas: fijo, para que lo que se redacta no dependa del día en que corren.
AHORA_DE_PRUEBA = datetime(2026, 12, 7, 11, 0, 0, tzinfo=timezone.utc)

_SEDE = "/run/media/muestra/disco"

# orden, unidad, aviso (h), vencido (h), calendario: los mismos umbrales y calendarios que declara el guion
_COPIAS = (
    ("espejo", "respaldo-documents", 24, 72, "*-*-* 05:00:00"),
    ("manifiesto", "integridad-manifiesto", 840, 1680, "*-*-* 06:00:00"),
    ("git", "integridad-git", 192, 384, "*-*-* 06:00:00"),
    ("sqlite", "integridad-sqlite", 192, 384, "*-*-* 06:00:00"),
    ("nube", "respaldo-nube", 192, 384, "Sun *-*-* 06:00:00"),
    ("nube-check", "respaldo-nube-check", 840, 1680, "*-*-03 06:00:00"),
    ("tienda", "respaldo-tienda", 30, 72, "*-*-* 03:00:00"),
    ("foro", "respaldo-foro", 30, 72, "*-*-* 02:00:00"),
)
# las copias de programas externos (programas.tsv): una en marcha y otra apagada
_PROGRAMAS = ("tienda", "foro")
_APAGADAS = ("nube", "nube-check", "foro")
_HORAS = {"espejo": 5, "tienda": 3, "foro": 2}

# edad del sello en horas, por caso; None = nunca corrió
_EDADES = {
    "normal": {"espejo": 2, "manifiesto": 860, "git": 29, "sqlite": 53, "tienda": 4},
    "al_dia": {"espejo": 2, "manifiesto": 125, "git": 29, "sqlite": 53, "tienda": 4},
    "sin_disco": {"espejo": 30, "manifiesto": 300, "git": 150, "sqlite": 150, "tienda": 28},
    "vacia": {},
    "rota": {"espejo": 97, "manifiesto": 125, "git": 29, "sqlite": 53, "tienda": 4},
}


def _iso(t: datetime) -> str:
    return t.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def _proxima(ahora: datetime, hora: int) -> datetime:
    """La siguiente vez que dan las `hora` en punto (hora local de quien mira, como la da systemd)."""
    local = ahora.astimezone()
    t = local.replace(hour=hora, minute=0, second=16, microsecond=0)
    return t if t > local else t + timedelta(days=1)


def _copia(caso: str, ahora: datetime, orden: str, unidad: str, aviso: int, vencido: int) -> dict:
    apagada = orden in _APAGADAS
    edad = _EDADES[caso].get(orden)
    c = dict(orden=orden, unidad=unidad, ultimo=None, edad_horas=None, aviso_horas=aviso, vencido_horas=vencido,
             nivel="negativo", nunca=True, apagada=apagada, saltadas=0, motivo_salto="", porque="")
    if apagada:
        c.update(nivel="inactivo",
                 porque="apagada: no corre sola" if orden in _PROGRAMAS else
                 "NUNCA ha corrido: no hay ninguna copia fuera de casa (apagada por decisión del autor)")
        return c
    if edad is None:
        c["porque"] = "nunca ha corrido y no hay sello"
        return c
    c.update(ultimo=_iso(ahora - timedelta(hours=edad, minutes=9)), edad_horas=edad, nunca=False)
    if edad < aviso:
        c["nivel"] = "positivo"
        return c
    c["nivel"] = "negativo" if edad >= vencido else "neutro"
    if caso == "normal" and orden == "manifiesto":
        c.update(saltadas=3, motivo_salto="el disco no estaba puesto",
                 porque="systemd la saltó 3 veces desde entonces porque el disco no estaba puesto: "
                        "enchúfelo y corra «respaldar.sh manifiesto»")
    elif caso == "sin_disco" and orden == "espejo":
        c.update(saltadas=1, motivo_salto="el disco no estaba puesto",
                 porque="systemd la saltó una vez desde entonces porque el disco no estaba puesto: "
                        "enchúfelo y corra «respaldar.sh espejo»")
    elif edad >= vencido:
        c["porque"] = (f"sin rastro de que se saltara: revise la unidad con «systemctl --user status {unidad}.service»")
    return c


def _unidad(caso: str, ahora: datetime, orden: str, nombre: str, calendario: str) -> dict:
    apagada = orden in _APAGADAS
    u = dict(nombre=nombre, orden=orden, instalada=True, ejecutable="/opt/muestra/bin/respaldar.sh",
             calendario=calendario, habilitada="enabled", activa="active", ultima=None, proxima=None,
             apagada=apagada, nivel="positivo", motivo="")
    if apagada:
        u.update(habilitada="disabled", activa="inactive", nivel="inactivo",
                 motivo="apagado a propósito (disabled/inactive)")
        return u
    if caso == "vacia":
        return dict(u, instalada=False, ejecutable="", calendario="", habilitada="", activa="",
                    nivel="neutro", motivo="no hay unidad instalada")
    if caso == "rota" and orden == "espejo":
        return dict(u, habilitada="disabled", activa="inactive", nivel="negativo", motivo="disabled/inactive")
    hora = _HORAS.get(orden, 6)
    proxima = _proxima(ahora, hora)
    u.update(ultima=_iso(proxima - timedelta(days=1, seconds=7)), proxima=_iso(proxima))
    return u


def _papelera(caso: str, ahora: datetime) -> dict:
    dias = 30
    if caso in ("vacia", "sin_disco"):
        return dict(dias=dias, carpetas=[], total_bytes=0, carpetas_n=0)
    edades = (31, 30, 24, 17, 9, 3, 1, 0) if caso != "al_dia" else (24, 17, 9, 3, 1, 0)
    tamanos = (412_000_000, 96_400_000, 1_930_000_000, 58_200_000, 705_000_000, 12_800_000, 240_000_000, 3_100_000)
    hoy = ahora.astimezone().date()
    carpetas = [dict(fecha=(hoy - timedelta(days=e)).isoformat(), bytes=b, edad_dias=e,
                     rota_en_dias=dias + 1 - e, rota_ya=e > dias)
                for e, b in zip(edades, tamanos)]
    return dict(dias=dias, carpetas=carpetas, total_bytes=sum(c["bytes"] for c in carpetas), carpetas_n=len(carpetas))


def _repos(caso: str, ahora: datetime) -> dict:
    if caso == "vacia":
        return dict(lista=[], total=0, sin_remoto=0, con_bundle=0, bundles_por_repo=2, lista_presente=False)
    mes = ahora.astimezone().strftime("%Y-%m")
    montada = caso != "sin_disco"
    sueltos = caso in ("normal", "rota")
    lista = [
        dict(id="cuaderno-de-campo", ruta="cuaderno-de-campo", remoto=True, estado="OK", bundles=0, ultimo_bundle=None),
        dict(id="herbario", ruta="herbario", remoto=True, estado="OK", bundles=0, ultimo_bundle=None),
        dict(id="recetario", ruta="cocina/recetario", remoto=True, estado="OK", bundles=0, ultimo_bundle=None),
        dict(id="diario-de-obra", ruta="diario-de-obra", remoto=False, estado="OK+bundle" if montada else "",
             bundles=2 if montada else 0, ultimo_bundle=mes if montada else None),
        dict(id="cartas", ruta="archivo/cartas", remoto=False, estado="OK+bundle" if montada else "",
             bundles=1 if montada else 0, ultimo_bundle=mes if montada else None),
        dict(id="borradores", ruta="borradores", remoto=False, estado="OK",
             bundles=0 if sueltos or not montada else 1, ultimo_bundle=None if sueltos or not montada else mes),
    ]
    sin_remoto = [r for r in lista if not r["remoto"]]
    return dict(lista=lista, total=len(lista), sin_remoto=len(sin_remoto),
                con_bundle=sum(1 for r in sin_remoto if r["bundles"]), bundles_por_repo=2, lista_presente=True)


def _programas(caso: str, ahora: datetime) -> list[dict]:
    local = ahora.astimezone()
    hay = caso not in ("vacia", "sin_disco")

    def copias(nombre: str, edades: tuple, hora: int, base: int, dias: int) -> list[dict]:
        filas = []
        for n, e in enumerate(edades if hay else ()):
            t = (local - timedelta(days=e)).replace(hour=hora, minute=2, second=0, microsecond=0)
            filas.append(dict(nombre=nombre.replace("@", t.strftime("%Y-%m-%d_%H%M")), fecha=t.isoformat(),
                              bytes=base + n * 3_700_000, edad_dias=e,
                              rota_ya=bool(dias) and e > dias and n < len(edades) - 3))
        return filas
    tienda, foro = copias("@", (8, 7, 6, 5, 4, 3, 2, 1, 0), 3, 148_000_000, 6), copias("foro_@.tar.gz", (52, 51, 45), 2, 18_000_000, 0)
    return [dict(id="tienda", carpeta="servicios/tienda", guarda_dias=6, minimo=3, copias=tienda,
                 total_bytes=sum(c["bytes"] for c in tienda), sueltas=1 if hay else 0),
            dict(id="foro", carpeta="servicios/foro", guarda_dias=0, minimo=3, copias=foro,
                 total_bytes=sum(c["bytes"] for c in foro), sueltas=0)]


def _ajustes() -> list[dict]:
    propias = (("espejo", "05:00", 30, "días de papelera"), ("manifiesto", "06:00", 12, "manifiestos mensuales"),
               ("git", "06:00", 2, "bundles por repo"), ("sqlite", "06:00", 8, "volcados"))
    return [dict(orden=o, hora=h, hora_compartida=o != "espejo", guarda=g, que_guarda=q, rota=True, programa=False,
                 otro_dueno="") for o, h, g, q in propias] + [
        dict(orden="tienda", hora="03:00", hora_compartida=False, guarda=6, que_guarda="días", rota=True, programa=True,
             otro_dueno=""),
        dict(orden="foro", hora="02:00", hora_compartida=False, guarda=0, que_guarda="días", rota=False, programa=True,
             otro_dueno="")]


def _sistema(caso: str, ahora: datetime) -> dict:
    hay = caso in ("al_dia", "rota")
    return dict(fecha=_iso(ahora - timedelta(days=4)) if hay else None, edad_dias=4 if hay else None, aviso_dias=30,
                a_medias=False, equipo="taller" if hay else "", nombre="Kubuntu 26.04 LTS" if hay else "",
                bytes=96_000_000_000 if hay else 0, inventario=hay,
                pausa=["red-privada.service", "respaldo-tienda.timer", "tienda.service"])


def datos_de_muestra(caso: str = "normal", ahora: datetime | None = None) -> dict:
    """El JSON de `respaldar.sh datos`, inventado. `ahora` fija el instante (las pruebas lo fijan; la ventana no)."""
    if caso not in CASOS:
        raise ValueError(f"«{caso}» no es un caso de la muestra: {', '.join(CASOS)}")
    ahora = ahora or datetime.now(timezone.utc)
    return {
        "version": 3,
        "generado": _iso(ahora),
        "sede": {"montada": caso != "sin_disco", "archdisk": _SEDE, "respaldos": f"{_SEDE}/respaldos",
                 "papelera_dias": 30, "datos": "/opt/muestra/datos"},
        "copias": [_copia(caso, ahora, o, u, a, v) for o, u, a, v, _ in _COPIAS],
        "unidades": [_unidad(caso, ahora, o, u, cal) for o, u, _, _, cal in _COPIAS],
        "papelera": _papelera(caso, ahora),
        "repos": _repos(caso, ahora),
        "programas": _programas(caso, ahora),
        "ajustes": _ajustes(),
        "sistema": _sistema(caso, ahora),
        "fuera_de_casa": {"hay": False, "apagada": True,
                          "motivo": "la copia 3a está apagada por decisión del autor (2026-12-07)"},
    }


def codigo_de_verificar(datos: dict) -> int:
    """Lo que saldría de `verificar` con estos datos: el motor de pega tiene que salir como el de verdad.

    No es un segundo veredicto: es la misma tabla que `verificar` aplica a los niveles que ya vienen dados (un
    nivel negativo es 2; uno neutro, o una copia apagada que nunca corrió, es 1)."""
    niveles = [u["nivel"] for u in datos["unidades"]] + [c["nivel"] for c in datos["copias"]]
    if "negativo" in niveles:
        return 2
    if "neutro" in niveles or any(c["nunca"] and c["apagada"] and c["orden"] not in _PROGRAMAS for c in datos["copias"]):
        return 1
    return 0


def _salida_de_verificar(datos: dict) -> str:
    lineas = ["── verificar ──"]
    for u in datos["unidades"]:
        marca = {"positivo": "✓", "inactivo": "·", "neutro": "!"}.get(u["nivel"], "✗")
        lineas.append(f"{marca} {u['nombre']}" + (f": {u['motivo']}" if u["motivo"] else f" → {u['ejecutable']}"))
    for c in datos["copias"]:
        marca = {"positivo": "✓", "inactivo": "!", "neutro": "!"}.get(c["nivel"], "✗")
        edad = "sin sello" if c["edad_horas"] is None else f"sello de hace {c['edad_horas']} h"
        lineas.append(f"{marca} {c['orden']}: {edad}" + (f" · {c['porque']}" if c["porque"] else ""))
    return "\n".join(lineas)


def motor_de_pega(carpeta: Path, cuerpo: str = "", salida: int = 0, datos: dict | None = None,
                  caso: str = "normal", ahora: datetime | None = None) -> Path:
    """Un `respaldar.sh` que imprime lo que se le diga: así ni la prueba ni la captura tocan los respaldos de nadie.

    `datos` contesta con `cuerpo` (o con la muestra del `caso`) y sale `salida`; `verificar` imprime un informe corto
    y sale como saldría el de verdad con esos datos; cualquier otra orden dice qué haría y no hace nada. Además
    anota cada llamada en `llamadas.txt`, junto al guion, para que una prueba pueda ver qué pidió la ventana."""
    carpeta = Path(carpeta)
    carpeta.mkdir(parents=True, exist_ok=True)
    d = datos if datos is not None else datos_de_muestra(caso, ahora)
    p = carpeta / "respaldar.sh"
    p.write_text(
        "#!/usr/bin/env bash\n"
        "# GENERADO por studio/muestra.py; no editar. Un motor de pega: no copia, no borra y no sella.\n"
        'aqui="$(dirname -- "${BASH_SOURCE[0]}")"\n'
        'printf \'%s\\n\' "$*" >> "$aqui/llamadas.txt"\n'
        'todo=" $* "; orden="$1"; while [[ "$orden" == --* ]]; do shift; orden="$1"; done\n'
        'case "$orden" in\n'
        "  datos)\n"
        f"cat <<'JSON'\n{cuerpo or json.dumps(d, ensure_ascii=False)}\nJSON\n"
        f"    exit {salida} ;;\n"
        "  verificar)\n"
        f"cat <<'TEXTO'\n{_salida_de_verificar(d)}\nTEXTO\n"
        f"    exit {codigo_de_verificar(d)} ;;\n"
        "  *)\n"
        '    case "$todo" in\n'
        '      *" --dry-run "*) echo "[simulación] «$orden»: copiaría 128 archivos (412 MB) y rotaría 2 carpetas de la papelera"\n'
        '                       echo "[simulación] no se escribió, no se borró y no se selló nada" ;;\n'
        '      *) echo "[muestra] «$orden» pedida de verdad: el motor de pega no copia nada" ;;\n'
        "    esac\n"
        "    exit 0 ;;\n"
        "esac\n", encoding="utf-8")
    p.chmod(0o755)
    return p


def activar(carpeta: Path, caso: str = "normal", ahora: datetime | None = None) -> Path:
    """Apunta la ventana al motor de pega: a partir de aquí, nada de lo que haga toca los respaldos reales."""
    from waqaychay_app.services import motor
    pega = motor_de_pega(carpeta, caso=caso, ahora=ahora)
    motor.PROGRAMA = pega
    return pega
