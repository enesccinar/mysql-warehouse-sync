SHELL := /bin/bash

.PHONY: up down restart logs pma-logs clone mysql-shell

up:
	docker compose up -d

down:
	docker compose down

restart:
	docker compose down && docker compose up -d

logs:
	docker compose logs -f --tail=200

pma-logs:
	docker logs -f phpmyadmin || true

clone:
	sudo ./scripts/clone_mysql_to_warehouse.sh

mysql-shell:
	docker exec -it mysql_db mysql -uroot -p
