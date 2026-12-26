"""waqaychay_app/controladores/panel.py — lo que la ventana enseña y lo que puede pedir.

Python no construye interfaz: aquí solo hay propiedades, modelos y `@Slot`. El QML pinta y pide. Lo largo
(medir la papelera con `du` sobre el SSD, correr una copia) va por `gui_comun.tareas`, con cancelación,
para que la ventana no se congele.

Nada de lo que hay aquí decide si una copia está al día: eso lo decide `respaldar.sh` y llega en el JSON.
Lo que se hace aquí es redactarlo (edades en horas y días, tamaños, fechas legibles) y agruparlo.
"""

from __future__ import annotations

import subprocess
from datetime import datetime

from gui_comun.format import format_size
from gui_comun.modelos import ModeloLista
from gui_comun.qt import Property, QObject, Signal, Slot

from waqaychay_app.services import motor

# Una copia y su timer son la misma entidad: una fila, con el sello y con lo que systemd hará con ella.
ROLES_COPIA = ("orden", "unidad", "nivel", "estado", "icono", "edad", "sello", "fraccion", "ultimo", "proxima",
               "proximaEn", "calendario", "timer", "ultimoDisparo", "saltadas", "saltadasTexto", "porque", "nota",
               "avisaA", "venceA", "apagada", "alDia", "sePuedeCorrer", "accesible")
ROLES_PAPELERA = ("fecha", "tamano", "bytes", "edadDias", "edad", "fraccion", "rotaEnDias", "rotaYa", "rota",
                  "nivel", "accesible")
ROLES_REPO = ("id", "ruta", "remoto", "estado", "bundles", "ultimoBundle", "desprotegido", "copia", "nivel",
              "detalle", "accesible")

ROLES_GUARDADA = ("programa", "grupo", "nombre", "fecha", "tamano", "edad", "salida", "rotaYa", "accesible")

VISTAS = ("copias", "programas", "papelera", "repos", "sistema")
#: La copia de la que depende cada vista que no es la lista de copias: la papelera la rota `espejo` y los bundles
#: los hace `git`. Así «simular» y «correr» siempre dicen sobre qué actúan, en la vista que sea.
ORDEN_DE_VISTA = {"papelera": "espejo", "repos": "git"}

_PESO = {"negativo": 3, "neutro": 2, "inactivo": 1, "positivo": 0}
_DIAS = ("lun", "mar", "mié", "jue", "vie", "sáb", "dom")
_MESES = ("ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic")
_SEMANA = {"Mon": "lunes", "Tue": "martes", "Wed": "miércoles", "Thu": "jueves", "Fri": "viernes",
           "Sat": "sábado", "Sun": "domingo"}


def _instante(iso: str | None) -> datetime | None:
    if not iso:
        return None
    try:
        return datetime.fromisoformat(iso.replace("Z", "+00:00")).astimezone()
    except ValueError:
        return None


def fecha_corta(iso: str | None) -> str:
    """«2026-12-08T05:00:16-05:00» → «lun 8 dic, 05:00», y con el año si no es el de hoy.

    El año no se omite siempre a propósito: esta herramienta existe para cazar sellos que llevan meses
    parados, y «mar 7 dic» a secas puede ser de hace una semana o de hace un año. Un dato que no se puede
    cerrar se lee tal cual: antes la cadena cruda que una fecha inventada.
    """
    if not iso:
        return "—"
    t = _instante(iso)
    if t is None:
        return iso
    anio = "" if t.year == datetime.now().astimezone().year else f" {t.year}"
    return f"{_DIAS[t.weekday()]} {t.day} {_MESES[t.month - 1]}{anio}, {t:%H:%M}"


def edad_legible(horas: int | None) -> str:
    """Las horas tal cual hasta dos días, y en días a partir de ahí: «hace 36 h» se lee peor que «hace 2 d»."""
    if horas is None:
        return "nunca"
    if horas < 1:
        return "hace menos de 1 h"
    if horas < 48:
        return f"hace {horas} h"
    return f"hace {horas // 24} d"


def plazo_legible(horas: int) -> str:
    """Un umbral: «24 h», «3 d», «35 d». Los umbrales del guion están en horas; nadie piensa «840 h»."""
    return f"{horas} h" if horas < 48 else f"{horas // 24} d"


def dentro_de(iso: str | None, ahora: datetime | None = None) -> str:
    """Cuánto falta para un instante: «en 20 min», «en 3 h», «en 2 d». Vacío si ya pasó o no se sabe."""
    t = _instante(iso)
    if t is None:
        return ""
    falta = (t - (ahora or datetime.now().astimezone())).total_seconds()
    if falta <= 0:
        return ""
    if falta < 3600:
        return f"en {max(1, round(falta / 60))} min"
    if falta < 48 * 3600:
        return f"en {round(falta / 3600)} h"
    return f"en {round(falta / 86400)} d"


def calendario_legible(calendario: str) -> str:
    """El `OnCalendar=` de systemd, en palabras: «*-*-* 05:00:00» → «cada día a las 05:00».

    Solo las formas que este programa escribe en sus unidades; cualquier otra se enseña tal cual, que es mejor
    que traducirla mal."""
    c = (calendario or "").strip()
    if not c:
        return "sin calendario"
    partes = c.split()
    dia_semana = partes.pop(0) if partes and partes[0] in _SEMANA else ""
    if len(partes) != 2 or partes[1].count(":") != 2:
        return c
    fecha, hora = partes[0], partes[1][:5]
    if fecha == "*-*-*":
        return f"cada {_SEMANA[dia_semana]} a las {hora}" if dia_semana else f"cada día a las {hora}"
    trozos = fecha.split("-")
    if not dia_semana and len(trozos) == 3 and trozos[:2] == ["*", "*"] and trozos[2].isdigit():
        return f"el día {int(trozos[2])} de cada mes a las {hora}"
    return c


def timer_legible(u: "motor.Unidad | None") -> str:
    """Lo que systemd va a hacer con el timer, en palabras; `enabled/active` no le dice nada a quien no lo usa a diario.

    No decide nada: el nivel de la unidad ya viene dado. Solo pone nombre a los estados que systemd reporta."""
    if u is None:
        return "sin unidad"
    if not u.instalada:
        return "sin instalar"
    if u.apagada:
        return "apagado"
    h, a = u.habilitada, u.activa
    if not h and not a:
        return "instalado"                 # sin systemd al que preguntar: se sabe lo que dice el archivo
    if h == "enabled" and a == "active":
        return "en marcha"
    if h == "masked":
        return "enmascarado"
    if h != "enabled":
        return "deshabilitado"
    return "habilitado, parado"


class Panel(QObject):
    """Las copias (cada una con su sello y su timer), la papelera y los repos, listos para pintar."""

    cambiado = Signal()
    aviso = Signal(str, str, str)         # título, cuerpo y la copia a la que apunta: barra de estado o KDE, nunca una franja
    verificado = Signal(int, str)         # la salida de `verificar` (0 · 1 · 2) y qué significa, ya releídos los datos
    salidaInteresa = Signal()             # empezó algo cuya salida hay que leer (una copia, una simulación, un fallo)

    def __init__(self, tareas, consola, errores=None, parent=None):
        super().__init__(parent)
        self._tareas = tareas
        self._consola = consola
        self._errores = errores
        self._estado: motor.Estado | None = None
        self._error = ""
        self._cargando = False
        self._orden = "espejo"            # la copia elegida en la lista de copias
        self._vista = "copias"            # la vista que se mira: decide sobre qué copia actúan simular y correr
        self._ultimo_aviso = ""           # lo último que se notificó: no se repite en cada relectura
        self._verificacion: int | None = None      # el código de un `verificar` que espera a que se relean los datos
        self._copias = ModeloLista(ROLES_COPIA)
        self._papelera = ModeloLista(ROLES_PAPELERA)
        self._repos = ModeloLista(ROLES_REPO)
        self._guardadas = ModeloLista(ROLES_GUARDADA)

    # --- los tres modelos que QML pinta ------------------------------------
    @Property(QObject, constant=True)
    def copias(self):
        return self._copias

    @Property(QObject, constant=True)
    def papelera(self):
        return self._papelera

    @Property(QObject, constant=True)
    def repos(self):
        return self._repos

    @Property(QObject, constant=True)
    def guardadas(self):
        """Las copias de los programas externos, una fila por copia y agrupadas por programa."""
        return self._guardadas

    # --- estado de la lectura ----------------------------------------------
    @Property(bool, notify=cambiado)
    def cargando(self):
        return self._cargando

    @Property(str, notify=cambiado)
    def error(self):
        return self._error

    @Property(bool, notify=cambiado)
    def hayDatos(self):
        return self._estado is not None

    @Property(str, notify=cambiado)
    def generado(self):
        return fecha_corta(self._estado.generado) if self._estado else "—"

    # --- la sede: sin SSD puesto no hay papelera ni bundles que mirar ------
    @Property(bool, notify=cambiado)
    def montada(self):
        return bool(self._estado and self._estado.montada)

    @Property(str, notify=cambiado)
    def sede(self):
        return self._estado.respaldos if self._estado else "—"

    @Property(str, notify=cambiado)
    def resumenSede(self):
        if not self._estado:
            return "sin datos todavía"
        if self._estado.montada:
            return self._estado.respaldos
        return f"sin disco en {self._estado.archdisk}"

    # --- las copias ---------------------------------------------------------
    @Property(str, notify=cambiado)
    def resumenCopias(self):
        """La respuesta de un golpe a «¿qué copia está al día?», que hoy solo se sabe leyendo registros."""
        if not self._estado:
            return ""
        e = self._estado
        malas = e.copias_con_problema
        if not malas:
            return f"las {len(e.copias_vivas)} al día"
        return " · ".join(f"{c.orden} {edad_legible(c.edad_horas)}" for c in malas)

    @Property(str, notify=cambiado)
    def resumenSaltadas(self):
        """El hallazgo que no se ve en systemd: una tarea saltada se cuenta como `Result=success`."""
        if not self._estado:
            return ""
        saltadas = self._estado.copias_saltadas
        if not saltadas:
            return ""
        return " · ".join(f"{c.orden}: {c.saltadas} " + ("vez" if c.saltadas == 1 else "veces")
                          for c in saltadas)

    # --- la papelera --------------------------------------------------------
    @Property(int, notify=cambiado)
    def papeleraDias(self):
        """Los días que la papelera conserva. Sale de PAPELERA_DIAS, no escrito a mano en la interfaz: si el
        guion cambia la rotación, el texto de la confirmación cambia con él y no queda mintiendo."""
        return self._estado.papelera_dias if self._estado else 0

    # --- los contadores del selector de vistas: cuántos piden mirada en cada una ---------------------
    # Los tres cuentan lo mismo —lo que pide atención—, no elementos en una vista y problemas en otra.
    @Property(int, notify=cambiado)
    def nCopiasConProblema(self):
        """Copias con el sello viejo o con el timer parado: una copia cuenta una vez aunque fallen las dos cosas."""
        if not self._estado:
            return 0
        e = self._estado
        return len({c.orden for c in e.copias_con_problema} | {u.orden for u in e.unidades_con_problema})

    @Property(int, notify=cambiado)
    def nPapeleraRotaYa(self):
        return len(self._estado.papelera_rota_ya) if self._estado else 0

    @Property(int, notify=cambiado)
    def nReposDesprotegidos(self):
        return len(self._estado.repos_desprotegidos) if self._estado else 0

    @Property(int, notify=cambiado)
    def nPapelera(self):
        return len(self._estado.papelera) if self._estado else 0

    @Property(int, notify=cambiado)
    def nGuardadas(self):
        return self._guardadas.filas if self._estado else 0

    @Property(int, notify=cambiado)
    def nGuardadasSeVan(self):
        return sum(1 for p in self._estado.programas for c in p.copias if c.rota_ya) if self._estado else 0

    @Property(int, notify=cambiado)
    def nRepos(self):
        return len(self._estado.repos) if self._estado else 0

    @Property(bool, notify=cambiado)
    def hayListaRepos(self):
        return bool(self._estado and self._estado.lista_repos_presente)

    # --- las cifras de arriba: la respuesta de un golpe ------------------------------------------------
    @Property("QVariantList", notify=cambiado)
    def indicadores(self):
        """Las cinco cifras de la tira. Cada una lleva a la vista donde se explica (`irA`)."""
        if not self._estado:
            return []
        e = self._estado
        vivas, malas = e.copias_vivas, e.copias_con_problema
        rotas = e.unidades_con_problema
        if rotas:
            detalle, nivel = " · ".join(f"{u.orden}: timer {timer_legible(u)}" for u in rotas), "negativo"
        elif malas:
            detalle = " · ".join(f"{c.orden} {edad_legible(c.edad_horas)}" for c in malas)
            nivel = max((c.nivel for c in malas), key=lambda n: _PESO.get(n, 0))
        else:
            detalle, nivel = "", "positivo"
        copias = dict(clave="copias", valor=f"{sum(1 for c in vivas if c.al_dia)} de {len(vivas)}",
                      rotulo="Copias al día", detalle=detalle, nivel=nivel, interactiva=True,
                      ayuda="El sello de cada copia frente al umbral al que avisa y al que vence")

        siguiente = min((u for u in e.unidades if not u.apagada and _instante(u.proxima)),
                        key=lambda u: _instante(u.proxima), default=None)
        if siguiente:
            proxima = dict(clave="proxima", valor=dentro_de(siguiente.proxima) or fecha_corta(siguiente.proxima),
                           rotulo="Próxima corrida", detalle=siguiente.orden,
                           nivel="", interactiva=True, ir=siguiente.orden,
                           ayuda="El timer que dispara antes; corre si el disco está puesto a esa hora")
        else:
            proxima = dict(clave="proxima", valor="—", rotulo="Próxima corrida", interactiva=True,
                           detalle="sin hora de disparo", nivel="neutro",
                           ayuda="systemd no dio la próxima hora de ningún timer")

        if not e.montada:
            papelera = dict(valor="—", detalle="sin disco", nivel="neutro")
        elif not e.papelera:
            papelera = dict(valor="vacía", detalle=f"rota a los {e.papelera_dias} días", nivel="")
        else:
            ya, faltan = len(e.papelera_rota_ya), e.dias_para_rotar
            if ya:
                corto = f"{ya} {'se va' if ya == 1 else 'se van'} ya"
            else:
                corto = "rota " + ("mañana" if faltan == 1 else f"en {faltan} días")
            papelera = dict(valor=format_size(e.papelera_bytes), detalle=corto, nivel="neutro" if ya else "")
        papelera.update(clave="papelera", rotulo="Papelera", interactiva=True,
                        ayuda="Lo que el espejo apartó al copiar, por día; se borra solo al cumplir el plazo")

        sueltos = len(e.repos_desprotegidos)
        if not e.lista_repos_presente:
            repos = dict(valor="—", detalle="falta la lista", nivel="neutro")
        elif sueltos:
            repos = dict(valor=f"{e.repos_sin_remoto} de {len(e.repos)}", nivel="negativo",
                         detalle=f"{sueltos} sin copia")
        else:
            repos = dict(valor=f"{e.repos_sin_remoto} de {len(e.repos)}", nivel="positivo" if e.repos_sin_remoto else "",
                         detalle="con bundle" if e.repos_sin_remoto else "")
        repos.update(clave="repos", rotulo="Repos sin remoto", interactiva=True,
                     ayuda="Los repos que no se suben a ningún sitio: su única otra copia es el bundle del disco")

        # Un riesgo aceptado por el autor, no un error: se dice siempre, en su sitio y sin rojo de fallo.
        fuera = dict(clave="fuera", rotulo="Copia fuera de casa", interactiva=True, ir="nube",
                     valor="al día" if e.copia_fuera else "ninguna",
                     detalle="" if e.copia_fuera else ("apagada" if e.nube_apagada else e.motivo_fuera),
                     nivel="positivo" if e.copia_fuera else "neutro",
                     ayuda="" if e.copia_fuera else
                     "Las dos copias que existen viven en la misma casa: " + e.motivo_fuera)
        return [copias, proxima, papelera, repos, fuera]

    # --- la vista y la copia sobre la que se actúa ------------------------------------------------------
    @Property(str, notify=cambiado)
    def vista(self):
        return self._vista

    @Slot(str)
    def fijarVista(self, vista: str) -> None:
        if vista in VISTAS and vista != self._vista:
            self._vista = vista
            self.cambiado.emit()

    @Property(str, notify=cambiado)
    def orden(self):
        """La copia sobre la que actúan simular y correr: la elegida en la lista o, en las otras vistas, la que
        hace el trabajo de esa vista (la papelera la rota `espejo`; los bundles los hace `git`)."""
        if self._vista == "programas" and self._estado and self._estado.programas:
            ids = self._estado.ids_programas
            return self._orden if self._orden in ids else ids[0]
        return ORDEN_DE_VISTA.get(self._vista, self._orden)

    @Property(bool, notify=cambiado)
    def esPrograma(self):
        return bool(self._estado and self.orden in self._estado.ids_programas)

    @Property("QVariantMap", notify=cambiado)
    def ajuste(self):
        """Lo que se puede cambiar de la copia sobre la que se actúa; vacío si no se ajusta (las de la nube)."""
        a = self._estado.ajuste(self.orden) if self._estado else None
        if a is None:
            return {}
        c = self._copia(a.orden)
        return dict(orden=a.orden, hora=a.hora, compartida=a.hora_compartida, guarda=a.guarda, que=a.que_guarda,
                    rota=a.rota, programa=a.programa, ajeno=a.otro_dueno, encendida=not (c and c.apagada),
                    guardaTexto=f"{a.guarda} {a.que_guarda}" if a.rota else "la rota su guion")

    @Property(str, notify=cambiado)
    def ordenElegida(self):
        """La fila elegida en la lista de copias, se mire la vista que se mire."""
        return self._orden

    @Property(int, notify=cambiado)
    def indiceElegida(self):
        """La fila de la copia elegida en la lista (−1 sin datos): la lista la marca y el teclado parte de ahí."""
        if not self._estado:
            return -1
        return next((i for i, c in enumerate(self._estado.copias) if c.orden == self._orden), -1)

    @Slot(int)
    def elegirFila(self, indice: int) -> None:
        """Elige la copia de esa fila; fuera de rango no hace nada (las flechas no dan la vuelta)."""
        if self._estado and 0 <= indice < len(self._estado.copias):
            self.elegirOrden(self._estado.copias[indice].orden)

    @Property(bool, notify=cambiado)
    def ordenSePuedeCorrer(self):
        c = self._copia(self.orden)
        return bool(c and c.se_puede_correr)

    @Property("QVariantMap", notify=cambiado)
    def detalle(self):
        """Todo lo de la copia sobre la que se actúa, para el panel de detalle. Vacío sin datos."""
        return self._fila_copia(self._copia(self.orden)) if self._estado else {}

    @Slot(str)
    def elegirOrden(self, orden: str) -> None:
        if orden and orden != self._orden:
            self._orden = orden
            self.cambiado.emit()

    # --- lo que QML pide ----------------------------------------------------
    @Slot()
    def actualizar(self) -> None:
        """Relee el estado. Larga de verdad: mide la papelera en el SSD, así que va a una tarea."""
        if self._cargando:
            return
        self._cargando, self._error = True, ""
        self.cambiado.emit()
        self._tareas.funcion("Mirando los respaldos", motor.leer_estado, al_terminar=self._recibir)

    @Slot()
    @Slot(bool)
    def correr(self, aplicar: bool = False) -> None:
        """Corre la copia elegida. Simula por omisión; con `aplicar` escribe, y lo confirma el QML antes.

        Va con `--forzar`: `manifiesto`, `git` y `sqlite` se saltan solas si su trabajo del periodo está
        hecho, y una copia pedida a mano que no hiciera nada parecería que la ventana no funciona.
        """
        try:
            orden = self.orden
            if self.esPrograma:
                argumentos = motor.orden_programa("programa", orden, self._estado.ids_programas, aplicar)
            else:
                argumentos = motor.orden_copia(orden, aplicar, forzar=True)
        except motor.MotorError as e:
            self._error = str(e)
            self.cambiado.emit()
            return
        nombre = f"Copia «{orden}»" if aplicar else f"Simulando «{orden}»"
        self.salidaInteresa.emit()        # lo que se pidió es leer esa salida: el panel inferior se abre para esto
        self._tareas.proceso(nombre, ["bash", str(motor.PROGRAMA), *argumentos],
                             operacion="escritura" if aplicar else "lectura",
                             al_terminar=lambda *_: self.actualizar())

    # --- el sistema operativo entero ------------------------------------------------------------------
    @Property("QVariantMap", notify=cambiado)
    def sistema(self):
        s = self._estado.sistema if self._estado else None
        if s is None:
            return {}
        if s.a_medias:
            titulo, nivel = "La última copia quedó a medias", "neutro"
        elif s.fecha is None:
            titulo, nivel = "Todavía no hay copia del sistema", "neutro"
        else:
            titulo, nivel = f"Copia del {fecha_corta(s.fecha)}", "neutro" if s.edad_dias > s.aviso_dias else "positivo"
        partes = [s.nombre, s.equipo, format_size(s.bytes) if s.bytes else ""]
        return dict(titulo=titulo, nivel=nivel, hay=s.fecha is not None and not s.a_medias,
                    detalle=" · ".join(p for p in partes if p), inventario=s.inventario, pausa=", ".join(s.pausa))

    @Slot()
    def revisarSistema(self) -> None:
        """`clonar.sh revisar`: si el equipo se puede clonar y qué cabría; no escribe. Sale 1 cuando algo lo impide."""
        self.salidaInteresa.emit()
        self._tareas.proceso("Revisando el sistema", ["bash", str(motor.programa_clonar()), "revisar"],
                             operacion="lectura", error=False)

    @Slot()
    def copiarSistema(self) -> None:
        """Abre una terminal con la copia: la contraseña se escribe allí, y cerrar esta ventana no la corta."""
        try:
            subprocess.Popen(motor.orden_en_terminal(), start_new_session=True)
        except (motor.MotorError, OSError) as e:
            self._error = str(e)
            self._consola.escribir(str(e), "error")
            self.salidaInteresa.emit()

    @Slot()
    def comprobar(self) -> None:
        """Vuelve a leer la última copia de un programa y coteja sus sumas; no escribe."""
        if self.esPrograma:
            argumentos = motor.orden_programa("comprobar", self.orden, self._estado.ids_programas)
            self.salidaInteresa.emit()
            self._tareas.proceso(f"Comprobando «{self.orden}»", ["bash", str(motor.PROGRAMA), *argumentos],
                                 operacion="lectura")

    @Slot(str, int, bool, bool)
    def ajustar(self, hora: str, guardar: int, encendida: bool, aplicar: bool) -> None:
        """Pide el ajuste al guion, solo con lo que cambió. Sin `aplicar`, el guion dice qué cambiaría y qué borraría."""
        a = self.ajuste
        if not a:
            return
        argumentos = motor.orden_ajustar(
            a["orden"], hora if hora != a["hora"] else "", guardar if a["rota"] and guardar != a["guarda"] else 0,
            encendida if a["programa"] and encendida != a["encendida"] else None, aplicar)
        if len(argumentos) <= (3 if aplicar else 2):
            return                                   # nada cambió
        self.salidaInteresa.emit()
        self._tareas.proceso(f"Ajustando «{a['orden']}»" if aplicar else f"Viendo el ajuste de «{a['orden']}»",
                             ["bash", str(motor.PROGRAMA), *argumentos],
                             operacion="escritura" if aplicar else "lectura",
                             al_terminar=lambda *_: self.actualizar() if aplicar else None)

    @Slot()
    def verificar(self) -> None:
        """`verificar` nunca escribe. Sus tres salidas no son «bien» y «mal», y aquí no se aplastan a eso.

        0 es todo en pie; 1 es «nada roto, pero hay avisos» —y hoy sale 1 siempre, porque avisa de que no
        hay ninguna copia fuera de casa, que es un riesgo aceptado por el autor—; 2 es que algún respaldo
        NO está corriendo. Por eso `error=False`: dejar que el armazón tome el 1 por un fallo pondría un
        diálogo de error en cada corrida y enseñaría al autor a cerrarlo sin leerlo, que es exactamente
        cómo se pierde el aviso que importa. El 2 sí se presenta como error, con la salida entera.
        """
        self._tareas.proceso("Verificando", ["bash", str(motor.PROGRAMA), *motor.orden_verificar()],
                             operacion="lectura", error=False, al_terminar=self._tras_verificar)

    # --- interno ------------------------------------------------------------
    def _tras_verificar(self, codigo=0, *_) -> None:
        """Las tres salidas de `verificar`, dichas como son. El 2 va al diálogo de errores con su salida.

        Lo que la ventana dice del resultado espera a que se relean los datos (`_recibir`): así el texto nombra qué
        avisa, en vez de mandar a leer la salida cada vez."""
        codigo = int(codigo)
        if codigo == 2:
            self.salidaInteresa.emit()
            if self._errores is not None:
                self._errores.presentar(
                    "Hay respaldos que no están corriendo",
                    causa="«respaldar.sh verificar» salió 2.",
                    recurso=str(motor.PROGRAMA),
                    accion="Corrija la unidad que nombra la salida y corra «respaldar.sh instalar --aplicar».")
        self._verificacion = codigo
        self.actualizar()

    def resumen_verificacion(self, codigo: int) -> str:
        """Qué significa la salida de `verificar`, en una línea y con los datos recién leídos.

        `verificar` sale 1 SIEMPRE mientras la copia en la nube esté apagada, y un «hay avisos, lea la salida» que
        aparece en cada verificación termina por no leerse: justo cómo se pierde el aviso que importa. Por eso se
        distingue el aviso conocido (no hay copia fuera de casa, un riesgo que el autor aceptó) de uno nuevo, que se
        nombra. No es un segundo veredicto: los niveles son los del contrato, que salen de las mismas funciones que
        `verificar`."""
        if codigo == 0:
            return "Verificado: todas las unidades en pie y ningún sello vencido"
        if codigo == 2:
            return "Verificado: hay respaldos que no están corriendo"
        e = self._estado
        nuevos = []
        if e:
            nuevos += [f"{c.orden} {edad_legible(c.edad_horas)}" for c in e.copias_con_problema]
            nuevos += [f"{u.nombre}: {u.motivo}" for u in e.unidades_con_problema]
        if nuevos:
            return "Verificado con avisos: " + " · ".join(nuevos)
        if e and not e.copia_fuera:
            return "Verificado: nada roto; sigue sin haber copia fuera de casa"
        return "Verificado: nada roto, con avisos en la salida"

    def _copia(self, orden: str) -> motor.Copia | None:
        if not self._estado:
            return None
        return next((c for c in self._estado.copias if c.orden == orden), None)

    def _recibir(self, valor=None, *_) -> None:
        self._cargando = False
        if isinstance(valor, Exception):
            self._error = str(valor)
            self._estado = None
        elif isinstance(valor, motor.Estado):
            self._estado, self._error = valor, ""
            self._volcar()
            self._avisar_si_hace_falta()
        self.cambiado.emit()
        if self._verificacion is not None:
            codigo, self._verificacion = self._verificacion, None
            self.verificado.emit(codigo, self.resumen_verificacion(codigo))

    def _unidad(self, orden: str) -> motor.Unidad | None:
        if not self._estado:
            return None
        return next((u for u in self._estado.unidades if u.orden == orden), None)

    def _fila_copia(self, c: motor.Copia | None) -> dict:
        """Una copia con su timer, redactada. El nivel es el peor de los dos que da el contrato (como hace
        `verificar`, que sale con el peor): un sello al día con el timer parado no es una copia al día."""
        if c is None:
            return {}
        u = self._unidad(c.orden)
        nivel_u = u.nivel if u and not u.apagada else "positivo"
        timer_mal = _PESO.get(nivel_u, 0) >= _PESO["neutro"]
        # A igual gravedad manda el timer: un sello vencido con el timer parado no se arregla corriendo la copia a
        # mano una vez, y «vencida» a secas escondería la causa.
        timer_falla = timer_mal and _PESO.get(nivel_u, 0) >= _PESO.get(c.nivel, 0)
        nivel = nivel_u if timer_falla else c.nivel
        if c.apagada:
            estado, icono = "apagada", "media-playback-pause"
        elif timer_falla:
            estado, icono = ("sin instalar" if u and not u.instalada else f"timer {timer_legible(u)}"), "dialog-error"
        elif c.nunca:
            estado, icono = "nunca corrió", "dialog-error"
        elif c.nivel == "positivo":
            estado, icono = "al día", "dialog-ok"
        elif c.nivel == "neutro":
            estado, icono = "con aviso", "dialog-warning"
        else:
            estado, icono = "vencida", "dialog-error"
        veces = "una vez" if c.saltadas == 1 else f"{c.saltadas} veces"
        saltadas = veces + (f" · {c.motivo_salto}" if c.motivo_salto else "") if c.saltadas else ""
        # La nota de la fila: corta y redactada desde los campos del contrato. El porqué entero del guion va al
        # panel de detalle, tal cual.
        if c.apagada:
            nota = ""
        elif timer_mal and u:
            # si el timer es lo que manda, ya lo dice el estado; si manda el sello, la nota añade el timer
            nota = "" if timer_falla else (f"timer {timer_legible(u)}" if u.instalada else "sin instalar")
        elif c.saltadas:
            nota = f"saltada {saltadas.replace(' · ', ': ', 1)}"
        else:
            nota = ""
        porque = c.porque
        edad = "sin sello" if c.edad_horas is None else edad_legible(c.edad_horas)
        fraccion = 0.0 if c.edad_horas is None or c.vencido_horas <= 0 else min(1.0, c.edad_horas / c.vencido_horas)
        proxima = fecha_corta(u.proxima) if u and not u.apagada else "—"
        en = dentro_de(u.proxima) if u and not u.apagada else ""
        sello = "sin sello" if c.edad_horas is None else f"sello {edad}"
        accesible = f"{c.orden}: {estado}, {sello}"
        if proxima != "—":
            accesible += f", próxima corrida {proxima}"
        if c.saltadas:
            accesible += f", systemd la saltó {veces}"
        if nota and not c.saltadas:
            accesible += f", {nota}"
        return dict(orden=c.orden, unidad=c.unidad, nivel=nivel, estado=estado, icono=icono, edad=edad, sello=sello,
                    fraccion=fraccion, ultimo=fecha_corta(c.ultimo), proxima=proxima, proximaEn=en,
                    calendario=calendario_legible(u.calendario) if u and u.instalada else "sin calendario",
                    timer=timer_legible(u), ultimoDisparo=fecha_corta(u.ultima) if u else "—",
                    saltadas=c.saltadas, saltadasTexto=saltadas, porque=porque, nota=nota,
                    avisaA=plazo_legible(c.aviso_horas), venceA=plazo_legible(c.vencido_horas),
                    apagada=c.apagada, alDia=c.al_dia and not timer_falla, sePuedeCorrer=c.se_puede_correr,
                    accesible=accesible)

    def _volcar(self) -> None:
        e = self._estado
        self._copias.poner([self._fila_copia(c) for c in e.copias])
        filas = []
        for c in e.papelera:
            edad = "de hoy" if c.edad_dias == 0 else "de ayer" if c.edad_dias == 1 else f"hace {c.edad_dias} días"
            faltan = max(c.rota_en_dias, 0)
            rota = "se va ya" if c.rota_ya else "mañana" if faltan == 1 else f"en {faltan} días"
            filas.append(dict(
                fecha=c.fecha, tamano=format_size(c.bytes), bytes=c.bytes, edadDias=c.edad_dias, edad=edad,
                fraccion=min(1.0, c.edad_dias / e.papelera_dias) if e.papelera_dias > 0 else 0.0,
                rotaEnDias=faltan, rotaYa=c.rota_ya, rota=rota,
                # dos niveles y no tres: el acento del tema (que en un esquema oscuro puede ser rojo) no se usa para
                # «pronto», porque se leería como algo peor que lo que ya se va
                nivel="neutro" if c.rota_ya else "inactivo",
                accesible=f"{c.fecha}: {format_size(c.bytes)}, {edad}, rota {rota}"))
        self._papelera.poner(filas)
        filas = []
        for p in e.programas:
            grupo = f"{p.id} · {len(p.copias)} {'copia' if len(p.copias) == 1 else 'copias'}, {format_size(p.total_bytes)}"
            if p.sueltas:
                grupo += f" · {p.sueltas} a mano"
            for c in reversed(p.copias):                  # la más reciente arriba: es la que se busca
                edad = "de hoy" if c.edad_dias == 0 else "de ayer" if c.edad_dias == 1 else f"hace {c.edad_dias} días"
                salida = "se va en la próxima" if c.rota_ya else ""
                filas.append(dict(programa=p.id, grupo=grupo, nombre=c.nombre, fecha=fecha_corta(c.fecha),
                                  tamano=format_size(c.bytes), edad=edad, salida=salida, rotaYa=c.rota_ya,
                                  accesible=f"{p.id}, {fecha_corta(c.fecha)}: {format_size(c.bytes)}, {edad}"
                                            + (f", {salida} corrida" if salida else "")))
        self._guardadas.poner(filas)
        # primero los que no tienen remoto: son los que piden mirada, y los demás solo acompañan
        filas = []
        for r in sorted(e.repos, key=lambda r: (r.remoto, not r.desprotegido, r.id)):
            # «bundle» es el estado NORMAL de un repo sin remoto: no es un aviso. El rojo se reserva para el que
            # no está en ninguna otra parte.
            copia = "con remoto" if r.remoto else ("sin copia" if r.desprotegido else "con bundle")
            nivel = "positivo" if r.remoto else ("negativo" if r.desprotegido else "inactivo")
            if r.remoto:
                detalle = ""
            elif r.bundles:
                detalle = f"{r.bundles} · último {r.ultimo_bundle or '—'}"
            else:
                detalle = "ninguno"
            dicho = (f"{r.bundles} {'bundle' if r.bundles == 1 else 'bundles'}" if r.bundles
                     else "" if r.remoto else "ningún bundle")
            filas.append(dict(id=r.id, ruta=r.ruta, remoto=r.remoto, estado=r.estado or "sin comprobar", bundles=r.bundles,
                              ultimoBundle=r.ultimo_bundle or "—", desprotegido=r.desprotegido, copia=copia,
                              nivel=nivel, detalle=detalle,
                              accesible=f"{r.id}: {copia}" + (f", {dicho}" if dicho else "") + f", fsck {r.estado or 'sin comprobar'}"))
        self._repos.poner(filas)

    def _avisar_si_hace_falta(self) -> None:
        """Lo que pide atención sin pedir una decisión, y solo cuando cambia: releer con F5 no vuelve a decir lo
        que ya se dijo y sigue a la vista en la lista. Dónde se dice lo decide la ventana (delante: barra de estado;
        detrás: notificación de KDE), nunca una franja."""
        e = self._estado
        if e.unidades_con_problema:
            titulo, orden = "Un respaldo no está corriendo", e.unidades_con_problema[0].orden
            cuerpo = " · ".join(f"{u.orden}: {timer_legible(u)}" for u in e.unidades_con_problema)
        elif e.copias_saltadas:
            titulo, cuerpo, orden = "systemd saltó una copia", self.resumenSaltadas, e.copias_saltadas[0].orden
        elif e.copias_con_problema:
            titulo, cuerpo, orden = "Una copia no está al día", self.resumenCopias, e.copias_con_problema[0].orden
        else:
            self._ultimo_aviso = ""
            return
        if f"{titulo}\n{cuerpo}" != self._ultimo_aviso:
            self._ultimo_aviso = f"{titulo}\n{cuerpo}"
            self.aviso.emit(titulo, cuerpo, orden)
