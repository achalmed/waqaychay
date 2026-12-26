#!/usr/bin/env bash
# tests/run.sh — las pruebas de Waqaychay, con pytest si lo hay y con unittest si no.
#
# El 2026-12-07 una migración de conda en otra sesión dejó la máquina sin pytest en ningún intérprete a media
# verificación. Las pruebas de un respaldo no pueden depender de qué entorno de Python esté tocando otro: si no se
# pueden correr, no se puede confirmar, y lo que no se confirma se rompe en silencio.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
PY="${PYTHON:-python3}"

bash -n bin/respaldar.sh
bash -n bin/clonar.sh
echo "✓ sintaxis de bin/"

# La ventana corre con el Python del sistema (el único cuyo Qt carga Kirigami), así que es ese el que tiene
# que poder compilarla: con $PYTHON apuntando a otro intérprete, un error de sintaxis saldría tarde.
if [ -d studio ]; then
  /usr/bin/python3 -m py_compile studio/*.py studio/waqaychay_app/*.py \
    studio/waqaychay_app/services/*.py studio/waqaychay_app/controladores/*.py
  echo "✓ sintaxis de studio/ con /usr/bin/python3"
fi

if "$PY" -c 'import pytest' 2>/dev/null; then
  echo "— con pytest —"
  exec "$PY" -m pytest -q tests
fi
echo "— sin pytest en $PY: se cae a unittest —"
exec "$PY" -m unittest discover -s tests
