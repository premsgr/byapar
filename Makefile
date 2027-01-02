.DEFAULT_GOAL := help
.PHONY: help setup install install-node install-mobile run run-api run-admin set-admin mobile mobile-android-build \
        test test-node test-admin mobile-test ci-quality services-up services-down services-logs services-ps \
        docker-up docker-down docker-logs deploy db-export

-include api-node/.env
API_PORT ?= 63000
DB_PORT ?= 63005
MINIO_PORT ?= 63006

# Flutter is often installed in ~/flutter without being on PATH.
export PATH := $(PATH):$(HOME)/flutter/bin

API_NODE := api-node
ADMIN := admin
MOBILE := mobile
# What the settings page shows. The version has one source, pubspec.yaml.
APP_DEFINES = --dart-define=APP_VERSION=$(shell sed -n 's/^version: *//p' $(MOBILE)/pubspec.yaml) \
	--dart-define=SUPPORT_PHONE=$(SUPPORT_PHONE)
DB_URL = postgres://byapar:$(DB_PASSWORD)@127.0.0.1:$(DB_PORT)

export MINIO_PASSWORD
export FIREBASE_KEY
export MINIO_URL = http://127.0.0.1:$(MINIO_PORT)

help: ## Show this list
	@awk -F ':.*## ' '/^[a-z-]+:.*## /{printf "  make %-22s %s\n", $$1, $$2}' Makefile

setup: ## First time: create api-node/.env with random passwords, install, start Postgres and MinIO
	@if [ ! -f $(API_NODE)/.env ]; then \
		(umask 077; sed -e "s/^DB_PASSWORD=.*/DB_PASSWORD=$$(openssl rand -hex 24)/" \
			-e "s/^MINIO_PASSWORD=.*/MINIO_PASSWORD=$$(openssl rand -hex 24)/" $(API_NODE)/.env.example > $(API_NODE)/.env); \
		echo "✓ Created $(API_NODE)/.env"; \
	fi
	$(MAKE) install services-up

install: install-node install-mobile ## Install API and mobile dependencies

install-node:
	cd $(API_NODE) && npm install

install-mobile:
	cd $(MOBILE) && flutter pub get

run: services-up run-api ## Start Postgres and MinIO, then the API with reload on port 63000

run-api: export DATABASE_URL = $(DB_URL)/byapar
run-api: export PORT = $(API_PORT)
run-api: ## Start only the API, with reload
	cd $(API_NODE) && npm run start:dev

run-admin: export API_URL = http://127.0.0.1:$(API_PORT)
run-admin: ## Start the admin app on port 63001; the API must be running
	cd $(ADMIN) && npm start

set-admin: export DATABASE_URL = $(DB_URL)/byapar
set-admin: ## Set an admin's login and sign it out (PHONE=<10 digits> PIN=<6 digits>)
	@cd $(API_NODE) && node scripts/set-admin.ts $(PHONE) $(PIN)

mobile: ## Run the app on a phone or emulator (API_URL=, default is the emulator's host)
	cd $(MOBILE) && flutter run $(APP_DEFINES) $(if $(API_URL),--dart-define=API_URL=$(API_URL))

mobile-android-build: ## Build the release APK (API_URL=https://your-domain SUPPORT_PHONE=<10 digits, on WhatsApp>)
	@test -n "$(API_URL)" || { echo "✗ Set API_URL=https://your-domain" >&2; exit 1; }
	@echo "$(SUPPORT_PHONE)" | grep -qE '^[0-9]{10}$$' || { echo "✗ Set SUPPORT_PHONE=<10 digits>, the WhatsApp number for problems" >&2; exit 1; }
	@test -f $(MOBILE)/android/key.properties || { echo "✗ Make the signing key first: see docs/deployment.md" >&2; exit 1; }
	cd $(MOBILE) && flutter build apk $(APP_DEFINES) --dart-define=API_URL=$(API_URL)

test: test-node test-admin mobile-test ## Run all tests

test-node: export TEST_DATABASE_URL = $(DB_URL)/byapar_test
test-node: services-up ## Run the API tests in a fresh byapar_test database
	docker compose exec -T db dropdb -U byapar --if-exists --force byapar_test
	docker compose exec -T db createdb -U byapar byapar_test
	cd $(API_NODE) && npm test

test-admin: ## Run the admin app's tests
	cd $(ADMIN) && npm test

mobile-test: ## Run the Flutter tests
	cd $(MOBILE) && flutter test

ci-quality: ## Typecheck the API and analyze the app
	cd $(API_NODE) && npm run typecheck
	cd $(MOBILE) && flutter analyze

services-up: ## Start Postgres and MinIO
	docker compose up -d --wait db minio

services-down: ## Stop every container (keeps the data)
	docker compose --profile prod down

services-logs: ## Follow the Postgres and MinIO logs
	docker compose logs -f db minio

services-ps: ## List running containers
	docker compose --profile prod ps

docker-up: ## Start Postgres, MinIO and the API in containers
	docker compose up -d --build

docker-down: ## Stop the API container
	docker compose stop api

docker-logs: ## Follow the API logs
	docker compose logs -f api

deploy: ## On the server: Postgres, MinIO, the API and HTTPS (needs DOMAIN in api-node/.env)
	@test -n "$(DOMAIN)" || { echo "✗ Set DOMAIN in api-node/.env" >&2; exit 1; }
	docker compose --profile prod up -d --build

db-export: ## Save a backup in dockerServices/backups/
	./dockerServices/scripts/db-export.sh
