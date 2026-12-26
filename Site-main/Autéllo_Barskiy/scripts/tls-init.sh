#!/usr/bin/env bash
# Первичный выпуск Let's Encrypt и переключение Nginx на HTTPS.
# Запуск из корня проекта:
#   ./scripts/tls-init.sh            # боевой сертификат
#   ./scripts/tls-init.sh --staging  # тестовый сертификат Let's Encrypt (проверка схемы)
set -euo pipefail

cd "$(dirname "$0")/.."

STAGING=0
if [ "${1:-}" = "--staging" ]; then
    STAGING=1
fi

get_env() {
    # Читаем простую пару KEY=VALUE из .env без вывода значения в лог
    sed -n "s/^$1=//p" .env | tail -n1
}

DOMAIN="$(get_env DOMAIN)"
CERTBOT_EMAIL="$(get_env CERTBOT_EMAIL)"

# Нормализация на случай, если в .env вписали URL вида https://example.ru/ вместо чистого домена
DOMAIN="$(printf '%s' "$DOMAIN" | sed -E 's|^[Hh][Tt][Tt][Pp][Ss]?://||; s|/.*$||; s/[[:space:]]*$//')"
CERTBOT_EMAIL="$(printf '%s' "$CERTBOT_EMAIL" | sed -E 's/[[:space:]]*$//')"
NGINX_HTTPS_PORT="$(get_env NGINX_HTTPS_PORT)"
NGINX_HTTPS_PORT="${NGINX_HTTPS_PORT:-443}"

if [ -z "$DOMAIN" ] || [ -z "$CERTBOT_EMAIL" ]; then
    echo "Ошибка: заполните пустые переменные DOMAIN и/или CERTBOT_EMAIL в .env." >&2
    exit 1
fi

echo "==> Поднимаю сайт по HTTP (ACME-проверка идёт через порт 80)..."
docker compose up -d postgres backend backup nginx

echo "==> Проверяю, что nginx отвечает по HTTP..."
if ! curl -fsS -o /dev/null "http://127.0.0.1/api/health"; then
    echo "Ошибка: сайт недоступен локально по HTTP. Проверьте docker compose ps." >&2
    exit 1
fi

echo "==> Запрашиваю сертификат Let's Encrypt для $DOMAIN (staging=$STAGING)..."
STAGING_FLAG=""
if [ "$STAGING" -eq 1 ]; then
    STAGING_FLAG="--staging"
fi

# Если www.<DOMAIN> уже резолвится на тот же IP, что и основной домен — включаем его в сертификат
DOMAIN_ARGS=(-d "$DOMAIN")
if python3 - "$DOMAIN" <<'PY' >/dev/null 2>&1
import socket, sys
d = sys.argv[1]
a = {x[4][0] for x in socket.getaddrinfo(d, 80, socket.AF_INET)}
w = {x[4][0] for x in socket.getaddrinfo('www.' + d, 80, socket.AF_INET)}
sys.exit(0 if (a and w and a & w) else 1)
PY
then
    DOMAIN_ARGS+=(-d "www.$DOMAIN")
    echo "==> DNS для www.$DOMAIN совпадает с основным — добавляю его в сертификат."
fi

# --entrypoint certbot обходит фоновый цикл из certbot/entrypoint.sh
# --force-renewal гарантирует замену staging-сертификата боевым при повторном запуске без --staging
docker compose --profile tls run --rm --entrypoint certbot certbot \
    certonly --webroot --webroot-path=/var/www/certbot \
    --email "$CERTBOT_EMAIL" --agree-tos --no-eff-email \
    --non-interactive --force-renewal $STAGING_FLAG "${DOMAIN_ARGS[@]}"

echo "==> Переключаю Nginx на HTTPS (порты 80 и $NGINX_HTTPS_PORT)..."
docker compose -f docker-compose.yml -f docker-compose.tls.yml up -d --force-recreate nginx

echo "==> Запускаю фоновый контейнер автообновления certbot..."
# Не используем CERTBOT_STAGING в боевом контуре; для staging контейнер продлит тестовый сертификат
if [ "$STAGING" -eq 1 ]; then
    CERTBOT_STAGING=true docker compose --profile tls up -d certbot
else
    docker compose --profile tls up -d certbot
fi

sleep 3
docker compose ps nginx certbot
curl -fsSI "https://${DOMAIN}/" --resolve "${DOMAIN}:443:127.0.0.1" || true
echo "==> Готово. Проверка: https://$DOMAIN/"
