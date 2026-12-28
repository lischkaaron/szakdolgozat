#!/bin/sh
# A konténer indulásakor lefuttatja a migrációkat (idempotens: ami már lefutott,
# azt kihagyja), majd elindítja az API-t. RUN_MIGRATIONS=false esetén kimarad.
set -e

if [ "${RUN_MIGRATIONS:-true}" = "true" ]; then
  npm run migrate
fi

exec node src/index.js
