#!/usr/bin/env bash
set -euo pipefail
set +x
umask 077

usage() {
  cat <<'EOF'
Usage: scripts/probe-survey-api.sh BASE_URL SURVEY_ID [OUTPUT_JSON] [LANGUAGE]

Example:
  scripts/probe-survey-api.sh https://165.22.158.129 447774

Requires curl and jq. Enable JSON-RPC in LimeSurvey:
  Global settings > Interfaces > RPC interface enabled > JSON-RPC

Credentials are prompted, or read from LS_API_USER and LS_API_PASSWORD.
Use a user with surveycontent and surveylocale read permissions.
The script does not source .env or write responses/change survey settings.
Output defaults to data/survey-SURVEY_ID.json; existing files are not overwritten.
Exit codes: 0 = extraction complete, 1 = request/configuration failure,
            2 = extraction succeeded but expected survey/group/question metadata is missing.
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
output="${3:-data/survey-$survey_id.json}"
language="${4:-}"
if ! [[ "$survey_id" =~ ^[1-9][0-9]*$ ]]; then
  echo "SURVEY_ID must be a positive integer." >&2
  exit 1
fi
if ! [[ "$base_url" =~ ^https://[^/@?#]+(/[^?#]*)?$ ]] &&
  ! [[ "$base_url" =~ ^http://(localhost|127\.0\.0\.1)(:[0-9]+)?(/[^?#]*)?$ ]]; then
  echo "Use HTTPS, or HTTP on localhost/127.0.0.1 for local testing; omit URL credentials, queries and fragments." >&2
  exit 1
fi
if [ -e "$output" ] || [ ! -d "$(dirname "$output")" ]; then
  echo "Output must be a new file in an existing directory: $output" >&2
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
      "$work_dir/released.json"; then
      echo "Warning: could not release API session." >&2
      if [ "$status" -eq 0 ]; then status=1; fi
    fi
  fi
  rm -rf "$work_dir"
  exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

params="$(printf '%s\0%s' "$api_user" "$api_password" | jq -Rs 'split("\u0000")')"
rpc get_session_key "$params" "$work_dir/session.json"
unset api_password params
if ! jq -e 'type == "string" and length > 0' "$work_dir/session.json" >/dev/null; then
  echo "get_session_key: expected a nonempty session key." >&2
  exit 1
fi
session_key="$(jq -r '.' "$work_dir/session.json")"
auth="$(printf '%s' "$session_key" | jq -Rs --argjson sid "$survey_id" '[., $sid]')"

echo "Reading survey $survey_id from $endpoint" >&2
rpc get_survey_properties \
  "$(printf '%s' "$auth" | jq '. + [["sid", "active", "language", "additional_languages", "format", "anonymized"]]')" \
  "$work_dir/survey.json"
if [ -z "$language" ]; then
  language="$(jq -er '.language | select(type == "string" and length > 0)' "$work_dir/survey.json")"
fi
localized_auth="$(printf '%s' "$auth" | jq --arg lang "$language" '. + [null, $lang]')"
rpc get_language_properties \
  "$(printf '%s' "$auth" | jq --arg lang "$language" \
    '. + [["surveyls_title", "surveyls_description", "surveyls_welcometext", "surveyls_endtext"], $lang]')" \
  "$work_dir/locale.json"
rpc list_groups "$(printf '%s' "$auth" | jq --arg lang "$language" '. + [$lang]')" "$work_dir/groups.json"
rpc list_questions "$localized_auth" "$work_dir/question-list.json"
rpc get_fieldmap "$(printf '%s' "$auth" | jq --arg lang "$language" '. + [$lang]')" "$work_dir/fieldmap.json"

if ! jq -e 'type == "array" and all(.[]; (.gid | tostring | test("^[1-9][0-9]*$")))' \
  "$work_dir/groups.json" >/dev/null ||
  ! jq -e 'type == "array" and length > 0 and all(.[]; ((.qid // .id) | tostring | test("^[1-9][0-9]*$")))' \
  "$work_dir/question-list.json" >/dev/null ||
  ! jq -e 'type == "object" and length > 0' "$work_dir/fieldmap.json" >/dev/null; then
  echo "Unexpected groups, questions, or fieldmap structure." >&2
  exit 1
fi

: > "$work_dir/group-details.jsonl"
while IFS= read -r gid; do
  params="$(printf '%s' "$session_key" | jq -Rs --argjson gid "$gid" --arg lang "$language" '[., $gid, null, $lang]')"
  rpc get_group_properties "$params" "$work_dir/group.json"
  jq -c '.' "$work_dir/group.json" >> "$work_dir/group-details.jsonl"
done < <(jq -r '.[].gid' "$work_dir/groups.json")

: > "$work_dir/question-details.jsonl"
while IFS= read -r qid; do
  params="$(printf '%s' "$session_key" | jq -Rs --argjson qid "$qid" --arg lang "$language" '[., $qid, null, $lang]')"
  rpc get_question_properties "$params" "$work_dir/question.json"
  jq -c '.' "$work_dir/question.json" >> "$work_dir/question-details.jsonl"
done < <(jq -r '.[] | .qid // .id' "$work_dir/question-list.json")

jq -n --arg endpoint "$endpoint" --arg language "$language" \
  --slurpfile survey "$work_dir/survey.json" --slurpfile locale "$work_dir/locale.json" \
  --slurpfile groups "$work_dir/group-details.jsonl" --slurpfile questions "$work_dir/question-details.jsonl" \
  --slurpfile fieldmap "$work_dir/fieldmap.json" '
  def missing($keys):
    . as $item | [$keys[] | . as $key | select($item | has($key) | not)];
  [$questions[] |
    {qid, missing: missing(["qid", "gid", "parent_qid", "title", "question", "type",
                           "mandatory", "question_order", "relevance", "help",
                           "answeroptions", "subquestions", "attributes", "defaultvalue"])} |
    select(.missing | length > 0)] as $missing_questions |
  [$groups[] |
    {gid, missing: missing(["gid", "group_name", "group_order", "description", "grelevance"])} |
    select(.missing | length > 0)] as $missing_groups |
  ($survey[0] | missing(["sid", "active", "language", "additional_languages", "format", "anonymized"])) as $missing_survey |
  ($locale[0] | missing(["surveyls_title", "surveyls_description", "surveyls_welcometext", "surveyls_endtext"])) as $missing_locale |
  {
    endpoint: $endpoint,
    language: $language,
    survey: $survey[0],
    localized_survey: $locale[0],
    groups: $groups,
    questions: $questions,
    fieldmap: $fieldmap[0],
    report: {
      extraction_complete: (([$missing_questions, $missing_groups, $missing_survey, $missing_locale] | flatten | length) == 0),
      missing_survey_properties: $missing_survey,
      missing_localized_survey_properties: $missing_locale,
      missing_question_properties: $missing_questions,
      missing_group_properties: $missing_groups,
      question_types: ([$questions[] | select((.parent_qid | tostring) == "0") | .type] | unique),
      parent_question_count: ([$questions[] | select((.parent_qid | tostring) == "0")] | length),
      subquestion_count: ([$questions[] | select((.parent_qid | tostring) != "0")] | length),
      response_field_count: ($fieldmap[0] | length),
      limitations: [
        "Extraction is not proof of a complete native renderer or response-submission flow.",
        "Question types with built-in choices need type-specific renderers; answeroptions may be a no-options string.",
        "Implement ordering, ExpressionScript relevance/validation, defaults, piping, randomization and quotas separately.",
        "HTML and question scripts are untrusted content; do not execute scripts or render unsanitized HTML.",
        "Keep API credentials server-side. Response writes require separate permission and backend validation.",
        "Only the selected language is exported. No responses, participant data, or survey settings were changed."
      ]
    }
  }' > "$work_dir/export.json"

(set -o noclobber; cat "$work_dir/export.json" > "$output")
echo "Exported survey metadata to $output" >&2
jq '.report' "$output"
if ! jq -e '.report.extraction_complete' "$output" >/dev/null; then
  exit 2
fi
