
#!/usr/bin/env bash
set -euo pipefail

if [ ! -f .env ]; then
  echo "Missing .env file."
  echo "Run: cp .env.example .env"
  exit 1
fi

docker compose up -d --wait --wait-timeout 180
docker compose exec -T --user www-data \
  -e YII_CONSOLE_COMMANDS=/opt/limesurvey-commands \
  limesurvey php application/commands/console.php seedexample

echo "LimeSurvey containers started."
echo "Open: http://localhost:8080"
echo "Admin: http://localhost:8080/index.php/admin"
