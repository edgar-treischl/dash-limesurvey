#!/usr/bin/env bash
set -euo pipefail
set +x
umask 077

usage() {
  cat <<'EOF'
Usage: scripts/add-survey-response.sh BASE_URL SURVEY_ID NAME ANSWER [OUTPUT_JSON]

Add a survey response to survey-447774 (or any survey).

Arguments:
  BASE_URL      LimeSurvey base URL (e.g., https://165.22.158.129 or http://localhost:8080)
  SURVEY_ID     Survey ID (e.g., 447774)
  NAME          Name to fill in for Q001 (the name field)
  ANSWER        Answer to Q00 (question 2): A001 (Pretty cool) or A002 (No brainer)
  OUTPUT_JSON   Optional: save response metadata to this file (default: stdout)

Example:
  scripts/add-survey-response.sh https://165.22.158.129 447774 "John Doe" A001
  scripts/add-survey-response.sh http://localhost:8080 447774 "Jane Smith" A002 response.json

Requires curl and jq. Enable JSON-RPC in LimeSurvey:
  Global settings > Interfaces > RPC interface enabled > JSON-RPC

Credentials are prompted, or read from LS_API_USER and LS_API_PASSWORD.
Use a user with survey response write permissions.

Exit codes: 0 = response submitted successfully, 1 = request/configuration failure.
EOF
}

if [ "${1:-}" = "--help" ] || [ "${1:-}" = "-h" ]; then
  usage
  exit 0
fi
if [ "$#" -lt 4 ] || [ "$#" -gt 5 ]; then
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
name="$3"
answer="$4"
output="${5:-}"

if ! [[ "$survey_id" =~ ^[1-9][0-9]*$ ]]; then
  echo "SURVEY_ID must be a positive integer." >&2
  exit 1
fi
if ! [[ "$base_url" =~ ^https://[^/@?#]+(/[^?#]*)?$ ]] &&
  ! [[ "$base_url" =~ ^http://(localhost|127\.0\.0\.1)(:[0-9]+)?(/[^?#]*)?$ ]]; then
  echo "Use HTTPS, or HTTP on localhost/127.0.0.1 for local testing; omit URL credentials, queries and fragments." >&2
  exit 1
fi
if ! [[ "$answer" =~ ^A00[12]$ ]]; then
  echo "ANSWER must be A001 (Pretty cool) or A002 (No brainer)." >&2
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

echo "Submitting response to survey $survey_id at $endpoint" >&2

params="$(printf '%s\0%s' "$api_user" "$api_password" | jq -Rs 'split("\u0000")')"
rpc get_session_key "$params" "$work_dir/session.json"
unset api_password params
if ! jq -e 'type == "string" and length > 0' "$work_dir/session.json" >/dev/null; then
  echo "get_session_key: expected a nonempty session key." >&2
  exit 1
fi
session_key="$(jq -r '.' "$work_dir/session.json")"
auth="$(printf '%s' "$session_key" | jq -Rs --argjson sid "$survey_id" '[., $sid]')"

response_data=$(jq -n --arg name "$name" --arg answer "$answer" \
  '{Q4: $name, Q1: $answer}')

rpc add_response \
  "$(printf '%s' "$auth" | jq --argjson data "$(echo "$response_data")" '. + [$data]')" \
  "$work_dir/add_response.json"

if ! response_id=$(jq -r 'if type == "string" then . elif type == "number" then tostring elif type == "object" then .id | tostring else empty end' "$work_dir/add_response.json" 2>/dev/null); then
  echo "add_response: unexpected response format." >&2
  jq '.' "$work_dir/add_response.json" >&2
  exit 1
fi
if [ -z "$response_id" ] || [ "$response_id" = "null" ]; then
  echo "add_response: no response ID returned." >&2
  jq '.' "$work_dir/add_response.json" >&2
  exit 1
fi

if [ -n "$output" ]; then
  jq -n --arg response_id "$response_id" --arg name "$name" --arg answer "$answer" \
    '{response_id: $response_id, name: $name, answer: $answer, timestamp: now | todate}' > "$output"
  echo "Response submitted successfully (ID: $response_id). Details saved to $output" >&2
else
  jq -n --arg response_id "$response_id" --arg name "$name" --arg answer "$answer" \
    '{response_id: $response_id, name: $name, answer: $answer, timestamp: now | todate}'
fi
