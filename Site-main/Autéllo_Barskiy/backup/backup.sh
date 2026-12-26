#!/bin/sh
set -u

BACKUP_DIR=${BACKUP_DIR:-/backups}
RETENTION_DAYS=${RETENTION_DAYS:-14}
INTERVAL_SECONDS=${INTERVAL_SECONDS:-86400}

mkdir -p "$BACKUP_DIR"

while true; do
    # Дожидаемся готовности PostgreSQL (до 2 минут)
    tries=0
    until PGPASSWORD="$POSTGRES_PASSWORD" pg_isready -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" -q; do
        tries=$((tries + 1))
        if [ "$tries" -ge 60 ]; then
            break
        fi
        sleep 2
    done

    timestamp=$(date -u +%Y%m%dT%H%M%SZ)
    output="$BACKUP_DIR/${POSTGRES_DB}_${timestamp}.sql.gz"
    tmp="$output.tmp"

    if PGPASSWORD="$POSTGRES_PASSWORD" pg_dump \
        -h "$POSTGRES_HOST" -U "$POSTGRES_USER" -d "$POSTGRES_DB" > "$tmp"; then
        gzip "$tmp"
        mv "$tmp.gz" "$output"
        echo "backup ok: $output"
        find "$BACKUP_DIR" -type f -name '*.sql.gz' -mtime "+$RETENTION_DAYS" -delete
        sleep "$INTERVAL_SECONDS"
    else
        rm -f "$tmp"
        echo "backup failed, retry in 5 min" >&2
        sleep 300
    fi
done
