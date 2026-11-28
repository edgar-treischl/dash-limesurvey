.PHONY: start stop rm clean

start:
	@bash scripts/start.sh

stop:
	docker compose stop

rm:
	@echo "Warning: removing the LimeSurvey container also removes its unpersisted encryption keys."
	docker compose rm -sf

clean:
	@echo "Warning: removing containers and volumes permanently deletes the database, uploads, and encryption keys."
	docker compose down --volumes
