#!/usr/bin/env bash
# Checks that a running MicroCRM answers like it should: the front sends the
# page, the API reads and writes data.
#
# Why this script: the unit tests check pieces of code one by one. This one
# checks the whole application once it is started (on a laptop with
# docker compose, later on Kubernetes): the same few questions a person would
# ask by clicking around. It is run before and after a dependency upgrade,
# and after a deployment.
#
# Usage:   scripts/smoke-test.sh
#          API_URL=http://... FRONT_URL=http://... scripts/smoke-test.sh
# By default it talks to the addresses of compose.yaml:
#   API   http://localhost:8081/api
#   front http://localhost:8081
#
# It leaves no trace: the organization it creates is deleted at the end.
#
# How it ends:
#   0       every check passed
#   1       a check failed (the message says which one)
#   2       the script itself could not run (missing tool, application down)
set -euo pipefail


# ---------------------------------------------------------------------------
# 1. Settings and small helpers
# ---------------------------------------------------------------------------

API_URL="${API_URL:-http://localhost:8081/api}"
FRONT_URL="${FRONT_URL:-http://localhost:8081}"

# How long to wait for the application to start, in seconds
WAIT_SECONDS="${WAIT_SECONDS:-90}"

die() {
  echo "ERROR: $*" >&2
  exit 2
}

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

pass() {
  echo "ok    $*"
}

command -v curl >/dev/null 2>&1 || die "'curl' not found in PATH"

# Each answer of the API is kept in a temporary file, removed on exit
body="$(mktemp)"
trap 'rm -f "$body"' EXIT

# Sends one request, keeps the answer in $body and prints the HTTP status.
# Usage: request METHOD URL [JSON]
request() {
  local method="$1" url="$2" json="${3:-}"
  if [[ -n "$json" ]]; then
    curl -s -o "$body" -w '%{http_code}' -X "$method" \
      -H 'Content-Type: application/json' -d "$json" "$url"
  else
    curl -s -o "$body" -w '%{http_code}' -X "$method" "$url"
  fi
}


# ---------------------------------------------------------------------------
# 2. Wait for the application to start
# ---------------------------------------------------------------------------
# Spring Boot needs a few seconds before it answers. Ask every 3 seconds
# until both the API and the front answer, or give up.

echo "Waiting for $API_URL and $FRONT_URL (up to ${WAIT_SECONDS}s)..."
deadline=$((SECONDS + WAIT_SECONDS))
until curl -sf -o /dev/null "$API_URL" && curl -sf -o /dev/null "$FRONT_URL/"; do
  (( SECONDS < deadline )) || die "the application did not answer in ${WAIT_SECONDS}s"
  sleep 3
done


# ---------------------------------------------------------------------------
# 3. The front sends the Angular page
# ---------------------------------------------------------------------------

status="$(request GET "$FRONT_URL/")"
[[ "$status" == 200 ]] || fail "front: expected 200, got $status"
grep -q '<app-root' "$body" || fail "front: the page has no <app-root> element"
pass "front sends the Angular page"


# ---------------------------------------------------------------------------
# 4. The API reads the data loaded at startup
# ---------------------------------------------------------------------------
# At startup the API loads one organization with one person (John Doe).

status="$(request GET "$API_URL/organizations")"
[[ "$status" == 200 ]] || fail "list organizations: expected 200, got $status"
grep -q 'Orion Incorporated' "$body" || fail "list organizations: 'Orion Incorporated' missing"
pass "API lists the organizations"

status="$(request GET "$API_URL/persons/search/findByEmail?email=jdoe@example.net")"
[[ "$status" == 200 ]] || fail "find person by email: expected 200, got $status"
grep -q '"lastName" *: *"Doe"' "$body" || fail "find person by email: John Doe missing"
pass "API finds a person by email"


# ---------------------------------------------------------------------------
# 5. The API writes: create an organization, read it back, delete it
# ---------------------------------------------------------------------------

name="Smoke test $(date +%s)"
status="$(request POST "$API_URL/organizations" "{\"name\": \"$name\"}")"
[[ "$status" == 201 ]] || fail "create organization: expected 201, got $status"
# The answer gives the id of the new organization
id="$(grep -o '"id" *: *[0-9]*' "$body" | grep -o '[0-9]*$' || true)"
[[ -n "$id" ]] || fail "create organization: no id in the answer"
pass "API creates an organization (id $id)"

status="$(request GET "$API_URL/organizations/$id")"
[[ "$status" == 200 ]] || fail "read organization: expected 200, got $status"
grep -q "$name" "$body" || fail "read organization: name '$name' missing"
pass "API reads it back"

# 200 or 204: Spring Data REST sends the deleted organization back (200)
# when the client sends an Accept header, which curl always does
status="$(request DELETE "$API_URL/organizations/$id")"
[[ "$status" == 200 || "$status" == 204 ]] || fail "delete organization: expected 200 or 204, got $status"
status="$(request GET "$API_URL/organizations/$id")"
[[ "$status" == 404 ]] || fail "delete organization: still there (got $status)"
pass "API deletes it"

echo "Smoke test passed."
