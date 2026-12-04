#!/bin/sh
# Runs once, when the local database volume is first created (compose.yaml).
# Creates "<POSTGRES_DB>_test" with PostGIS for `swift test`; tests refuse to
# run against any database whose name does not end in "_test".
set -eu
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres <<SQL
CREATE DATABASE "${POSTGRES_DB}_test" OWNER "$POSTGRES_USER";
SQL
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "${POSTGRES_DB}_test" \
  -c "CREATE EXTENSION IF NOT EXISTS postgis;"
