# 5X-UI Developer & Release Guide

## Локальная публикация release-mod

Из корня проекта запустите `./build_docker.sh --no-push` для локальной проверки linux/amd64.
Для публикации задайте `GHCR_USERNAME` и `GHCR_TOKEN` с правом `write:packages` в локальном `.env`.
Команда `./build_docker.sh` публикует в `ghcr.io/eastygh/5x-ui` тег `v<версия>-mod` и затем `latest`.
Для следующей сборки той же версии используйте `./build_docker.sh -mod2`.
Теги `v*.*.*-mod*` исключены из автоматических сборок upstream, описанных ниже.

## 1. Запуск проекта для отладки в GoLand (JetBrains)

### 1.1. Первичная настройка

Перед первым запуском:

```bash
# Клонируй репозиторий (если ещё не)
git clone https://github.com/eastygh/5x-ui.git
cd 5x-ui

# Скопируй .env с дефолтными настройками для разработки
cp .env.example .env

# Создай папку для рантайм-данных (БД, логи, бинарник xray)
mkdir x-ui

# Скачай зависимости Go
go mod download

# Собери фронтенд (см. раздел 1.3)
cd frontend
npm install
npm run build
cd ..
```

Содержимое `.env.example` (держит БД, логи и xray внутри папки `x-ui/`, чтобы ничего не утекало за пределы проекта):

```
XUI_DEBUG=true
XUI_DB_FOLDER=x-ui
XUI_LOG_FOLDER=x-ui
XUI_BIN_FOLDER=x-ui
```

Для полноценной работы в папку `x-ui/` нужно положить бинарник Xray-core и geo-файлы:

- Скачай Xray-core с [XTLS/Xray-core Releases](https://github.com/XTLS/Xray-core/releases) для своей платформы
- Переименуй бинарник:
  - macOS/Linux: `xray-linux-amd64` (или `xray-linux-arm64` для Apple Silicon)
  - Windows: `xray-windows-amd64.exe`
- Положи `geoip.dat` и `geosite.dat` туда же (из того же релиза Xray-core, либо из [Loyalsoldier/v2ray-rules-dat](https://github.com/Loyalsoldier/v2ray-rules-dat/releases))
- На Windows также нужен `wintun.dll` (есть в папке `windows_files/` или в релизе Xray)

### 1.2. Создание конфигурации запуска в GoLand

Файл `.idea/workspace.xml` в репозитории почти пустой (только базовые настройки UI). Конфигурации запуска нужно создать вручную.
Открой **Run → Edit Configurations...** и добавь **Go Build** конфигурацию:

**Конфигурация 1 — SQLite (основная, для ежедневной разработки):**

| Поле | Значение |
|------|----------|
| **Run kind** | `Package` |
| **Package path** | `github.com/eastygh/5x-ui/v3` (или оставь `Directory` и укажи корень проекта) |
| **Working directory** | `$PROJECT_DIR$` |
| **Environment** | `XUI_DEBUG=true;XUI_DB_FOLDER=x-ui;XUI_LOG_FOLDER=x-ui;XUI_BIN_FOLDER=x-ui` |
| **Go tool arguments** | (пусто) |
| **Program arguments** | (пусто — по умолчанию запускает `run` subcommand, т.е. веб-сервер) |

Флаги сборки для отладки (в поле **Go tool arguments**):
```
-tags=dev -gcflags="all=-N -l"
```
`-gcflags="all=-N -l"` отключает инлайнинг и оптимизации — нужно для корректной работы точек останова и инспекции переменных.

**Конфигурация 2 — PostgreSQL:**

Всё то же самое, но Environment:
```
XUI_DEBUG=true;XUI_LOG_FOLDER=x-ui;XUI_BIN_FOLDER=x-ui;XUI_DB_TYPE=postgres;XUI_DB_DSN=postgres://xui:xuipass@127.0.0.1:5432/xui?sslmode=disable
```

> ⚠️ Для PostgreSQL-профиля на macOS убедись, что `pg_dump` и `pg_restore` доступны в `PATH` (нужны для бэкапа/восстановления БД из панели). Если PostgreSQL установлен через Homebrew, добавь `/opt/homebrew/opt/postgresql@16/bin` в `PATH` в настройках запуска.

### 1.3. Важный порядок: фронтенд → бэкенд

Бинарник Go встраивает собранный фронтенд через `//go:embed all:dist` в `web/web.go`. Поэтому:

- **Перед первым `go build` / `go run`** обязательно выполни `cd frontend && npm run build` — иначе компиляция упадёт с ошибкой `pattern dist: no matching files found`.
- **При каждом изменении фронтенда** пересобирай его (`npm run build`) и перезапускай Go-сервер.
- **Режим HMR (hot module replacement):** если активно меняешь UI, используй Vite dev-сервер (см. раздел 1.4).

### 1.4. Разработка фронтенда с горячей перезагрузкой (HMR)

Для итеративной работы над UI удобнее использовать Vite dev-сервер:

```bash
# Терминал 1: запусти Go-бэкенд
go run .

# Терминал 2: запусти Vite dev-сервер
cd frontend && npm run dev
```

- Vite стартует на `http://localhost:5173`
- Все запросы к `/panel/*`, API, и WebSocket проксируются на Go-бэкенд (`localhost:2053`)
- Изменения в исходниках фронтенда применяются мгновенно без перезагрузки

**Важно:** Vite dev-сервер читает `webBasePath` из БД (`x-ui.db` → таблица `settings`, поле `webBasePath`) чтобы корректно формировать URL. При первом запуске дефолтное значение — `/`.

### 1.5. Отладка (debugging) в GoLand

1. Поставь точки останова (breakpoints) в нужных местах Go-кода
2. Выбери созданную конфигурацию запуска
3. Нажми **Run → Debug** (или значок жука на тулбаре)
4. Панель доступна на `http://localhost:2053` (дефолтный логин: `admin` / `admin` — потребуется сменить при первом входе)

**Отладка фронтенда:**
- Открой браузерные DevTools (F12)
- Исходники TypeScript доступны через sourcemaps (в dev-режиме Vite генерирует их автоматически)
- В GoLand можно установить **JavaScript Debug** конфигурацию с URL `http://localhost:5173/panel/` и использовать встроенный отладчик JetBrains для TypeScript

### 1.6. Переменные окружения для разработки

| Переменная | Дефолт | Назначение |
|------------|--------|------------|
| `XUI_DEBUG` | `false` | Детальные логи + Gin debug mode + раздача `/assets` с диска |
| `XUI_LOG_LEVEL` | `info` | `debug` / `info` / `notice` / `warning` / `error` |
| `XUI_DB_FOLDER` | платформозависимый | Где лежит `x-ui.db` |
| `XUI_LOG_FOLDER` | платформозависимый | Где лежит `3xui.log` |
| `XUI_BIN_FOLDER` | `bin` | Где бинарник xray, geo-файлы и `config.json` xray |
| `XUI_DB_TYPE` | `sqlite` | `postgres` для переключения на PostgreSQL |
| `XUI_DB_DSN` | — | PostgreSQL DSN при `XUI_DB_TYPE=postgres` |

---

## 2. Дополнительные плагины для GoLand

### 2.1. Обязательные

| Плагин | Зачем |
|--------|-------|
| **Go** (bundled) | Поддержка Go: автодополнение, навигация, отладчик, запуск тестов. Уже есть в GoLand из коробки. |
| **File Watchers** (bundled) | Автозапуск команд при изменении файлов — можно настроить автоформатирование через `gofmt` / `goimports`. |

### 2.2. Рекомендованные

| Плагин | Зачем |
|--------|-------|
| **.env files support** | Подсветка синтаксиса и автодополнение для `.env` файлов. В проекте активно используются `XUI_*` переменные. |
| **GitHub Actions** | Подсветка и валидация YAML для `.github/workflows/*.yml`. В проекте 6 воркфлоу (release, docker, ci, codeql и др.). |
| **Docker** (bundled) | Подсветка `Dockerfile` и `docker-compose.yml`, автодополнение. В проекте оба файла есть. |
| **SQL** / **Database Tools and SQL** (bundled) | Просмотр и запросы к SQLite/PostgreSQL прямо из IDE. Полезно для инспекции `x-ui.db` или отладки миграций GORM. |
| **TypeScript / JavaScript** (bundled) | Поддержка TypeScript для фронтенда. Включает автодополнение, проверку типов, навигацию по коду React. |
| **React** (bundled в Ultimate) | Поддержка JSX/TSX, навигация по компонентам, проверка пропсов. |
| **Prettier** | Форматирование фронтенд-кода. В проекте используется ESLint, но Prettier полезен для автоформата. |
| **Rainbow Brackets** | Подсветка парных скобок разными цветами — помогает в глубоко вложенных структурах xray-конфигов. |
| **String Manipulation** | Продвинутые операции со строками (snake_case ↔ kebab-case ↔ PascalCase). Полезно при работе с JSON-ключами конфигурации. |

### 2.3. Настройка File Watchers

В **Settings → Tools → File Watchers** можно добавить:

1. **gofmt** (форматирование Go при сохранении):
   - File type: `Go files`
   - Program: `gofmt`
   - Arguments: `-l -w $FilePath$`
   - Working directory: `$ProjectFileDir$`

2. **ESLint** (для фронтенда, опционально):
   - File type: `TypeScript JSX` + `JavaScript`
   - Program: `$ProjectFileDir$/frontend/node_modules/.bin/eslint`
   - Arguments: `--fix $FilePath$`
   - Working directory: `$ProjectFileDir$/frontend`

> **Совет:** Включи **Settings → Tools → Actions on Save** → *Reformat code* и *Optimize imports* для Go файлов — это заменит ручной вызов gofmt.

---

## 3. Сборка релизов

### 3.1. Общая схема

Релизы собираются автоматически через **GitHub Actions** (файл `.github/workflows/release.yml`). Ручная сборка повторяет те же шаги.

Процесс для каждой платформы:
1. Собрать фронтенд (`npm ci && npm run build` → `web/dist/`)
2. Собрать Go-бинарник (статическая линковка через musl для Linux, CGO для SQLite)
3. Скачать Xray-core нужной архитектуры
4. Скачать geoip.dat и geosite.dat (Loyalsoldier + Iran + Russia)
5. Упаковать всё в архив (.tar.gz для Linux, .zip для Windows)

### 3.2. Ручная сборка (macOS → Linux amd64)

Пример кросс-компиляции с macOS на Linux amd64 (статический бинарник):

```bash
# 1. Собрать фронтенд
cd frontend
npm ci
npm run build
cd ..

# 2. Кросс-компиляция Go (требуется musl toolchain)
export CGO_ENABLED=1
export GOOS=linux
export GOARCH=amd64
export CC=x86_64-linux-musl-gcc

go build -ldflags "-w -s -linkmode external -extldflags '-static'" -o x-ui main.go

# 3. Скачать Xray-core и geo-файлы
mkdir -p x-ui/bin
cd x-ui/bin
wget https://github.com/XTLS/Xray-core/releases/download/v26.6.1/Xray-linux-64.zip
unzip Xray-linux-64.zip && rm Xray-linux-64.zip
rm -f geoip.dat geosite.dat
wget https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geoip.dat
wget https://github.com/Loyalsoldier/v2ray-rules-dat/releases/latest/download/geosite.dat
wget -O geoip_IR.dat https://github.com/chocolate4u/Iran-v2ray-rules/releases/latest/download/geoip.dat
wget -O geosite_IR.dat https://github.com/chocolate4u/Iran-v2ray-rules/releases/latest/download/geosite.dat
wget -O geoip_RU.dat https://github.com/runetfreedom/russia-v2ray-rules-dat/releases/latest/download/geoip.dat
wget -O geosite_RU.dat https://github.com/runetfreedom/russia-v2ray-rules-dat/releases/latest/download/geosite.dat
mv xray xray-linux-amd64
cd ../..

# 4. Упаковать
cp x-ui x-ui/
cp x-ui.service.debian x-ui.service.arch x-ui.service.rhel x-ui/
cp x-ui.sh x-ui/
tar -zcvf x-ui-linux-amd64.tar.gz x-ui
```

### 3.3. Ручная сборка на macOS (нативная, для локального тестирования)

```bash
# 1. Фронтенд
cd frontend && npm ci && npm run build && cd ..

# 2. Бинарник (нативный, с CGO)
export CGO_ENABLED=1
go build -ldflags "-w -s" -o x-ui main.go

# Готово — бинарник x-ui в корне проекта
```

### 3.4. Сборка на Linux (нативная)

```bash
# 1. Фронтенд
cd frontend && npm ci && npm run build && cd ..

# 2. Статический бинарник (musl)
export CGO_ENABLED=1
export CC=musl-gcc
go build -ldflags "-w -s -linkmode external -extldflags '-static'" -o x-ui main.go
```

### 3.5. Сборка на Windows

Требуется MSYS2 с MinGW-w64 (см. CONTRIBUTING.md):

```powershell
# 1. Фронтенд
cd frontend
npm ci
npm run build
cd ..

# 2. Бинарник (в MSYS2 MINGW64)
$env:CGO_ENABLED = "1"
$env:GOOS = "windows"
$env:GOARCH = "amd64"
$env:CC = "x86_64-w64-mingw32-gcc"
go build -ldflags "-w -s" -o x-ui.exe main.go
```

### 3.6. Сборка Docker-образа

```bash
# Локальная сборка (как в docker.yml CI)
docker build -t 3x-ui:local .

# Или через docker compose
docker compose up -d

# Для PostgreSQL:
docker compose --profile postgres up -d
```

Docker-образ базируется на `alpine`, включает fail2ban для ограничения попыток входа. Порт: `2053`.

### 3.7. Поддерживаемые платформы (релизная матрица)

| Платформа | Архитектура | Формат |
|-----------|-------------|--------|
| Linux | `amd64`, `arm64`, `armv7`, `armv6`, `armv5`, `386`, `s390x` | `.tar.gz` |
| Windows | `amd64` | `.zip` |
| Docker | `linux/amd64`, `linux/arm64/v8`, `linux/arm/v7`, `linux/arm/v6`, `linux/386` | Docker Hub + GHCR |

### 3.8. Автоматический релиз (GitHub Actions)

Релиз запускается пушем тега версии:

```bash
git tag v3.2.9
git push origin v3.2.9
```

GitHub Actions автоматически:
1. Соберёт фронтенд и Go для всех 7 архитектур Linux + Windows
2. Скачает Xray-core v26.6.1 и geo-файлы для каждой архитектуры
3. Упакует архивы и прикрепит их к GitHub Release
4. Параллельно запустит сборку Docker-образов (multi-arch) и запушит в Docker Hub (`hsanaeii/3x-ui`) и GHCR (`ghcr.io/mhsanaei/3x-ui`)

### 3.9. CI-проверки перед PR

Перед созданием PR локально запусти те же проверки, что и CI (`.github/workflows/ci.yml`):

```bash
# Go
go build ./...
go test ./...

# Генерация кода (должна быть чистой — без изменений после генерации)
cd frontend && npm run gen && cd ..
git diff --exit-code  # не должно быть изменений

# Фронтенд
cd frontend
npm run typecheck
npm run lint
npm run test
npm run build
npm audit
cd ..
```

---

## Быстрый старт (шпаргалка)

```bash
# Первый запуск
cp .env.example .env
mkdir x-ui
cd frontend && npm install && npm run build && cd ..
# Положи xray и geo файлы в x-ui/
go run .

# Ежедневная разработка бэкенда
go run .   # http://localhost:2053, логин admin/admin

# Ежедневная разработка фронтенда
# Терминал 1: go run .
# Терминал 2: cd frontend && npm run dev   # http://localhost:5173

# Пересборка фронтенда для проверки как в продакшене
cd frontend && npm run build && cd .. && go run .
```
