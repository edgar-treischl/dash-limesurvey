
#!/usr/bin/env bash
set -euo pipefail

docker compose down

echo "Containers stopped. Persistent volumes preserved."
