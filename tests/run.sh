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
echo "✓ sintaxis de bin/respaldar.sh"

if "$PY" -c 'import pytest' 2>/dev/null; then
  echo "— con pytest —"
  exec "$PY" -m pytest -q tests
fi
echo "— sin pytest en $PY: se cae a unittest —"
exec "$PY" -m unittest discover -s tests
