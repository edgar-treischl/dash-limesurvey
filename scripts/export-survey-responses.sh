#!/usr/bin/env bash
set -euo pipefail
set +x
umask 077

usage() {
  cat <<'EOF'
Usage: scripts/export-survey-responses.sh BASE_URL SURVEY_ID [OUTPUT_JSON] [FORMAT]

Export responses from a survey in JSON format.

Arguments:
  BASE_URL      LimeSurvey base URL (e.g., https://165.22.158.129 or http://localhost:8080)
  SURVEY_ID     Survey ID (e.g., 447774)
  OUTPUT_JSON   Optional: save responses to this file (default: stdout)
  FORMAT        Optional: export format - json (default), csv, tsv, or xml

Example:
  scripts/export-survey-responses.sh https://165.22.158.129 447774
  scripts/export-survey-responses.sh https://165.22.158.129 447774 responses.json json
  scripts/export-survey-responses.sh http://localhost:8080 447774 responses.csv csv

Requires curl and jq. Enable JSON-RPC in LimeSurvey:
  Global settings > Interfaces > RPC interface enabled > JSON-RPC

Credentials are prompted, or read from LS_API_USER and LS_API_PASSWORD.
Use a user with survey response read permissions.

Exit codes: 0 = export complete, 1 = request/configuration failure.
EOF
}

if [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]; then
  usage
  exit 0
fi
if [ "$#" -lt 2 ] || [ "$#" -gt 4 ]; then
  usage >&2
  exit 1
fi

for tool in curl jq; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "Missing prerequisite: $tool" >&2
    exit 1
  fi
done

base_url="${1%/}"
survey_id="$2"
output="${3:-}"
format="${4:-json}"

if ! [[ "$survey_id" =~ ^[1-9][0-9]*$ ]]; then
  echo "SURVEY_ID must be a positive integer." >&2
  exit 1
fi
if ! [[ "$base_url" =~ ^https://[^/@?#]+(/[^?#]*)?$ ]] &&
  ! [[ "$base_url" =~ ^http://(localhost|127\.0\.0\.1)(:[0-9]+)?(/[^?#]*)?$ ]]; then
  echo "Use HTTPS, or HTTP on localhost/127.0.0.1 for local testing; omit URL credentials, queries and fragments." >&2
  exit 1
fi
if ! [[ "$format" =~ ^(json|csv|tsv|xml)$ ]]; then
  echo "FORMAT must be one of: json, csv, tsv, xml" >&2
  exit 1
fi
if [ -n "$output" ] && [ ! -d "$(dirname "$output")" ]; then
  echo "Output directory does not exist: $(dirname "$output")" >&2
  exit 1
fi

api_user="${LS_API_USER:-}"
api_password="${LS_API_PASSWORD:-}"
unset LS_API_USER LS_API_PASSWORD
if [ -z "$api_user" ]; then
  if ! read -r -p "LimeSurvey API username: " api_user; then
    echo "Cannot read username; set LS_API_USER for noninteractive use." >&2
    exit 1
  fi
fi
if [ -z "$api_password" ]; then
  if ! read -r -s -p "LimeSurvey API password: " api_password; then
    echo "Cannot read password; set LS_API_PASSWORD for noninteractive use." >&2
    exit 1
  fi
  printf '\n' >&2
fi
if [ -z "$api_user" ] || [ -z "$api_password" ]; then
  echo "API username and password are required." >&2
  exit 1
fi

endpoint="$base_url/index.php/admin/remotecontrol"
work_dir="$(mktemp -d)"
session_key=""

rpc() {
  local method="$1" params="$2" destination="$3" status
  printf '%s' "$params" |
    jq --arg method "$method" '{method: $method, params: ., id: 1}' > "$work_dir/request.json"
  if ! status="$(curl --silent --show-error --connect-timeout 10 --max-time 60 \
    --header 'Content-Type: application/json' --header 'Accept: application/json' \
    --data-binary "@$work_dir/request.json" --output "$work_dir/response.json" \
    --write-out '%{http_code}' "$endpoint")"; then
    echo "$method: connection failed." >&2
    return 1
  fi
  if [ "$status" != "200" ]; then
    echo "$method: HTTP $status (check the API URL and reverse proxy)." >&2
    return 1
  fi
  if ! jq -e 'type == "object" and has("result") and .error == null' \
    "$work_dir/response.json" >/dev/null 2>&1; then
    echo "$method: no valid JSON-RPC result. Enable JSON-RPC in Global settings > Interfaces; check the endpoint and server logs." >&2
    return 1
  fi
  if jq -e '.result | type == "object" and (has("status") or has("error_code"))' \
    "$work_dir/response.json" >/dev/null; then
    jq -r --arg method "$method" \
      '"\($method): \(.result.status // .result.error_code)"' "$work_dir/response.json" >&2
    return 1
  fi
  jq '.result' "$work_dir/response.json" > "$destination"
}

cleanup() {
  local status=$?
  trap - EXIT
  if [ -n "$session_key" ]; then
    if ! rpc release_session_key "$(printf '%s' "$session_key" | jq -Rs '[.]')" \
      "$work_dir/released.json" 2>/dev/null; then
      if [ "$status" -eq 0 ]; then status=1; fi
    fi
  fi
  rm -rf "$work_dir"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

echo "Exporting responses from survey $survey_id (format: $format)" >&2

params="$(printf '%s\0%s' "$api_user" "$api_password" | jq -Rs 'split("\u0000")')"
rpc get_session_key "$params" "$work_dir/session.json"
unset api_password params
if ! jq -e 'type == "string" and length > 0' "$work_dir/session.json" >/dev/null; then
  echo "get_session_key: expected a nonempty session key." >&2
  exit 1
fi
session_key="$(jq -r '.' "$work_dir/session.json")"
auth="$(printf '%s' "$session_key" | jq -Rs --argjson sid "$survey_id" '[., $sid]')"

export_params="$(printf '%s' "$auth" | jq --arg fmt "$format" '. + [$fmt]')"
rpc export_responses "$export_params" "$work_dir/export_data.json"

export_data=$(jq -r '.' "$work_dir/export_data.json")

if [ "$format" = "json" ]; then
  export_data=$(printf '%s' "$export_data" | base64 -d)
fi

if [ -n "$output" ]; then
  printf '%s' "$export_data" > "$output"
  
  case "$format" in
    json)
      response_count=$(jq 'if type == "object" and has("responses") then .responses | length else 0 end' "$output")
      echo "Exported $response_count responses to $output" >&2
      ;;
    csv|tsv|xml)
      line_count=$(printf '%s' "$export_data" | wc -l)
      echo "Exported survey responses to $output ($line_count lines)" >&2
      ;;
  esac
else
  printf '%s' "$export_data"
fi
