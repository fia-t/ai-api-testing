#!/usr/bin/env bash
# Jira gate for the API regression workflow.
#
# 1. Fails if JIRA_EMAIL / JIRA_API_TOKEN are missing (a scheduled run must not be skipped silently).
# 2. Verifies a real (non-anonymous) login via GET /rest/api/3/myself.
#    Jira can answer anonymous requests with 200 and an empty result, so an empty search
#    without this check could hide broken credentials.
# 3. Searches tickets via POST /rest/api/3/search/jql (paginated with nextPageToken).
# 4. Writes the tickets with links to the job summary and sets the `ticket_count` output.
#
# Required env: JIRA_BASE_URL, JIRA_JQL, JIRA_EMAIL, JIRA_API_TOKEN.
# Optional env (set by GitHub Actions): GITHUB_STEP_SUMMARY, GITHUB_OUTPUT.
set -euo pipefail

SUMMARY_FILE="${GITHUB_STEP_SUMMARY:-/dev/stdout}"
OUTPUT_FILE="${GITHUB_OUTPUT:-/dev/null}"

fail() {
  echo "::error title=Jira gate::$1"
  {
    echo "### ❌ Jira gate failed"
    echo
    echo "$1"
  } >> "$SUMMARY_FILE"
  exit 1
}

: "${JIRA_BASE_URL:?JIRA_BASE_URL is not set}"
: "${JIRA_JQL:?JIRA_JQL is not set}"
JIRA_BASE_URL="${JIRA_BASE_URL%/}"

if [[ -z "${JIRA_EMAIL:-}" || -z "${JIRA_API_TOKEN:-}" ]]; then
  fail "Secrets JIRA_EMAIL and/or JIRA_API_TOKEN are not set in this repository. Add them (Settings → Secrets and variables → Actions) — the scheduled regression cannot decide whether to run without Jira."
fi

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

# Credentials go to curl through a config file on stdin, so they never appear in the process list.
curl_quote() { local v="${1//\\/\\\\}"; printf '%s' "${v//\"/\\\"}"; }
jira_curl() {
  printf 'user = "%s:%s"\n' "$(curl_quote "$JIRA_EMAIL")" "$(curl_quote "$JIRA_API_TOKEN")" |
    curl --silent --show-error --config - \
      --header 'Accept: application/json' \
      --max-time 30 --retry 2 --retry-delay 3 "$@"
}

# --- 1. Real login check --------------------------------------------------------------
code="$(jira_curl --output "$workdir/myself.json" --write-out '%{http_code}' \
  "$JIRA_BASE_URL/rest/api/3/myself")" || fail "Could not reach $JIRA_BASE_URL (network error)."

if [[ "$code" != "200" ]]; then
  fail "Login check GET /rest/api/3/myself returned HTTP $code. Check that JIRA_EMAIL is the email of the Atlassian account that created JIRA_API_TOKEN and that the token is not expired or revoked."
fi

account_id="$(jq -r '.accountId // empty' "$workdir/myself.json" 2>/dev/null || true)"
account_type="$(jq -r '.accountType // empty' "$workdir/myself.json" 2>/dev/null || true)"
active="$(jq -r '.active // false' "$workdir/myself.json" 2>/dev/null || true)"
display_name="$(jq -r '.displayName // "unknown"' "$workdir/myself.json" 2>/dev/null || true)"

if [[ -z "$account_id" || "$account_type" == "anonymous" || "$active" != "true" ]]; then
  fail "GET /rest/api/3/myself answered HTTP 200 but not as a real, active user (accountId='${account_id}', accountType='${account_type}', active='${active}'). Jira treated the request as anonymous: the search would return 0 tickets even if some are Ready for QA. Fix JIRA_EMAIL / JIRA_API_TOKEN."
fi
echo "Authenticated in Jira as: $display_name"

# --- 2. Search ------------------------------------------------------------------------
: > "$workdir/issues.jsonl"
next_token=""
while :; do
  body="$(jq -n --arg jql "$JIRA_JQL" --arg token "$next_token" \
    '{jql: $jql, fields: ["summary", "status"], maxResults: 100}
     + (if $token == "" then {} else {nextPageToken: $token} end)')"

  code="$(jira_curl --output "$workdir/page.json" --write-out '%{http_code}' \
    --request POST --header 'Content-Type: application/json' --data "$body" \
    "$JIRA_BASE_URL/rest/api/3/search/jql")" || fail "Could not reach $JIRA_BASE_URL (network error) during search."

  if [[ "$code" != "200" ]]; then
    details="$(jq -r '[.errorMessages[]?, (.errors // {} | to_entries[] | "\(.key): \(.value)")] | join("; ")' "$workdir/page.json" 2>/dev/null || true)"
    fail "Search POST /rest/api/3/search/jql returned HTTP $code. ${details}"
  fi

  jq -c '.issues[]?' "$workdir/page.json" >> "$workdir/issues.jsonl"
  # Note: `.isLast // true` would be wrong — jq's `//` also replaces `false`.
  next_token="$(jq -r 'if .isLast == true then "" else (.nextPageToken // "") end' "$workdir/page.json")"
  [[ -z "$next_token" ]] && break
done

count="$(wc -l < "$workdir/issues.jsonl" | tr -d ' ')"
echo "ticket_count=$count" >> "$OUTPUT_FILE"

# --- 3. Job summary -------------------------------------------------------------------
{
  echo "### Jira gate"
  echo
  echo "Signed in as **${display_name}**. JQL: \`${JIRA_JQL}\`"
  echo
  if [[ "$count" -eq 0 ]]; then
    echo "No tickets found — **regression skipped** for this run."
  else
    echo "Found **${count}** ticket(s) — **regression will run**:"
    echo
    echo "| Ticket | Summary | Status |"
    echo "|---|---|---|"
    jq -r --arg base "$JIRA_BASE_URL" \
      '"| [\(.key)](\($base)/browse/\(.key)) | \(.fields.summary // "" | gsub("\\|"; "\\|") | gsub("\n"; " ")) | \(.fields.status.name // "") |"' \
      "$workdir/issues.jsonl"
  fi
} >> "$SUMMARY_FILE"

if [[ "$count" -eq 0 ]]; then
  echo "::notice title=Jira gate::No tickets match the JQL — regression skipped."
else
  echo "Found $count ticket(s); regression will run."
fi
