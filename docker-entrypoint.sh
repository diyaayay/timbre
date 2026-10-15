#!/bin/sh
# Runs as root only long enough to make the mounted volume writable by the
# unprivileged user, then drops privileges. Hosts mount volumes root-owned;
# without this the release cannot create the SQLite file.
set -e
if [ "$(id -u)" = "0" ]; then
  mkdir -p "$(dirname "${DATABASE_PATH:-/data/timbre.db}")"
  chown -R app:app "$(dirname "${DATABASE_PATH:-/data/timbre.db}")"
  exec gosu app "$@"
fi
exec "$@"
