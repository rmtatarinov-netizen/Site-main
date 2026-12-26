#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

if [ "$(id -u)" -ne 0 ]; then
    echo "run as root" >&2
    exit 1
fi

if [ ! -f .env ]; then
    echo "missing .env" >&2
    exit 1
fi

NEW_PG="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
NEW_PGADMIN="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"
NEW_REGISTRY="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"

python3 - "$NEW_PG" "$NEW_PGADMIN" "$NEW_REGISTRY" <<'PY'
import subprocess, sys
from pathlib import Path

new_pg, new_pgadmin, new_registry = sys.argv[1:4]
path = Path('.env')
values = {}
for line in path.read_text().splitlines():
    if '=' in line and not line.lstrip().startswith('#'):
        k, v = line.split('=', 1)
        values[k] = v

values['POSTGRES_PASSWORD'] = new_pg
values['PGADMIN_DEFAULT_PASSWORD'] = new_pgadmin
values['REGISTRY_PASSWORD'] = new_registry
values['TELEGRAM_BOT_TOKEN'] = ''
values.setdefault('POSTGRES_USER', 'autello')
values.setdefault('POSTGRES_DB', 'autello')
values.setdefault('REGISTRY_USER', 'admin')
values.setdefault('REGISTRY_AUTH_HTPASSWD_REALM', 'Autello Registry')

path.write_text('\n'.join(f'{k}={v}' for k, v in values.items()) + '\n', encoding='utf-8')
path.chmod(0o600)

password = values['REGISTRY_PASSWORD'].encode('utf-8')
try:
    import bcrypt
    hashed = bcrypt.hashpw(password, bcrypt.gensalt()).decode('ascii').replace(chr(36) + '2b' + chr(36), chr(36) + '2y' + chr(36), 1)
except ImportError:
    hashed = subprocess.check_output(['openssl', 'passwd', '-apr1', '-stdin'], input=password).decode('ascii').strip()
auth = Path('registry/auth/htpasswd')
auth.parent.mkdir(parents=True, exist_ok=True)
auth.write_text(values['REGISTRY_USER'] + ':' + hashed + '\n', encoding='utf-8')
auth.chmod(0o600)
PY

eval "$(python3 -c '
import shlex
from pathlib import Path
for line in Path(".env").read_text().splitlines():
    if "=" in line and not line.lstrip().startswith("#"):
        k, v = line.split("=", 1)
        print("export " + k + "=" + shlex.quote(v))
')"

docker compose up -d --no-deps postgres

docker compose exec -T postgres psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" <<SQL
ALTER USER "$POSTGRES_USER" WITH PASSWORD '$POSTGRES_PASSWORD';
SQL

docker compose up -d --force-recreate --no-deps backend backup

docker compose rm -sf pgadmin
docker volume rm -f autello_barskiy_pgadmin_data
docker compose up -d --no-deps pgadmin

if docker compose ps --services --filter status=running | grep -qx registry; then
    docker compose up -d --force-recreate --no-deps registry
fi

sleep 4
curl -fsS http://127.0.0.1/api/health
echo
echo "PASSWORDS_ROTATED"
echo "Revoke the leaked Telegram bot token in @BotFather (/revoke) and set the new TELEGRAM_BOT_TOKEN in .env"
