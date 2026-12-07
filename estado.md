---
tipo: estado
estado: activo
actualizado: 2026-12-07
---
# estado — waqaychay

## Hecho

Nace el **2026-12-07** al salir de `meta/respaldos`, por decisión del autor: dos proyectos separados, uno que guarda
(este) y otro que libera espacio (`pichay`), porque borrar y guardar son criterios opuestos. La herramienta funciona
y los seis timers corren desde aquí, verificado con un `systemctl --user start respaldo-documents.service` que salió
0 y selló `2026-12-07T06:21:01Z`.

**El nombre lo confirmó el autor el 2026-12-07 y es definitivo: Waqaychay.** Se deja escrito porque ese día hubo una
propuesta de llamarlo «Qullqa» —el depósito donde se guardaba el abasto para los años malos, que describe bien un
respaldo— y una sesión la dio por decidida. El autor, preguntado directamente, respondió «déjalo en Waqaychay». El
nombre `qullqa` queda libre y sin uso; el proyecto de limpieza se llama `pichay`. **No se renombra este repo sin que
el autor lo pida él mismo**: un renombre aquí toca seis unidades de systemd, y `core/renombrar.py` reescribe los
textos pero no los nombres de archivo, así que un descuido deja los `.service` apuntando a un ejecutable inexistente
y el respaldo deja de correr sin que nadie se entere.

Lo que se movió: `bin/respaldar.sh`, `tests/`, `excluir-espejo.txt` y `suite.yml`. Lo que se quedó en
`meta/respaldos` (y que esta herramienta lee por `WAQAYCHAY_DATOS`): `repos.txt`, `incluir-nube.txt`,
`excluir-nube.txt`, `registro/` y `manifiestos/`, porque nombran al cliente del autor.

**La historia no se trajo.** Un `git subtree split` habría traído también la historia de las tres listas, que
nombran al despacho, y este repo está pensado para publicarse. La historia completa sigue en `meta`, que es privado.

**Guarda de periodo (2026-12-07).** `manifiesto`, `git` y `sqlite` ya no dependen de correr en un minuto concreto:
se saltan solas si su trabajo del periodo está hecho, así que pueden correr a diario y hacerlo la primera vez que el
disco esté puesto. El motivo: el manifiesto mensual se saltó una vez por disco ausente y estuvo más de un mes sin
correr, sin que nada fallara ni avisara. La guarda se hizo aquí porque es de la herramienta y no repite trabajo con
ninguna cadencia; **el cambio de cadencia en las unidades no se hizo**, porque es la máquina del autor y la
aprobación llegó relatada por otra sesión, no de él directamente (ver §Por hacer).

## En curso

Nada. La herramienta funciona y los seis timers corren desde aquí.

## Por hacer

- 2026-12-07 · **Pasar a diaria la cadencia de `integridad-manifiesto`, `integridad-git` e `integridad-sqlite`** (dueño: autor): la guarda de periodo ya está puesta en la herramienta, así que correrlas a diario no repite trabajo; falta cambiar su `OnCalendar=` en `~/.config/systemd/user/`, que es la máquina del autor. Hasta que se haga, siguen dando una sola oportunidad por periodo. Después: `systemctl --user daemon-reload` y comprobar con `list-timers` que las tres siguen `enabled` y `active`.
- 2026-12-07 · **Elegir licencia** (dueño: autor): sin `LICENSE` no puede publicarse, y la norma 6.7 la exige en un
  repo público. `filesystem-studio` tiene el mismo pendiente.
- 2026-12-07 · **El manifiesto de sumas y el espejo no usan las mismas exclusiones** (dueño: autor): `manifiesto()`
  lleva su propia lista de `-name` y no excluye `.claude/worktrees/`, que el espejo sí excluye, así que RQ-PRE-01
  falla siempre en el doctor. Lo limpio es que `manifiesto()` lea `excluir-espejo.txt`, pero cambia qué queda bajo
  fijeza y eso es política.
- 2026-12-07 · **La copia 3a nunca ha corrido** (dueño: autor): `respaldo-nube` sale 0 sin `~/.config/restic/env` y
  espera la cuenta de B2. Hoy **no hay ninguna copia fuera de casa**, y `datafw/data` (297 GB en el SSD) no tiene
  segunda copia en ninguna parte.
- 2026-12-07 · **Los documentos del despacho no están en git** (dueño: autor): `despacho` no tiene remoto y sus
  recibidos no están confirmados, así que el espejo es hoy su única copia fuera del disco interno. Si la regla del
  autor de «no quiero respaldos, para eso uso git» llegara a aplicarse al espejo, se quedarían sin ninguna.
- 2026-12-07 · **Falta la ventana** (dueño: director): el autor pidió ver de un golpe qué copia está al día, qué
  hizo cada timer y cuándo, qué hay en la papelera y cuándo rota, y qué repos no tienen remoto. Hoy eso solo se sabe
  leyendo registros. Sería un studio de la familia (QML + Kirigami sobre `gui-comun`), como `filesystem-studio`.

## Futuro

- La ventana (ver §Por hacer), que es lo que el autor pidió.
- Publicarlo, una vez elegida la licencia: la herramienta ya no lleva nada del autor.
