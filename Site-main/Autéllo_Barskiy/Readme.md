# Autéllo_Barskiy

Docker Compose-инфраструктура для проекта **Autéllo_Barskiy**.

## Что включено

| Сервис | Назначение | Адрес / порт |
| --- | --- | --- |
| `nginx` | Раздача статического сайта и reverse proxy для `/api/` | `${NGINX_PORT:-80}:80`, обычно `http://127.0.0.1` |
| `backend` | FastAPI + SQLAlchemy, приём заявок в PostgreSQL; образ собирается локально из `./backend` | Внутренний `backend:8000`; порт на хост не публикуется |
| `postgres` | PostgreSQL 16 | Внутренний `postgres:5432`; порт на хост не публикуется |
| `backup` | Ежедневный `pg_dump` в сжатом виде с хранением 14 дней | Внутренняя сеть `backend`, volume `postgres_backups` |
| `pgadmin` | Администрирование PostgreSQL | `127.0.0.1:${PGADMIN_PORT:-5079}:80`, `http://127.0.0.1:5079/login` |
| `registry` | Локальный Docker Registry 2 с bcrypt/htpasswd-аутентификацией | `127.0.0.1:${REGISTRY_PORT:-5083}:5000`, `127.0.0.1:5083` |
| `watchtower` | Автообновление только контейнеров с label `com.centurylinklabs.watchtower.enable=true` | Отдельный admin-контейнер; порт наружу не публикуется |
| `certbot` | Выпуск и автообновление сертификата Let's Encrypt (профиль `tls`, включается вместе с `docker-compose.tls.yml` или через `scripts/tls-init.sh`) | Внутренняя сеть `frontend`, volumes `certbot_conf`, `certbot_www` |

Сайт **подключён**: `http://127.0.0.1/` отдаёт лендинг Autéllo_Barskiy с формой заявки. Форма отправляет данные на `POST /api/leads` через Nginx; backend записывает заявку в PostgreSQL. Backend доступен только из Docker-сети, напрямую с хоста его порт не открыт.

## Требования

- Docker Engine;
- Docker Compose plugin (`docker compose`, не только `docker-compose`);
- права на работу с Docker-сокетом;
- `htpasswd` (Apache) **или** Python 3 с модулем `bcrypt` для повторного запуска `registry/create-user.sh`.

На Ubuntu 22.04/24.04 достаточно установленного Docker Compose plugin. Отдельный `docker-compose`, если он установлен, не обязателен.

## Быстрый запуск

```bash
cd "/home/mluser/Документы/Site/Autéllo_Barskiy"
docker compose up -d --build
docker compose ps
```

Первый запуск собирает образы `backend` (из `./backend`) и `backup` (из `./backup`) локально. Локальный Registry для работы сайта не требуется и используется только для ручных экспериментов с образами. Повторный `docker compose up -d` безопасен: уже запущенные контейнеры не пересоздаются без изменений.

Просмотр логов:

```bash
docker compose logs -f
docker compose logs -f pgadmin
docker compose logs -f registry
```

Остановка без удаления данных:

```bash
docker compose stop
```

Перезапуск:

```bash
docker compose restart
```

Повторный запуск после остановки:

```bash
docker compose up -d
```

Полное удаление контейнеров и сетей **с сохранением volumes**:

```bash
docker compose down
```

> `docker compose down -v` удалит volumes: данные PostgreSQL, pgAdmin, registry и содержимое registry. Используйте только при осознанном удалении данных.

## Файл `.env`

Конфигурация лежит в `.env`. Пароли и другие secrets **не дублировать** в `docker-compose.yml`, `Readme.md`, git, логах или чате. Файл `.env` не коммитить. При создании проекта ему выставлены права `600`.

Основные переменные:

| Переменная | Назначение |
| --- | --- |
| `POSTGRES_USER` | Пользователь PostgreSQL |
| `POSTGRES_PASSWORD` | Пароль PostgreSQL |
| `POSTGRES_DB` | Имя основной базы данных |
| `PGADMIN_DEFAULT_EMAIL` | Email для входа в pgAdmin |
| `PGADMIN_DEFAULT_PASSWORD` | Пароль для входа в pgAdmin |
| `PGADMIN_PORT` | Host-порт pgAdmin, по умолчанию `5079` |
| `NGINX_PORT` | Host-порт Nginx (HTTP), по умолчанию `80` |
| `NGINX_HTTPS_PORT` | Host-порт Nginx (HTTPS) при включённом TLS, по умолчанию `443` (необязательно) |
| `DOMAIN` | Домен сайта для HTTPS и `server_name` — чистый домен без `https://` (`awtomatix.ru`) |
| `CERTBOT_EMAIL` | Email для регистрации в Let's Encrypt (уведомления об истечении сертификата) |
| `CERTBOT_STAGING` | `true` — использовать тестовое окружение Let's Encrypt (staging) в контейнере `certbot`, по умолчанию `false` (необязательно) |
| `REGISTRY_PORT` | Host-порт registry, по умолчанию `5083` |
| `REGISTRY_USER` | Имя пользователя registry; в текущем проекте `admin` |
| `REGISTRY_PASSWORD` | Пароль registry, добавленный в `registry/auth/htpasswd` |
| `REGISTRY_AUTH_HTPASSWD_REALM` | Realm registry-аутентификации |
| `BACKEND_IMAGE` | Имя собираемого образа backend, по умолчанию `autello_barskiy-backend:latest` (необязательно) |
| `RATE_LIMIT_PER_MINUTE` | Лимит `POST /api/leads` с одного IP в минуту, по умолчанию `5` (необязательно) |
| `TELEGRAM_BOT_TOKEN` | Токен Telegram-бота для уведомлений о новых заявках (необязательно) |
| `TELEGRAM_CHAT_ID` | ID чата Telegram для уведомлений (необязательно) |
| `TELEGRAM_API_IP` | IP, на который `extra_hosts` контейнера backend направляет `api.telegram.org`, по умолчанию `149.154.167.220` (нужен, когда DNS отдаёт недоступный у хостера `149.154.166.110`) |

Telegram-уведомление отправляется в фоновом потоке после записи заявки в БД и по ТЗ содержит **только номер заявки, время (UTC) и UTM-источник** — без имени, контакта и комментария клиента (персональные данные не покидают сервер). Сбой отправки в Telegram не влияет на сохранение заявки: пишется warning в лог backend.

Значения секретов не приводятся здесь. Читать их можно только локально из `.env`, не выводя в общий лог.

## pgAdmin

1. Открыть `http://127.0.0.1:5079/login`.
2. Войти с `PGADMIN_DEFAULT_EMAIL` и `PGADMIN_DEFAULT_PASSWORD` из `.env`.
3. **Create new server**.
4. На вкладке **Connection** указать:

| Поле | Значение |
| --- | --- |
| Host name/address | `postgres` |
| Port | `5432` |
| Maintenance database | значение `POSTGRES_DB`, обычно `autello` |
| Username | значение `POSTGRES_USER` |
| Password | значение `POSTGRES_PASSWORD` |

`POSTGRES_DB=autello` и `POSTGRES_USER=autello` могут отличаться; источником истины является `.env`. Пароль PostgreSQL для pgAdmin — `POSTGRES_PASSWORD`, **не** `PGADMIN_DEFAULT_PASSWORD`.

## Docker Registry

Основные endpoints:

```text
http://127.0.0.1:5083/v2/
http://127.0.0.1:5083/v2/_catalog
```

Без авторизации registry возвращает `401`. С валидным `docker login` `/v2/_catalog` возвращает `200`.

Локальный вход:

```bash
docker login 127.0.0.1:5083 -u admin
```

Пароль запросит Docker; вводите `REGISTRY_PASSWORD` из `.env`. Не используйте `docker login -p`, чтобы не сохранить пароль в shell history.

Пример push/pull:

```bash
docker tag my-image:latest 127.0.0.1:5083/my-image:latest
docker push 127.0.0.1:5083/my-image:latest
docker pull 127.0.0.1:5083/my-image:latest
```

Пользователь `admin`, совпадающий с `REGISTRY_USER`, уже создан в `registry/auth/htpasswd`. Добавить или обновить пользователя можно скриптом:

```bash
./registry/create-user.sh <username> <password>
```

Запускать скрипт из корня проекта. Не передавайте реальный пароль в общий лог или shell history; защитите его при использовании. Скрипт обновляет только указанного пользователя, сохраняя остальные записи, если они есть.

Файлы `.env`, `registry/auth/htpasswd`, registry data и pgAdmin/PostgreSQL volumes не включать в публичный архив или git.

### Доступ с других машин

Порты pgAdmin (`5079`) и registry (`5083`) привязаны к `127.0.0.1` и недоступны снаружи напрямую. Безопасный способ доступа с рабочей машины — SSH-туннель:

```bash
ssh -L 5079:127.0.0.1:5079 -L 5083:127.0.0.1:5083 <USER>@<SERVER_IP>
```

После этого pgAdmin открывается на `http://127.0.0.1:5079/login`, а Docker-клиент работает с локальным `127.0.0.1:5083` (push/pull через туннель, `docker login 127.0.0.1:5083 -u admin`).

Если registry нужно публиковать наружу напрямую, потребуется вернуть bind на `0.0.0.0`, открыть firewall и настроить **HTTPS/TLS reverse proxy** (при HTTP клиентская машина должна иметь запись в Docker `insecure-registries`).

## Сайт, API и публикация

Frontend — статический лендинг (`frontend/site`: `index.html`, `styles.css`, `app.js`) без Node.js и сборки. Nginx монтирует его в `/usr/share/nginx/html` и использует `frontend/nginx/default.conf`:

- `location /` — раздача статики, `location = /index.html` без кэширования;
- `location /api/` — прокси на `http://backend:8000` с передачей `X-Real-IP`, `X-Forwarded-For`, `X-Forwarded-Proto`;
- базовые security-заголовки, включая CSP без inline-скриптов и стилей.

Backend (`backend/`, FastAPI + SQLAlchemy + psycopg 3):

| Метод | Путь | Назначение |
| --- | --- | --- |
| `GET` | `/api/health` | Живость сервиса и проверка `SELECT 1` в PostgreSQL (`503`, если БД недоступна) |
| `POST` | `/api/leads` | Валидация и запись заявки в таблицу `leads` → `201 {"ok": true, "id": ...}` |

Поля заявки: `name`, `contact` (email или телефон), `contact_method` (`phone`, `email`, `telegram`, `whatsapp`), `business_info`, `budget`, `comment`, скрытое поле `website` (honeypot) и объект `metrics` (UTM-метки, `referrer`, `landing_url`, `language`, `screen_resolution`, `viewport_resolution`, `user_agent`, `form_fill_ms`). Публичного чтения заявок нет. Таблица `leads` создаётся при старте backend; backend запускается от непривилегированного пользователя и ожидает готовность PostgreSQL при старте.

Защита: валидация Pydantic (`422`), honeypot (бот получает `201` без записи), лимит `POST /api/leads` с одного IP в минуту (`429`, по умолчанию `5`; задаётся `RATE_LIMIT_PER_MINUTE`), ограничение длин полей. IP клиента берётся из `X-Real-IP`, который Nginx всегда перезаписывает на `$remote_addr`.

Для публикации в production осталось:

1. заполнить `CERTBOT_EMAIL` в `.env` (`DOMAIN` уже задан: `awtomatix.ru`, в формате чистого домена без `https://`) и убедиться, что A-запись домена указывает на IP сервера, а порты `80` и `443` открыты снаружи;
2. запустить `./scripts/tls-init.sh` — скрипт выпустит сертификат Let's Encrypt и переведёт Nginx на HTTPS (см. ниже раздел **HTTPS / TLS**);
3. ~~ограничить доступ к pgAdmin (`5079`) и registry (`5083`)~~ — **сделано**: оба порта привязаны к `127.0.0.1` в `docker-compose.yml` (доступ снаружи через SSH-туннель);
4. применить `sudo ./scripts/firewall.sh` на боевом хосте (политика UFW: входящие по умолчанию запрещены, открыты SSH, `80` и `443`). Учтите: Docker-публикации `-p` обходят обычные правила UFW `INPUT`;
5. при указании реальных контактов заменить заглушки в `frontend/site/index.html` (телефон, email).

### HTTPS / TLS (Let's Encrypt)

Конфигурация TLS собрана, но сертификат **пока не выпущен** (нужен заполненный `CERTBOT_EMAIL` и доступность домена снаружи). Состав:

- `frontend/nginx/default.conf` — обычный HTTP-режим (используется по умолчанию): отдача сайта, `/api/`, ACME-запросы `/.well-known/acme-challenge/` из общего volume `certbot_www`. Порт 443 не занимается, сертификат для старта не нужен;
- `frontend/nginx/default.conf.template` — HTTPS-шаблон для профиля с сертификатом: редирект `80 → 443` (кроме ACME-проверок), `443` с `http2`, TLSv1.2/1.3, HSTS, CSP и остальные security-заголовки, `Cache-Control: no-store` для `/index.html`. `${DOMAIN}` подставляется через официальный envsubst Nginx (`NGINX_ENVSUBST_FILTER=DOMAIN`, остальные `$переменные` не трогаются);
- `frontend/nginx/entrypoint.sh` — обёртка для HTTPS-режима: запускает штатный nginx, следит за файлом-флагом `/var/www/certbot/.reload` и делает `nginx -s reload` (с предварительным `nginx -t`), корректно обрабатывает `SIGQUIT`/`SIGTERM`;
- `docker-compose.tls.yml` — override поверх основного compose: пробрасывает `443` (`${NGINX_HTTPS_PORT:-443}`), подключает шаблон и `certbot_conf`, монтирует `entrypoint.sh` и даёт `certbot` права записи в `certbot_www`;
- `certbot/entrypoint.sh` — фоновый сервис профиля `tls`: при отсутствии сертификата запрашивает его (при ошибке повторяет раз в час, не падая в crash-loop), далее раз в 12 часов делает `certbot renew --quiet --deploy-hook "touch /var/www/certbot/.reload"`. Поддерживает `CERTBOT_STAGING=true`;
- `scripts/tls-init.sh` — автоматическая первичная настройка (решена проблема «курицы и яйца»: сертификат выпускается, пока nginx работает в HTTP-режиме, затем nginx переключается на HTTPS).

Порядок первого включения:

```bash
# 1. В .env указать DOMAIN (без https://) и CERTBOT_EMAIL; DNS A-запись -> IP сервера, открыть 80 и 443.
# 2. (необязательно) Проверить схему на тестовом окружении Let's Encrypt (без лимитов, сертификат недоверенный):
#    ./scripts/tls-init.sh --staging
#    Для продления staging-сертификата в фоне дополнительно: CERTBOT_STAGING=true в .env.
# 3. Боевой выпуск и переключение на HTTPS:
./scripts/tls-init.sh
```

Проверка после переключения: `https://awtomatix.ru/` (замок, HSTS, HTTP/2), редирект `http://` → `https://`, `/api/health`. Откат на HTTP-режим: `docker compose up -d --force-recreate nginx` (без файла `docker-compose.tls.yml`) и `docker compose --profile tls stop certbot`.

### Деплой на VPS и поэтапное переключение домена

> Полная пошаговая инструкция «с нуля и в одиночку» со всеми командами, проверками заявок/бэкапов и разбором ошибок лежит в отдельном файле **[`DEPLOY_GUIDE_RU.md`](DEPLOY_GUIDE_RU.md)**.

Боевой сервер: **`212.193.191.34`** (Ubuntu 26.04, 1 ГБ RAM + 2 ГБ swap, Docker 29 / Compose 2.40 из репозитория Ubuntu, UFW активен: открыты только 22, 80, 443). Эта машина остаётся dev-стендом. На текущем IP `awtomatix.ru` (`151.248.120.236`) работает старый сайт — DNS основного домена переключаем только после проверки нового на поддомене.

**Текущий статус на VPS:** переезд на основной домен **завершён**. `https://awtomatix.ru/` и `https://www.awtomatix.ru/` работают на боевом сервере `212.193.191.34` (DNS `A` → `212.193.191.34`, `AAAA` удалена, публичный DoH подтверждает). Сертификат Let's Encrypt выпущен сразу на оба имени (`SAN: awtomatix.ru, www.awtomatix.ru`, до 2027-03-23), фоновый `certbot` автообновления работает. Редирект HTTP→HTTPS `301`, HTTP/2, HSTS/CSP на месте. Запущены `postgres`, `backend` (healthy), `backup` (дампы создаются), `nginx` (HTTPS через `docker-compose.tls.yml`) и `certbot`. Контакты реальные (`+7 (912) 268-55-66`, `sale@awtomatix.ru`). Тестовые заявки прошли (`201`), уведомления в Telegram доходят (`TELEGRAM_API_IP=149.154.167.220`), тестовые строки из БД удалены.

Поддомен `new.awtomatix.ru` использовался для проверки до переезда. Сейчас его A-запись можно удалить в DNS (либо оставить: открывается тот же сайт, но HTTPS-блок Nginx один и отдаёт сертификат основного домена, поэтому браузер на `new` может показать предупреждение об имени сертификата; автообновление сертификата `new` при этом продолжает работать).

> **Нюанс с локальным VPN (`happ-xray`).** Если на рабочей машине включён TUN-VPN с default-маршрутом через `happ-xray`, SSH к VPS уходит в VPN и виснет на баннере. Чтобы пустить трафик к IP сервера напрямую через роутер:
> ```bash
> sudo ip route replace 212.193.191.34/32 via 192.168.31.1 dev enp6s0
> ```
> Маршрут живёт до перезагрузки или перезапуска сети (для удаления: `sudo ip route del 212.193.191.34/32`).

#### Шаг 1. Ключ SSH

Используется ключ `~/.ssh/awtomatix_deploy_ed25519` (пользователь `root` либо sudo-пользователь без пароля на `sudo`). Если ключ ещё не на сервере, выполнить локально (понадобится пароль root из панели хостера):

```bash
ssh-copy-id -i ~/.ssh/awtomatix_deploy_ed25519.pub root@212.193.191.34
```

#### Шаг 2. DNS для тестового поддомена

В панели DNS-хостера `awtomatix.ru` создать **только** A-запись:

| Тип | Имя | Значение |
| --- | --- | --- |
| `A` | `new` | `212.193.191.34` |

AAAA-запись для `new` **не создавать** (иначе Let's Encrypt и браузеры будут идти по IPv6). Записи `@`, `www` и существующую AAAA пока не трогать.

#### Шаг 3. Первый деплой на VPS и выпуск HTTPS на поддомен

Из корня проекта на этой машине (вписав реальный email для Let's Encrypt):

```bash
./scripts/deploy-vps.sh root@212.193.191.34 new.awtomatix.ru EMAIL_ДЛЯ_LETS_ENCRYPT --tls
```

Скрипт:
- поставит на VPS Docker + Compose plugin и настроит UFW (открыты только SSH-порт подключения, 80 и 443);
- синхронизирует код в `/opt/autello_barskiy` (локальный `.env` не копируется);
- создаст серверный `/opt/autello_barskiy/.env` со свежими случайными паролями PostgreSQL и pgAdmin (при повторных деплоях пароли БД не меняются; непустые `TELEGRAM_BOT_TOKEN`/`TELEGRAM_CHAT_ID` переносятся из локального `.env`);
- запустит только сервисы сайта: `postgres`, `backend`, `backup`, `nginx` (pgAdmin, registry и watchtower на VPS по умолчанию не стартуют);
- проверит, что A-запись `DOMAIN` указывает на IP сервера, выпустит сертификат через `scripts/tls-init.sh` и переключит Nginx на HTTPS.

Проверка: `https://new.awtomatix.ru/` открывается с валидным сертификатом, тестовая заявка через форму попадает в БД. Перед переключением основного домена заменить в `frontend/site/index.html` заглушки телефона/email и задеплоить повторно.

#### Шаг 4. Переключение основного домена `awtomatix.ru`

1. В DNS изменить A-запись `@` на `212.193.191.34`. Существующую AAAA-запись `@` удалить, пока на VPS не настроен и не проверен IPv6 (Let's Encrypt проверяет AAAA первой, и при битом IPv6 выпуск/обновление упадёт). При необходимости добавить `www` (`A` → `212.193.191.34`).
2. На VPS обновить `DOMAIN` и повторно выпустить сертификат уже для основного домена:
   ```bash
   ssh -i ~/.ssh/awtomatix_deploy_ed25519 root@212.193.191.34
   cd /opt/autello_barskiy
   sed -i 's/^DOMAIN=.*/DOMAIN=awtomatix.ru/' .env
   ./scripts/tls-init.sh
   ```
3. Проверить `https://awtomatix.ru/`, `http://awtomatix.ru/` (301 на https) и `POST /api/leads`. Сертификат для `new.awtomatix.ru` останется в volume и будет автоматически продлеваться вместе с основным.

**Быстрый откат:** вернуть A-запись `@` на `151.248.120.236` у DNS-хостера (TTL обычно 300–3600 с).

Обновление кода на уже настроенном VPS — та же команда `deploy-vps.sh` (без `--tls`). Если сертификат для `DOMAIN` уже выпущен, скрипт сам пересоздаст `nginx` с HTTPS-конфигурацией (`docker-compose.tls.yml`), не сбрасывая сайт на HTTP.

## Структура

```text
Autéllo_Barskiy/
├── docker-compose.yml
├── docker-compose.tls.yml
├── .env
├── Readme.md
├── frontend/
│   ├── site/
│   │   ├── index.html
│   │   ├── styles.css
│   │   └── app.js
│   └── nginx/
│       ├── default.conf
│       ├── default.conf.template
│       └── entrypoint.sh
├── backend/
│   ├── Dockerfile
│   ├── requirements.txt
│   └── app/
│       ├── main.py
│       ├── config.py
│       ├── database.py
│       ├── models.py
│       └── schemas.py
├── backup/
│   ├── Dockerfile
│   └── backup.sh
├── certbot/
│   └── entrypoint.sh
├── scripts/
│   ├── firewall.sh
│   ├── tls-init.sh
│   ├── server-setup.sh
│   └── deploy-vps.sh
└── registry/
    ├── auth/
    │   └── htpasswd
    └── create-user.sh
```

## Watchtower

Включён для проектных контейнеров с label:

```text
com.centurylinklabs.watchtower.enable=true
```

Настройки:

```text
WATCHTOWER_CLEANUP=true
WATCHTOWER_LABEL_ENABLE=true
WATCHTOWER_POLL_INTERVAL=3600
DOCKER_API_VERSION=1.40
```

Контейнеры без label не обновляются. `backend` метку не получает: его образ собирается локально из `./backend`, а Watchtower пытался бы стянуть его из registry. `DOCKER_API_VERSION=1.40` задан для совместимости с Docker Snap / минимальной поддерживаемой версией API `1.40`.

## Что уже проверено

- `docker compose config --quiet` — успешно; `docker compose up -d --build` — успешно.
- Все 6 контейнеров `Up`, backend `healthy`.
- PostgreSQL: `SELECT 1;` → `1`; password auth check пройдена.
- Nginx `/` → `200`, отдаёт лендинг `Autéllo_Barskiy`; `/styles.css` и `/app.js` → `200`; security-заголовки (CSP, `X-Content-Type-Options`, `X-Frame-Options`, `Referrer-Policy`) присутствуют.
- `GET /api/health` через Nginx → `200 {"status":"ok","database":"ok"}`.
- `POST /api/leads`: валидная заявка → `201` + запись в `leads` (включая `utm_source`, `screen_resolution`, `form_fill_ms`); невалидный `contact` → `422`; заполненный honeypot `website` → `201` без записи; превышение лимита → `429`. Тестовые строки удалены.
- `127.0.0.1:8000` с хоста недоступен (backend без внешнего порта).
- pgAdmin `/login` → `200`; env совпадает с `.env`.
- Registry `/v2/_catalog`: без auth `401`, с auth `200`; `docker login` → `Login Succeeded`.
- Watchtower one-time run: `Failed=0`, `Scanned=0`, `Updated=0`; API error `client version 1.25 is too old` исправлен.
- TLS-конфигурация (без боевого сертификата, на изолированном тестовом контейнере с самоподписанным сертификатом):
  - `docker compose config --quiet` для базы и `DOMAIN=... docker compose -f docker-compose.yml -f docker-compose.tls.yml config --quiet` — успешно; `volumes: !override` корректно заменяет HTTP-конфиг шаблоном;
  - HTTP `GET /` → `301` на `https://<domain>/`; ACME-файл `/.well-known/acme-challenge/...` отдаётся по HTTP с кодом `200`;
  - HTTPS `/` → `200` (HTTP/2, HSTS, CSP), `/index.html` → `Cache-Control: no-store`, `/api/health` → `{"status":"ok","database":"ok"}`;
  - флаг `/var/www/certbot/.reload` удаляется вотчером, `nginx -s reload` проходит, контейнер продолжает отвечать;
  - graceful `docker stop` (в образе nginx `STOPSIGNAL=SIGQUIT`) после reload завершается за ~1 с (исправлен перехват `QUIT` в `frontend/nginx/entrypoint.sh`);
  - базовый стек (`docker compose up -d nginx`) после правок работает в HTTP-режиме: `/` → `200`, `/api/health` → `200`, `/index.html` → `Cache-Control: no-store`;
  - `scripts/tls-init.sh` при пустом `CERTBOT_EMAIL` выходит с кодом `1` до любых изменений в стеке. Боевой сертификат Let's Encrypt ещё не выпущен (`CERTBOT_EMAIL` не заполнен).

## Troubleshooting

```bash
docker compose ps
docker compose logs -f
docker compose config --quiet
```

Если контейнер перезапускается, смотрите `docker compose logs <service>`. Не используйте `docker compose down -v`, пока не понятно, что данные volumes нужно удалить. Не печатайте `.env`, `registry/auth/htpasswd`, `docker inspect` с env secrets или `docker compose config` с интерполированными secrets в общий лог.

> На этой машине和历史чески используется **Docker Snap** (`/var/snap/docker/common/var-lib-docker`). Параллельно запущенный системный `docker.service`/`docker.socket` (из apt) конфликтует с ним: ломает правила iptables/nftables и вызывает `permission denied` при остановке контейнеров через AppArmor. Если появились такие симптомы, проверьте `docker info --format '{{.DockerRootDir}}'` и убедитесь, что системный демон отключён (`systemctl disable --now docker.service docker.socket`), при необходимости перезапустите `snap.docker.dockerd.service` и затем выполните `docker compose up -d`.
