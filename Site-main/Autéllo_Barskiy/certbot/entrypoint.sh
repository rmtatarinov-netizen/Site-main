#!/bin/sh
set -u

# Нормализация на случай значения вида https://example.ru/ вместо чистого домена
DOMAIN="$(printf '%s' "${DOMAIN:-}" | sed -E 's|^[Hh][Tt][Tt][Pp][Ss]?://||; s|/.*$||; s/[[:space:]]*$//')"
CERTBOT_EMAIL="$(printf '%s' "${CERTBOT_EMAIL:-}" | sed -E 's/[[:space:]]*$//')"

STAGING_ARGS=""
if [ "${CERTBOT_STAGING:-false}" = "true" ]; then
    STAGING_ARGS="--staging"
fi

CERT_PATH="/etc/letsencrypt/live/${DOMAIN}/fullchain.pem"

issue_cert() {
    certbot certonly --webroot --webroot-path=/var/www/certbot \
        --email "$CERTBOT_EMAIL" --agree-tos --no-eff-email \
        --non-interactive $STAGING_ARGS -d "$DOMAIN"
}

while true; do
    if [ -z "$DOMAIN" ] || [ -z "$CERTBOT_EMAIL" ]; then
        echo "certbot: задайте DOMAIN и CERTBOT_EMAIL в .env; повторная проверка через 1 ч" >&2
        sleep 3600
        continue
    fi

    if [ ! -f "$CERT_PATH" ]; then
        echo "certbot: сертификат для $DOMAIN не найден, запрашиваю..."
        if ! issue_cert; then
            echo "certbot: выпуск не удался (проверьте DNS и доступность порта 80); повтор через 1 ч" >&2
            sleep 3600
            continue
        fi
    fi

    # Флаг .reload в общем с nginx volume /var/www/certbot обрабатывается
    # frontend/nginx/entrypoint.sh, который делает nginx -s reload.
    certbot renew --quiet $STAGING_ARGS \
        --deploy-hook "touch /var/www/certbot/.reload" || \
        echo "certbot: renew завершился с ошибкой, повторю через 12 ч" >&2

    sleep 12h
done
