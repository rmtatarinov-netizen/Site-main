#!/bin/sh
# Обертка над стандартным entrypoint nginx: следит за файлом-флагом
# /var/www/certbot/.reload (его создаёт deploy-hook certbot после renew)
# и мягко перезагружает конфигурацию nginx.
set -u

if [ "$#" -eq 0 ]; then
    set -- nginx -g 'daemon off;'
fi

/docker-entrypoint.sh "$@" &
nginx_pid=$!

watcher_pid=""
cleanup() {
    [ -n "$watcher_pid" ] && kill "$watcher_pid" 2>/dev/null
    kill -QUIT "$nginx_pid" 2>/dev/null
}
# Образ nginx задаёт STOPSIGNAL=SIGQUIT, поэтому ловим и его (иначе docker stop уйдёт в SIGKILL по таймауту).
trap cleanup TERM INT QUIT

(
    while true; do
        sleep 15 &
        wait $! 2>/dev/null || true
        if [ -f /var/www/certbot/.reload ]; then
            rm -f /var/www/certbot/.reload
            if nginx -t 2>&1; then
                nginx -s reload && echo "nginx reloaded by certbot deploy-hook" || true
            else
                echo "nginx reload skipped: config test failed" >&2
            fi
        fi
    done
) &
watcher_pid=$!

wait "$nginx_pid"
exit_code=$?
[ -n "$watcher_pid" ] && kill "$watcher_pid" 2>/dev/null
exit "$exit_code"
