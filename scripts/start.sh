
#!/usr/bin/env bash
set -euo pipefail

if [ ! -f .env ]; then
  echo "Missing .env file."
  echo "Run: cp .env.example .env"
  exit 1
fi

docker compose up -d

echo "LimeSurvey containers started."
echo "Open: http://localhost:8080"
echo "Admin: http://localhost:8080/index.php/admin"
