#!/usr/bin/env bash
set -euo pipefail

if [ "$#" -gt 1 ]; then
  echo "Usage: sudo $0 [https://PUBLIC_IP_OR_DOMAIN]" >&2
  exit 1
fi

if [ "$#" -eq 1 ]; then
  case "$1" in
    https://?*) ;;
    *)
      echo "Provide an HTTPS URL, for example https://165.22.158.129." >&2
      exit 1
      ;;
  esac
fi

if [ "$(id -u)" -ne 0 ]; then
  echo "Run this script as root using sudo." >&2
  exit 1
fi

if ! command -v ufw >/dev/null 2>&1; then
  echo "UFW is not installed. Configure your VM's firewall manually." >&2
  exit 1
fi

ufw allow 80/tcp
ufw allow 443/tcp
ufw status

echo "This script does not enable UFW. Also allow TCP 80 and 443 in your cloud firewall."
if [ "$#" -eq 1 ]; then
  printf 'Open: %s/index.php/admin\n' "${1%/}"
else
  echo "Open your LS_PUBLIC_URL followed by /index.php/admin."
fi
