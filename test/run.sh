#!/usr/bin/env bash

# End-to-end check: boot Pocket ID, create data, restore it from the replicas.
#
# Usage: test/run.sh [FROM_REF]
#
#   no FROM_REF  test the image built from the working tree
#   FROM_REF     build FROM_REF (Eg. main, v0.8.0), create data, upgrade to the
#                working tree and verify that the data did not change
#
# To rehearse the upgrade of a real installation, start from a copy of its
# database instead of sample data:
#
#   DB=~/backups/pocket-id.db ENCRYPTION_KEY=... test/run.sh v0.8.0
#
# Needs docker, curl, jq, dig and sqlite3. The oldest FROM_REF is v0.4.0.

set -euo pipefail

cd "$(dirname "$0")/.."
FROM_REF=${1:-}

export PORT=${PORT:-1511} API_KEY=static-api-key-for-e2e-tests
project=pocketid-test-$PORT
new=$project:current
export IMAGE=$new
if [ -n "${DB:-}" ]; then
    : "${ENCRYPTION_KEY:?set the ENCRYPTION_KEY that belongs to DB}"
fi
export ENCRYPTION_KEY=${ENCRYPTION_KEY:-some-random-bytes}
ip() { dig +short "$1" A | grep -E '^[0-9.]+$' | head -1; }
GITHUB_IP=$(ip github.com) ASSETS_IP=$(ip release-assets.githubusercontent.com)
export GITHUB_IP ASSETS_IP

base=http://localhost:$PORT
work=$(mktemp -d)

log() { printf '==> %s\n' "$*"; }

dc() { docker compose --progress quiet -p "$project" -f docs/compose.yaml -f test/compose.yaml "$@"; }

finish() {
    status=$?
    if [ $status -ne 0 ]; then
        dc logs pocketid 2>&1 | grep -vE ' INF | INFO |level=INFO' | tail -20 || true
        echo "FAIL: ${step:-setup}"
    fi
    dc down -v || true
    docker rmi "$new" "$project:base" >/dev/null 2>&1 || true
    rm -rf "$work"
    exit $status
}
trap finish EXIT

# Starts an image, and finds out if it has the v2 or the v3 API
start() {
    export IMAGE=$1
    dc up -d
    for _ in $(seq 120); do
        if curl -sf "$base/healthz"; then
            admin=/api/admin clients=/api/admin/clients config=/api/admin/application-configuration
            if ! api GET $admin/users >/dev/null 2>&1; then
                admin=/api clients=/api/oidc/clients config=/api/application-configuration/all
            fi
            return
        fi
        [ -n "$(dc ps -q --status running pocketid)" ] || break
        sleep 1
    done
    log "$1 did not start"
    return 1
}

api() {
    local method=$1 path=$2
    shift 2
    curl -gsS --fail-with-body -X "$method" -H "X-API-KEY: $API_KEY" -H 'Content-Type: application/json' "$base$path" "$@"
}

seed() {
    local user group
    api GET "$config" | jq 'map({(.key): .value}) | add + {appName: "E2E", smtpHost: "smtp.example.com", smtpPort: "587", smtpFrom: "noreply@example.com"}' >"$work/config.json"
    api PUT "${config%/all}" -o /dev/null -d @"$work/config.json"
    user=$(api POST "$admin/users" -d '{"username":"alice","email":"alice@example.com","firstName":"Alice","lastName":"Doe","displayName":"Alice Doe","isAdmin":true}' | jq -r .id)
    api POST "$admin/users" -o /dev/null -d '{"username":"bob","email":"bob@example.com","firstName":"Bob","lastName":"Doe","displayName":"Bob Doe","isAdmin":false}'
    api PUT "$admin/custom-claims/user/$user" -o /dev/null -d '[{"key":"team","value":"infra"}]'
    group=$(api POST "$admin/user-groups" -d '{"name":"staff","friendlyName":"Staff"}' | jq -r .id)
    api PUT "$admin/user-groups/$group/users" -o /dev/null -d "{\"userIds\":[\"$user\"]}"
    client=$(api POST "$clients" -d '{"name":"App","callbackURLs":["https://app.example.com/callback"],"logoutCallbackURLs":[],"isPublic":false,"pkceEnabled":false,"credentials":{"federatedIdentities":[]}}' | jq -r .id)
    # Releases with one secret per client use the singular path
    secret=$({ api POST "$clients/$client/secrets" -d '{}' 2>/dev/null || api POST "$clients/$client/secret"; } | jq -rs 'last.secret')
}

# Prints what must stay the same, in a form that does not depend on the version
facts() {
    local id ids path='?pagination[limit]=100'
    api GET "$config" | jq -r '.[] | select(.key | IN("appName", "smtpHost", "smtpFrom", "ldapUrl")) | "config \(.key)=\(.value)"' | sort
    # The internal user of STATIC_API_KEY does not exist in v3
    api GET "$admin/users$path" | jq -c '.data[] | select(.username | startswith("static-api-user") | not) | ["user", .username, .email, .isAdmin, .disabled, ([.customClaims[]? | [.key, .value]] | sort)]' | sort
    ids=$(api GET "$admin/user-groups$path" | jq -r '.data[].id' | sort)
    for id in $ids; do
        api GET "$admin/user-groups/$id" | jq -c '["group", .name, ([.users[].username] | sort)]'
    done
    ids=$(api GET "$clients$path" | jq -r '.data[].id' | sort)
    for id in $ids; do
        api GET "$clients/$id" | jq -c '["client", .id, .name, .callbackURLs, .isPublic, .pkceEnabled]'
    done
    curl -sSf "$base/.well-known/jwks.json" | jq -cS '["signing keys", .keys]'
    if [ -n "${client:-}" ]; then
        # Any other answer means that the secret is wrong
        [ "$(curl -sS -u "$client:$secret" -d token=none "$base/api/oidc/introspect")" = '{"active":false}' ]
        echo "client secret accepted"
    fi
    ids=$(sign_in)
    echo "signed in as $ids"
}

# Signs the first admin in with a login code
sign_in() {
    local name code
    name=$(api GET "$admin/users?pagination[limit]=100" | jq -r '[.data[] | select(.isAdmin and (.disabled | not) and (.username | startswith("static-api-user") | not)) | .username] | sort | first')
    code=$(dc exec -T pocketid su-exec 1000:1000 /app/pocket-id one-time-access-token "$name" 2>/dev/null | sed -n 's|.*/lc/||p')
    [ -n "$code" ] || { echo "no login code for '$name'" >&2; return 1; }
    rm -f "$work/cookies"
    curl -sf -c "$work/cookies" -o /dev/null -X POST "$base/api/one-time-access-token/$code" ||
        curl -sSf -c "$work/cookies" -o /dev/null -X POST -H 'Content-Type: application/json' -d "{\"token\":\"$code\"}" "$base/api/one-time-access-token"
    curl -sSf -b "$work/cookies" "$base/api/users/me" | jq -r .username
}

# Stops the application, then prints the passkeys and the state of each file
stop() {
    local file
    dc stop pocketid
    rm -rf "$work/data"
    dc cp pocketid:/app/data "$work/data" >/dev/null 2>&1
    for file in pocket-id francis; do
        [ -f "$work/data/$file.db" ] || continue
        [ "$(sqlite3 -init /dev/null -batch -list -noheader "$work/data/$file.db" 'PRAGMA integrity_check')" = ok ]
    done
    sqlite3 -init /dev/null -batch -list -noheader "$work/data/pocket-id.db" \
        "SELECT 'passkey', hex(credential_id), hex(public_key) FROM webauthn_credentials ORDER BY 2"
}

# Records the state on the first call, and compares with it on the next ones
verify() {
    step=$1
    facts >"$work/now"
    stop >>"$work/now"
    if [ ! -f "$work/before" ]; then
        cp "$work/now" "$work/before"
        log "$1: recorded $(grep -c . "$work/before") facts"
    elif diff "$work/before" "$work/now"; then
        log "$1: OK"
    else
        log "$1: data changed"
        return 1
    fi
}

log "Building image from working tree"
docker build -q -t "$new" . >/dev/null
first=$new
if [ -n "$FROM_REF" ]; then
    log "Building image from $FROM_REF"
    first=$project:base
    git archive "$FROM_REF" | docker build -q -t "$first" - >/dev/null
fi

if [ -n "${DB:-}" ]; then
    # A copy of a running installation lists its instance as alive, and Pocket
    # ID refuses to start a second one for 90 seconds
    if [ -z "$(find -L "$DB" -mmin +2)" ]; then
        log "Waiting until the database copy is 2 minutes old"
        until [ -n "$(find -L "$DB" -mmin +2)" ]; do sleep 5; done
    fi
    IMAGE=$first dc create
    dc cp "$DB" pocketid:/app/data/pocket-id.db >/dev/null 2>&1
fi
step="start ${FROM_REF:-working tree}"
start "$first"
[ -n "${DB:-}" ] || seed
verify "${FROM_REF:-working tree}"

if [ -n "$FROM_REF" ]; then
    step=upgrade
    start "$new"
    verify "upgrade"
fi

step=restart
start "$new"
verify "restart"

for lost in replica1 replica2; do
    step="restore without $lost"
    dc rm -sf pocketid $lost >/dev/null 2>&1
    docker volume rm "${project}_pocketid" "${project}_$lost" >/dev/null
    start "$new"
    # Let the new replica get its first snapshot
    sleep 3
    verify "restore without $lost"
done

if [ -n "$FROM_REF" ]; then
    step="fresh install"
    dc down -v
    rm "$work/before"
    start "$new"
    seed
    verify "fresh install"
fi

log "PASS"
