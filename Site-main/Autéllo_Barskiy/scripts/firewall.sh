#!/bin/sh
# Запускать от root: sudo ./scripts/firewall.sh
# Внимание: Docker-публикации портов (-p) обходят правила UFW, поэтому
# этот скрипт задаёт базовую политику хоста, а доступ к Docker-портам
# дополнительно ограничивается привязкой в docker-compose.yml / DOCKER-USER.
set -eu

ufw default deny incoming
ufw default allow outgoing
ufw allow OpenSSH
ufw allow 80/tcp comment 'HTTP / ACME challenge'
ufw allow 443/tcp comment 'HTTPS'

# pgAdmin (5079) и registry (5083) привязаны к 127.0.0.1 в docker-compose.yml
# и доступны снаружи только через SSH-туннель, поэтому правила UFW для них не нужны.

ufw --force enable
ufw status verbose
