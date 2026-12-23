#!/usr/bin/env sh

set -e

# Capture APP and DB_FILE from command line arguments
APP=$1
DB_FILE=$2

# Validate that both arguments are provided
if [ -z "$APP" ] || [ -z "$DB_FILE" ]; then
    echo "ERROR: Both APP and DB_FILE arguments are required" >&2
    echo "Usage: $0 <app_path> <db_file_path>"
    echo "Example: $0 /app/pocket-id /app/data/pocket-id.db"
    exit 1
fi

APP_PATH=$(dirname ${APP})
DB_PATH=$(dirname ${DB_FILE})

export REPLICA_PATH=$(basename ${APP})
export DB_FILE DB_PATH

# ensure running from APP_PATH
cd ${APP_PATH}

# running user
PUID=${PUID:-1000}
PGID=${PGID:-1000}

if [ ! -d "${DB_PATH}" ]; then
    echo "INFO: Creating database directory ${DB_PATH}..."
    mkdir -p "${DB_PATH}"
fi

echo "INFO: Ensure correct ownership of database directory..."
find "${DB_PATH}" \( ! -group "${PGID}" -o ! -user "${PUID}" \) -exec chown "${PUID}:${PGID}" {} +

echo "INFO: Attempting to restore database if missing..."
su-exec "$PUID:$PGID" litestream restore -if-db-not-exists -if-replica-exists ${DB_FILE}
# settings and sessions, stored by Pocket ID next to the main database
su-exec "$PUID:$PGID" litestream restore -if-db-not-exists -if-replica-exists ${DB_PATH}/francis.db

if [ -z "$DISABLE_REPLICATION" ]; then
    echo "INFO: Starting application using Litestream..."
    exec su-exec "$PUID:$PGID" litestream replicate -exec ${APP}
else
    echo "INFO: Replication disabled, starting application directly..."
    exec su-exec "$PUID:$PGID" ${APP}
fi
