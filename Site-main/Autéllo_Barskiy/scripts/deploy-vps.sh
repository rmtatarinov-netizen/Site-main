#!/usr/bin/env bash
# Деплой проекта на VPS с локальной машины.
# Запуск из корня проекта:
#   ./scripts/deploy-vps.sh root@212.193.191.34 new.awtomatix.ru you@example.com
#   ./scripts/deploy-vps.sh root@212.193.191.34 new.awtomatix.ru you@example.com --tls
#
# --tls выпускает сертификат Let's Encrypt и включает HTTPS (только когда A-запись DOMAIN уже указывает на VPS).
set -euo pipefail

cd "$(dirname "$0")/.."

TARGET="${1:-}"
DOMAIN="${2:-}"
CERTBOT_EMAIL="${3:-}"
WITH_TLS="${4:-}"
REMOTE_DIR="/opt/autello_barskiy"

DOMAIN="${DOMAIN:-new.awtomatix.ru}"
CERTBOT_EMAIL="${CERTBOT_EMAIL:-}"

if [ -z "$TARGET" ]; then
    echo "Использование: $0 <user@IP> [DOMAIN] [CERTBOT_EMAIL] [--tls]" >&2
    echo "  Без --tls деплоит сайт по HTTP (email необязателен). С --tls нужны DOMAIN и CERTBOT_EMAIL." >&2
    exit 1
fi
if [ "$WITH_TLS" = "--tls" ] && [ -z "$CERTBOT_EMAIL" ]; then
    echo "Ошибка: для выпуска сертификата (--tls) укажите CERTBOT_EMAIL третьим аргументом." >&2
    exit 1
fi

# Нормализация домена (на случай ввода https://...)
DOMAIN="$(printf '%s' "$DOMAIN" | sed -E 's|^[Hh][Tt][Tt][Pp][Ss]?://||; s|/.*$||; s/[[:space:]]*$//')"
SERVER_IP="${TARGET#*@}"

SSH_KEY="${SSH_KEY:-$HOME/.ssh/awtomatix_deploy_ed25519}"
SSH_OPTS=(-o ConnectTimeout=15 -o StrictHostKeyChecking=accept-new)
if [ -f "$SSH_KEY" ]; then
    SSH_OPTS+=(-i "$SSH_KEY")
fi

SUDO=""
if [[ "$TARGET" != root@* ]]; then
    SUDO="sudo -n"
fi

run_remote() {
    ssh "${SSH_OPTS[@]}" "$TARGET" "$@"
}

echo "==> Проверяю SSH-доступ к $TARGET..."
if ! run_remote 'true'; then
    echo "Ошибка: не удалось войти по SSH на $TARGET." >&2
    echo "Проверьте ключ ($SSH_KEY) или добавьте публичный ключ на сервер." >&2
    exit 1
fi

if [ -n "$SUDO" ]; then
    if ! run_remote "$SUDO true"; then
        echo "Ошибка: пользователь на сервере должен иметь sudo без пароля (или подключайтесь как root)." >&2
        exit 1
    fi
fi

echo "==> Подготавливаю сервер (Docker, UFW, каталог $REMOTE_DIR)..."
scp "${SSH_OPTS[@]}" scripts/server-setup.sh "$TARGET:/tmp/autello-server-setup.sh"
run_remote "$SUDO bash /tmp/autello-server-setup.sh && rm -f /tmp/autello-server-setup.sh"
run_remote "$SUDO mkdir -p $REMOTE_DIR && $SUDO chown -R \$(id -u):\$(id -g) $REMOTE_DIR"

echo "==> Синхронизирую файлы проекта (локальные секреты НЕ копируются)..."
rsync -az --delete \
    --exclude='.env' \
    --exclude='.env.*' \
    --exclude='registry/auth/' \
    --exclude='.git' \
    --exclude='__pycache__' \
    --exclude='*.pyc' \
    -e "ssh ${SSH_OPTS[*]}" \
    ./ "$TARGET:$REMOTE_DIR/"

echo "==> Создаю/обновляю .env и htpasswd на сервере (пароли БД сохраняются при повторных деплоях)..."
# Передаём Telegram-переменные, если они заполнены в локальном .env
LOCAL_TG_TOKEN="$(sed -n 's/^TELEGRAM_BOT_TOKEN=//p' .env | tail -n1 || true)"
LOCAL_TG_CHAT="$(sed -n 's/^TELEGRAM_CHAT_ID=//p' .env | tail -n1 || true)"

ssh "${SSH_OPTS[@]}" "$TARGET" \
    "sudo python3 - '$DOMAIN' '$CERTBOT_EMAIL' '$LOCAL_TG_TOKEN' '$LOCAL_TG_CHAT' '$REMOTE_DIR' <<'PY'
import secrets, subprocess, sys
from pathlib import Path

domain, email, tg_token, tg_chat, remote_dir = sys.argv[1:6]
env_path = Path(remote_dir) / '.env'
auth_path = Path(remote_dir) / 'registry' / 'auth' / 'htpasswd'

existing = {}
if env_path.exists():
    for line in env_path.read_text().splitlines():
        if '=' in line and not line.lstrip().startswith('#'):
            k, v = line.split('=', 1)
            existing[k] = v

existing['POSTGRES_USER'] = existing.get('POSTGRES_USER') or 'autello'
existing['POSTGRES_DB'] = existing.get('POSTGRES_DB') or 'autello'
existing['POSTGRES_PASSWORD'] = existing.get('POSTGRES_PASSWORD') or secrets.token_hex(24)
existing['PGADMIN_DEFAULT_EMAIL'] = existing.get('PGADMIN_DEFAULT_EMAIL') or f'admin@{domain}'
existing['PGADMIN_DEFAULT_PASSWORD'] = existing.get('PGADMIN_DEFAULT_PASSWORD') or secrets.token_hex(24)
existing['PGADMIN_PORT'] = existing.get('PGADMIN_PORT') or '5079'
existing['NGINX_PORT'] = '80'
existing['NGINX_HTTPS_PORT'] = '443'
existing['REGISTRY_PORT'] = '5083'
existing['REGISTRY_USER'] = existing.get('REGISTRY_USER') or 'admin'
existing['REGISTRY_PASSWORD'] = existing.get('REGISTRY_PASSWORD') or secrets.token_hex(24)
existing['REGISTRY_AUTH_HTPASSWD_REALM'] = 'Autello Registry'
existing['DOMAIN'] = domain
if email:
    existing['CERTBOT_EMAIL'] = email
else:
    existing.setdefault('CERTBOT_EMAIL', '')
existing['CERTBOT_STAGING'] = 'false'
existing.setdefault('RATE_LIMIT_PER_MINUTE', '5')
existing.setdefault('BACKUP_RETENTION_DAYS', '14')
existing.setdefault('BACKUP_INTERVAL_SECONDS', '86400')
if tg_token:
    existing['TELEGRAM_BOT_TOKEN'] = tg_token
if tg_chat:
    existing['TELEGRAM_CHAT_ID'] = tg_chat

env_path.write_text('\n'.join(f'{k}={v}' for k, v in existing.items()) + '\n')
env_path.chmod(0o600)

password = existing['REGISTRY_PASSWORD'].encode('utf-8')
try:
    import bcrypt
    hashed = bcrypt.hashpw(password, bcrypt.gensalt()).decode('ascii').replace(chr(36) + '2b' + chr(36), chr(36) + '2y' + chr(36), 1)
except ImportError:
    hashed = subprocess.check_output(['openssl', 'passwd', '-apr1', '-stdin'], input=password).decode('ascii').strip()
auth_path.parent.mkdir(parents=True, exist_ok=True)
auth_path.write_text(existing['REGISTRY_USER'] + ':' + hashed + '\n', encoding='utf-8')
auth_path.chmod(0o600)
PY"

echo "==> Собираю и запускаю сайт..."
# Если сертификат для DOMAIN уже выпущен — сохраняем HTTPS-конфигурацию при обновлении
run_remote "cd $REMOTE_DIR && \
    if $SUDO docker compose --profile tls run --rm --no-deps --entrypoint test certbot -f /etc/letsencrypt/live/$DOMAIN/fullchain.pem >/dev/null 2>&1; then \
        DOMAIN='$DOMAIN' $SUDO docker compose -f docker-compose.yml -f docker-compose.tls.yml up -d --build postgres backend backup nginx; \
    else \
        $SUDO docker compose up -d --build postgres backend backup nginx; \
    fi"
run_remote "sleep 4 && curl -fsS http://127.0.0.1/api/health" && echo

if [ "$WITH_TLS" = "--tls" ]; then
    echo "==> Проверяю DNS A-запись $DOMAIN перед выпуском сертификата..."
    A_RECORDS="$(python3 -c "import socket; print(' '.join(sorted({x[4][0] for x in socket.getaddrinfo('$DOMAIN', 80, socket.AF_INET)})))" 2>/dev/null || true)"
    echo "A-записи $DOMAIN: ${A_RECORDS:-<не найдены>}"
    case " $A_RECORDS " in
        *" $SERVER_IP "*) ;;
        *)
            echo "Ошибка: A-запись $DOMAIN не указывает на $SERVER_IP." >&2
            echo "Создайте A-запись у DNS-хостера и повторите команду с --tls." >&2
            exit 1
            ;;
    esac

    echo "==> Выпускаю сертификат Let's Encrypt и включаю HTTPS..."
    run_remote "cd $REMOTE_DIR && $SUDO ./scripts/tls-init.sh"
    curl -fsSI "https://${DOMAIN}/" --resolve "${DOMAIN}:443:${SERVER_IP}" | head -n 5 || true
fi

echo "==> Деплой завершён: $TARGET ($DOMAIN)"
