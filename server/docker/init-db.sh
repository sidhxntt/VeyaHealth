#!/bin/sh
# Runs once, when the db volume is first created: a second database for tests.
set -e
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<SQL
CREATE DATABASE veyahealth_test OWNER $POSTGRES_USER;
SQL
