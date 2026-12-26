#!/usr/bin/env bash
# Первичная настройка чистого VPS (Ubuntu/Debian) под проект Autéllo_Barskiy.
# Запускается автоматически из scripts/deploy-vps.sh, либо вручную на сервере от root:
#   sudo bash scripts/server-setup.sh
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "Ошибка: запускайте от root (sudo bash scripts/server-setup.sh)." >&2
    exit 1
fi

export DEBIAN_FRONTEND=noninteractive

echo "==> Устанавливаю системные пакеты..."
apt-get update -y
apt-get install -y ca-certificates curl gnupg rsync ufw python3

echo "==> Проверяю swap (важно для сборки на VPS с 1–2 ГБ RAM)..."
if [ -z "$(swapon --noheadings --show 2>/dev/null)" ] && [ "$(awk '/MemTotal/{print $2}' /proc/meminfo)" -lt 2097152 ]; then
    fallocate -l 2G /swapfile || dd if=/dev/zero of=/swapfile bs=1M count=2048
    chmod 600 /swapfile
    mkswap /swapfile
    swapon /swapfile
    grep -q '/swapfile' /etc/fstab || echo '/swapfile none swap sw 0 0' >> /etc/fstab
fi
free -h

if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
    echo "==> Устанавливаю Docker и Compose plugin..."
    . /etc/os-release
    DISTRO_ID="${ID:-ubuntu}"
    DISTRO_CODENAME="${VERSION_CODENAME:-}"

    install_docker_distro() {
        if apt-get install -y docker.io docker-compose-v2; then
            return 0
        fi
        apt-get install -y docker.io docker-compose
    }

    install_docker_official() {
        install -m 0755 -d /etc/apt/keyrings
        curl -fsSL "https://download.docker.com/linux/${DISTRO_ID}/gpg" -o /etc/apt/keyrings/docker.asc
        chmod a+r /etc/apt/keyrings/docker.asc
        echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/${DISTRO_ID} ${DISTRO_CODENAME} stable" \
            > /etc/apt/sources.list.d/docker.list
        apt-get update -y
        apt-get install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
    }

    # Сначала пакеты из штатного репозитория ОС (на новых релизах Ubuntu лучше интеграция с AppArmor),
    # затем официальный репозиторий Docker как запасной вариант.
    if ! install_docker_distro; then
        echo "==> Пакеты репозитория ОС недоступны, ставлю официальный Docker CE..."
        rm -f /etc/apt/sources.list.d/docker.list
        install_docker_official
    fi
    apt-get clean
fi

systemctl enable --now docker
docker compose version

echo "==> Настраиваю UFW (SSH, 80, 443)..."
SSH_PORT=""
if [ -n "${SSH_CONNECTION:-}" ]; then
    SSH_PORT="$(printf '%s' "$SSH_CONNECTION" | awk '{print $4}')"
fi
if [ -z "$SSH_PORT" ] || [ "$SSH_PORT" = "0" ]; then
    SSH_PORT="22"
fi
ufw default deny incoming
ufw default allow outgoing
ufw allow "${SSH_PORT}/tcp" comment 'SSH'
ufw allow 80/tcp comment 'HTTP / ACME'
ufw allow 443/tcp comment 'HTTPS'
ufw --force enable
ufw status verbose

echo "==> Готовлю каталог /opt/autello_barskiy..."
mkdir -p /opt/autello_barskiy
TARGET_USER="${SUDO_USER:-root}"
if [ "$TARGET_USER" != "root" ]; then
    chown -R "$TARGET_USER":"$TARGET_USER" /opt/autello_barskiy
    usermod -aG docker "$TARGET_USER" || true
fi

echo "==> Базовая настройка сервера завершена."
