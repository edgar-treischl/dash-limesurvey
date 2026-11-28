.PHONY: start prod-start stop rm clean

start:
	@bash scripts/start.sh

prod-start:
	docker compose -f docker-compose.yml -f docker-compose.prod.yml up -d --wait --wait-timeout 180 --no-recreate limesurvey
	docker compose -f docker-compose.yml -f docker-compose.prod.yml up -d --wait --wait-timeout 180 --no-deps caddy
	docker compose -f docker-compose.yml -f docker-compose.prod.yml exec -T caddy caddy reload --config /etc/caddy/Caddyfile --adapter caddyfile

stop:
	docker compose stop

refresh-caddy:
        docker compose -f docker-compose.yml -f docker-compose.prod.yml up -d --wait --wait-timeout 60 --no-deps --force-recreate caddy

rm:
	@echo "Warning: removing the LimeSurvey container also removes its unpersisted encryption keys."
	docker compose rm -sf

rm-all:
	@echo "Warning: removing the LimeSurvey container also removes its unpersisted encryption keys."
	docker compose -f docker-compose.yml -f docker-compose.prod.yml down

clean:
	@echo "Warning: removing containers and volumes permanently deletes the database, uploads, and encryption keys."
	docker compose down --volumes
