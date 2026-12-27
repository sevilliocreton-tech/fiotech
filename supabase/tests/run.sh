#!/usr/bin/env bash
# Draait alle migraties en beveiligingstests in een wegwerpdatabase (PostgreSQL 16).
set -euo pipefail
cd "$(dirname "$0")/.."
DB=${DB:-fiotech_test}
dropdb --if-exists "$DB"; createdb "$DB"
for f in tests/00_supabase_stub.sql migrations/*.sql tests/01_security_test.sql tests/02_auth_test.sql; do
  psql -q -v ON_ERROR_STOP=1 -d "$DB" -f "$f"
done
