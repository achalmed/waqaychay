"""waqaychay_app/controladores/panel.py — lo que la ventana enseña y lo que puede pedir.

Python no construye interfaz: aquí solo hay propiedades, modelos y `@Slot`. El QML pinta y pide. Lo largo
(medir la papelera con `du` sobre el SSD, correr una copia) va por `gui_comun.tareas`, con cancelación,
para que la ventana no se congele.

Nada de lo que hay aquí decide si una copia está al día: eso lo decide `respaldar.sh` y llega en el JSON.
Lo que se hace aquí es redactarlo (edades en horas y días, tamaños, fechas legibles) y agruparlo.
"""

from __future__ import annotations

from datetime import datetime

from gui_comun.format import format_size
from gui_comun.modelos import ModeloLista
from gui_comun.qt import Property, QObject, Signal, Slot

from waqaychay_app.services import motor

ROLES_COPIA = ("orden", "unidad", "nivel", "edad", "ultimo", "umbral", "saltadas", "motivoSalto",
               "porque", "apagada", "alDia", "sePuedeCorrer")
ROLES_UNIDAD = ("nombre", "orden", "nivel", "instalada", "calendario", "habilitada", "activa",
                "ultima", "proxima", "apagada", "motivo", "corre")
ROLES_PAPELERA = ("fecha", "tamano", "bytes", "edadDias", "rotaEnDias", "rotaYa")
ROLES_REPO = ("id", "ruta", "remoto", "estado", "bundles", "ultimoBundle", "desprotegido")


def fecha_corta(iso: str | None) -> str:
    """«2026-12-08T05:00:16-05:00» → «lun 8 dic, 05:00», y con el año si no es el de hoy.

    El año no se omite siempre a propósito: esta herramienta existe para cazar sellos que llevan meses
    parados, y «mar 7 dic» a secas puede ser de hace una semana o de hace un año. Un dato que no se puede
    cerrar se lee tal cual: antes la cadena cruda que una fecha inventada.
    """
    if not iso:
        return "—"
    try:
        t = datetime.fromisoformat(iso.replace("Z", "+00:00")).astimezone()
    except ValueError:
        return iso
    dias = ("lun", "mar", "mié", "jue", "vie", "sáb", "dom")
    meses = ("ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic")
    anio = "" if t.year == datetime.now().astimezone().year else f" {t.year}"
    return f"{dias[t.weekday()]} {t.day} {meses[t.month - 1]}{anio}, {t:%H:%M}"


def edad_legible(horas: int | None) -> str:
    """Las horas tal cual hasta dos días, y en días a partir de ahí: «hace 36 h» se lee peor que «hace 2 d»."""
    if horas is None:
        return "nunca"
    if horas < 1:
        return "hace menos de 1 h"
    if horas < 48:
        return f"hace {horas} h"
    return f"hace {horas // 24} d"


class Panel(QObject):
    """Los sellos, las unidades, la papelera y los repos, listos para pintar."""

    cambiado = Signal()
    aviso = Signal(str, str)              # título, cuerpo: va a las notificaciones de KDE, no a una franja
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
        self._orden = "espejo"            # la copia elegida en la vista Copias
        self._verificacion: int | None = None      # el código de un `verificar` que espera a que se relean los datos
        self._copias = ModeloLista(ROLES_COPIA)
        self._unidades = ModeloLista(ROLES_UNIDAD)
        self._papelera = ModeloLista(ROLES_PAPELERA)
        self._repos = ModeloLista(ROLES_REPO)

    # --- los cuatro modelos que QML pinta ----------------------------------
    @Property(QObject, constant=True)
    def copias(self):
        return self._copias

    @Property(QObject, constant=True)
    def unidades(self):
        return self._unidades

    @Property(QObject, constant=True)
    def papelera(self):
        return self._papelera

    @Property(QObject, constant=True)
    def repos(self):
        return self._repos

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
        return f"el SSD no está puesto en {self._estado.archdisk}: no se puede mirar la papelera ni los bundles"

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

    @Property(bool, notify=cambiado)
    def hayCopiasConProblema(self):
        return bool(self._estado and self._estado.copias_con_problema)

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

    @Property(bool, notify=cambiado)
    def haySaltadas(self):
        return bool(self._estado and self._estado.copias_saltadas)

    # --- las unidades -------------------------------------------------------
    @Property(str, notify=cambiado)
    def resumenUnidades(self):
        if not self._estado:
            return ""
        e = self._estado
        malas = e.unidades_con_problema
        vivas = [u for u in e.unidades if not u.apagada]
        apagadas = len(e.unidades) - len(vivas)
        cola = f" · {apagadas} apagadas a propósito" if apagadas else ""
        if not malas:
            return f"{len(vivas)} en pie{cola}"
        return " · ".join(f"{u.nombre}: {u.motivo}" for u in malas) + cola

    @Property(bool, notify=cambiado)
    def hayUnidadesConProblema(self):
        return bool(self._estado and self._estado.unidades_con_problema)

    # --- la papelera --------------------------------------------------------
    @Property(int, notify=cambiado)
    def papeleraDias(self):
        """Los días que la papelera conserva. Sale de PAPELERA_DIAS, no escrito a mano en la interfaz: si el
        guion cambia la rotación, el texto de la confirmación cambia con él y no queda mintiendo."""
        return self._estado.papelera_dias if self._estado else 0

    @Property(str, notify=cambiado)
    def papeleraTotal(self):
        return format_size(self._estado.papelera_bytes) if self._estado else "—"

    @Property(str, notify=cambiado)
    def resumenPapelera(self):
        if not self._estado:
            return ""
        e = self._estado
        if not e.montada:
            return "sin el SSD puesto no se puede medir"
        if not e.papelera:
            return f"vacía · rota a los {e.papelera_dias} días"
        ya = len(e.papelera_rota_ya)
        if ya:
            return f"{len(e.papelera)} días · {ya} se van en la próxima corrida del espejo"
        faltan = e.dias_para_rotar
        cuando = "mañana" if faltan == 1 else f"en {faltan} días"
        return f"{len(e.papelera)} días · la más vieja se va {cuando}"

    # --- los repos ----------------------------------------------------------
    @Property(str, notify=cambiado)
    def resumenRepos(self):
        """Los repos sin remoto son los que `git` empaqueta: el bundle del SSD es su única otra copia."""
        if not self._estado:
            return ""
        e = self._estado
        if not e.lista_repos_presente:
            return "falta la lista de repos (WAQAYCHAY_DATOS/repos.txt)"
        sueltos = len(e.repos_desprotegidos)
        texto = f"{e.repos_sin_remoto} de {len(e.repos)} sin remoto · {e.repos_con_bundle} con bundle"
        if sueltos:
            texto += f" · {sueltos} sin remoto y sin bundle"
        return texto

    @Property(bool, notify=cambiado)
    def hayReposDesprotegidos(self):
        return bool(self._estado and self._estado.repos_desprotegidos)

    # --- fuera de casa ------------------------------------------------------
    @Property(bool, notify=cambiado)
    def hayCopiaFuera(self):
        return bool(self._estado and self._estado.copia_fuera)

    @Property(str, notify=cambiado)
    def resumenFuera(self):
        """Un riesgo aceptado por el autor, no un error: se dice, no se pinta en rojo de fallo."""
        if not self._estado:
            return ""
        if self._estado.copia_fuera:
            return "hay copia fuera de casa"
        return self._estado.motivo_fuera

    # --- los contadores de la navegación: cuántos piden mirada en cada vista -
    @Property(int, notify=cambiado)
    def nCopiasConProblema(self):
        return len(self._estado.copias_con_problema) if self._estado else 0

    @Property(int, notify=cambiado)
    def nUnidadesConProblema(self):
        return len(self._estado.unidades_con_problema) if self._estado else 0

    @Property(int, notify=cambiado)
    def nPapelera(self):
        return len(self._estado.papelera) if self._estado else 0

    @Property(int, notify=cambiado)
    def nReposSinRemoto(self):
        return self._estado.repos_sin_remoto if self._estado else 0

    # --- la copia elegida ---------------------------------------------------
    @Property(str, notify=cambiado)
    def orden(self):
        return self._orden

    @Property(str, notify=cambiado)
    def ordenApagada(self):
        """Si la copia elegida está apagada a propósito, por qué no se puede correr desde aquí."""
        c = self._copia(self._orden)
        if c and c.apagada:
            return "apagada por decisión del autor: no se corre desde la ventana"
        return ""

    @Property(bool, notify=cambiado)
    def ordenSePuedeCorrer(self):
        c = self._copia(self._orden)
        return bool(c and c.se_puede_correr)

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
            argumentos = motor.orden_copia(self._orden, aplicar, forzar=True)
        except motor.MotorError as e:
            self._error = str(e)
            self.cambiado.emit()
            return
        nombre = f"Copia «{self._orden}»" if aplicar else f"Simulando «{self._orden}»"
        self.salidaInteresa.emit()        # lo que se pidió es leer esa salida: el panel inferior se abre para esto
        self._tareas.proceso(nombre, ["bash", str(motor.PROGRAMA), *argumentos],
                             operacion="escritura" if aplicar else "lectura",
                             al_terminar=lambda *_: self.actualizar())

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
                    causa="«respaldar.sh verificar» salió 2: una unidad apunta a un ejecutable que no existe, "
                          "su timer no va a disparar, o un sello está vencido.",
                    recurso=str(motor.PROGRAMA),
                    accion="Lea la salida en el panel inferior y corrija la unidad; después «respaldar.sh instalar --aplicar».")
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
            return "Verificado: las seis unidades en pie y ningún sello vencido"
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

    def _volcar(self) -> None:
        e = self._estado
        self._copias.poner([
            dict(orden=c.orden, unidad=c.unidad, nivel=c.nivel, edad=edad_legible(c.edad_horas),
                 ultimo=fecha_corta(c.ultimo), umbral=f"aviso a las {c.aviso_horas} h · vencido a las {c.vencido_horas} h",
                 saltadas=c.saltadas, motivoSalto=c.motivo_salto, porque=c.porque, apagada=c.apagada,
                 alDia=c.al_dia, sePuedeCorrer=c.se_puede_correr)
            for c in e.copias])
        self._unidades.poner([
            dict(nombre=u.nombre, orden=u.orden, nivel=u.nivel, instalada=u.instalada,
                 calendario=u.calendario or "—", habilitada=u.habilitada or "—", activa=u.activa or "—",
                 ultima=fecha_corta(u.ultima), proxima=fecha_corta(u.proxima), apagada=u.apagada,
                 motivo=u.motivo, corre=u.corre)
            for u in e.unidades])
        self._papelera.poner([
            dict(fecha=c.fecha, tamano=format_size(c.bytes), bytes=c.bytes, edadDias=c.edad_dias,
                 rotaEnDias=max(c.rota_en_dias, 0), rotaYa=c.rota_ya)
            for c in e.papelera])
        # primero los que no tienen remoto: son los que piden mirada, y los demás solo acompañan
        self._repos.poner([
            dict(id=r.id, ruta=r.ruta, remoto=r.remoto, estado=r.estado or "—", bundles=r.bundles,
                 ultimoBundle=r.ultimo_bundle or "—", desprotegido=r.desprotegido)
            for r in sorted(e.repos, key=lambda r: (r.remoto, not r.desprotegido, r.id))])

    def _avisar_si_hace_falta(self) -> None:
        """Los avisos sin decisión van a las notificaciones de KDE, nunca a una franja dentro de la
        ventana (regla del ecosistema). Solo se avisa de lo que no se ve de un vistazo."""
        e = self._estado
        if e.unidades_con_problema:
            self.aviso.emit("Waqaychay: un respaldo no está corriendo", self.resumenUnidades)
        elif e.copias_saltadas:
            self.aviso.emit("Waqaychay: systemd saltó una copia", self.resumenSaltadas)
        elif e.copias_con_problema:
            self.aviso.emit("Waqaychay: una copia no está al día", self.resumenCopias)
