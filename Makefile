.DEFAULT_GOAL := help

MISE ?= mise
DOCKER_COMPOSE ?= docker compose

.PHONY: help setup app-setup e2e-install e2e-deps e2e-db e2e-check dev server db-up db-down test precommit e2e e2e-record e2e-demo e2e-headed e2e-report

help:
	@printf '%s\n' \
	  'make setup       初回セットアップ（mise、PostgreSQL、Mix、Playwright）' \
	  'make dev         PostgreSQLとPhoenixを起動する' \
	  'make test        Elixirのテストを実行する' \
	  'make precommit   compile・format・testを実行する' \
	  'make e2e         CI設定でE2E全件を実行する' \
	  'make e2e-record  全E2Eケースを録画しながら実行する' \
	  'make e2e-demo    miyamuの正常系デモを録画する' \
	  'make e2e-headed  ブラウザーを表示してE2E全件を実行する' \
	  'make e2e-report  PlaywrightのHTMLレポートを開く' \
	  'make db-up       PostgreSQLを起動する' \
	  'make db-down     PostgreSQLを停止する'

setup:
	$(MAKE) app-setup
	$(MAKE) e2e-db
	$(MAKE) e2e-install

app-setup:
	$(MISE) install
	$(DOCKER_COMPOSE) up -d --wait postgres
	$(MISE) exec -- mix setup

e2e-install:
	cd e2e && $(MISE) exec -- npm ci
	cd e2e && $(MISE) exec -- npx playwright install --with-deps chromium

e2e-deps:
	@if [ ! -x e2e/node_modules/.bin/playwright ]; then cd e2e && $(MISE) exec -- npm ci; fi
	@browser_path=$$(cd e2e && $(MISE) exec -- node --input-type=module -e 'import { chromium } from "@playwright/test"; console.log(chromium.executablePath())'); \
	  if [ ! -x "$$browser_path" ]; then \
	    cd e2e && $(MISE) exec -- npx playwright install --with-deps chromium; \
	  elif [ "$$(uname -s)" = Linux ] && command -v ldd >/dev/null 2>&1 && ldd "$$browser_path" | grep -q 'not found'; then \
	    echo 'Chromiumの共有ライブラリが不足しています。Playwrightのシステム依存関係を確認します。'; \
	    cd e2e && $(MISE) exec -- npx playwright install --with-deps chromium; \
	  fi

e2e-db:
	$(DOCKER_COMPOSE) up -d --wait postgres
	MIX_ENV=e2e $(MISE) exec -- mix ecto.create --quiet
	MIX_ENV=e2e $(MISE) exec -- mix ecto.migrate --quiet

e2e-check:
	cd e2e && $(MISE) exec -- node scripts/check-localhost.js

dev:
	$(MAKE) app-setup
	$(MISE) exec -- mix phx.server

server: dev

db-up:
	$(DOCKER_COMPOSE) up -d --wait postgres

db-down:
	$(DOCKER_COMPOSE) down

test:
	$(MAKE) app-setup
	$(MISE) exec -- mix test

precommit:
	$(MAKE) app-setup
	$(MISE) exec -- mix precommit

e2e:
	$(MAKE) app-setup
	$(MAKE) e2e-db
	$(MAKE) e2e-deps
	$(MAKE) e2e-check
	cd e2e && E2E_RECORD_VIDEO= CI=true $(MISE) exec -- npm test

e2e-record:
	$(MAKE) app-setup
	$(MAKE) e2e-db
	$(MAKE) e2e-deps
	$(MAKE) e2e-check
	cd e2e && E2E_RECORD_VIDEO=full CI=true $(MISE) exec -- npm test

e2e-demo:
	$(MAKE) app-setup
	$(MAKE) e2e-deps
	$(MAKE) e2e-check
	cd e2e && $(MISE) exec -- npm run demo

e2e-headed:
	$(MAKE) app-setup
	$(MAKE) e2e-db
	$(MAKE) e2e-deps
	$(MAKE) e2e-check
	cd e2e && E2E_RECORD_VIDEO= $(MISE) exec -- npm run test:headed

e2e-report:
	cd e2e && $(MISE) exec -- npm run test:report
