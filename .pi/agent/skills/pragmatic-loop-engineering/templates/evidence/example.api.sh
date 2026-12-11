#!/usr/bin/env bash
# Backend API evidence. Copy into the repo's .pi/pragmatic-loop-engineering/evidence/ and adapt.
#
#   api-evidence.sh <row> <url> <expected-status> [jq-filter] [expected-value]
#
# Writes into $PL_OUT_DIR:
#   <row>.headers.txt   response headers
#   <row>.body.json     response body verbatim
#   <row>.status        http status code
# appends one status.tsv line.
#
# A row passes only when the status matches AND, if a jq filter was given, the value matches.
# Recording both is what makes it checkable later — the human sees what came back, not a claim
# that it came back.
set -uo pipefail

row=${1:?usage: api-evidence.sh <row> <url> <status> [jq-filter] [expected]}
url=${2:?}
want_status=${3:?}
filter=${4:-}
want_value=${5:-}
out=${PL_OUT_DIR:?PL_OUT_DIR not set}

code=$(curl -sS --max-time 30 -D "$out/$row.headers.txt" -o "$out/$row.body.json" \
       -w '%{http_code}' "$url" 2> "$out/$row.curl.err") || true
printf '%s\n' "$code" > "$out/$row.status"

verdict=PASS
detail=""

if [ "$code" != "$want_status" ]; then
  verdict=FAIL
  detail="status $code, wanted $want_status"
fi

if [ "$verdict" = PASS ] && [ -n "$filter" ]; then
  got=$(jq -r "$filter" "$out/$row.body.json" 2>/dev/null)
  if [ "$got" != "$want_value" ]; then
    verdict=FAIL
    detail="$filter = ${got:-<missing>}, wanted $want_value"
  fi
fi

printf '%s\t%s' "$row" "$verdict" >> "$out/status.tsv"
[ -n "$detail" ] && printf '\t%s' "$detail" >> "$out/status.tsv"
printf '\n' >> "$out/status.tsv"

[ "$verdict" = PASS ]
