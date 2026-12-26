#!/bin/sh
set -eu

if [ "$#" -ne 2 ]; then
    echo "Usage: $0 <username> <password>" >&2
    exit 1
fi

USERNAME=$1
PASSWORD=$2
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
AUTH_DIR="$SCRIPT_DIR/auth"
AUTH_FILE="$AUTH_DIR/htpasswd"

mkdir -p "$AUTH_DIR"

if command -v htpasswd >/dev/null 2>&1; then
    if [ -s "$AUTH_FILE" ]; then
        htpasswd -Bb "$AUTH_FILE" "$USERNAME" "$PASSWORD"
    elif [ -f "$AUTH_FILE" ]; then
        htpasswd -Bb "$AUTH_FILE" "$USERNAME" "$PASSWORD"
    else
        htpasswd -Bbc "$AUTH_FILE" "$USERNAME" "$PASSWORD"
    fi
elif command -v python3 >/dev/null 2>&1 && python3 -c 'import bcrypt' >/dev/null 2>&1; then
    CREATE_USER_NAME="$USERNAME" CREATE_USER_PASSWORD="$PASSWORD" python3 - "$AUTH_FILE" <<'PY'
import os
import sys
from pathlib import Path

import bcrypt

path = Path(sys.argv[1])
username = os.environ["CREATE_USER_NAME"]
password = os.environ["CREATE_USER_PASSWORD"]

if not username or any(char in username for char in (":", "\n", "\r")):
    raise SystemExit("invalid username")

password_hash = bcrypt.hashpw(
    password.encode("utf-8"), bcrypt.gensalt()
).decode("ascii").replace("$2b$", "$2y$", 1)

entries = []
if path.exists():
    for line in path.read_text(encoding="utf-8").splitlines():
        if line and not line.startswith(username + ":"):
            entries.append(line)

entries.append(username + ":" + password_hash)
path.write_text("\n".join(entries) + "\n", encoding="utf-8")
path.chmod(0o600)
PY
else
    echo "htpasswd or python3 with bcrypt is required" >&2
    exit 1
fi
