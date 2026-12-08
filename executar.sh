#!/usr/bin/env bash
# Roda o projeto inteiro do zero.
# Uso: ./executar.sh            (usa usuário/host padrão do psql)
#      PGUSER=postgres PGHOST=localhost ./executar.sh
set -euo pipefail
cd "$(dirname "$0")"
DB="${DB:-ecommerce_bd2}"

psql -d postgres -tAc "SELECT 1 FROM pg_database WHERE datname = '$DB'" | grep -q 1 \
  || createdb "$DB"

for f in 01_ddl.sql 02_funcoes_triggers.sql 03_carga.sql 04_consultas.sql \
         05_indices_explain.sql 06_testes_triggers.sql; do
  echo "================ $f ================"
  psql -d "$DB" -v ON_ERROR_STOP=1 -X -f "$f"
done
