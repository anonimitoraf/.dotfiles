#!/usr/bin/env bash
# Database evidence. Copy into the repo's .pi/pragmatic-loop-engineering/evidence/ and adapt.
#
#   db-evidence.sh <row> "<sql>" [expected-scalar]
#
# One read-only query per DoD row. The output *is* the artifact: one file the human can read
# without knowing SQL.
#
# Guards, in order of importance:
#   1. only SELECT / WITH is accepted — evidence capture must never change what it measures
#   2. the transaction is opened READ ONLY, so a mistake fails instead of mutating
#   3. result goes to <row>.txt verbatim, plus <row>.value with the scalar for the assertion
#
# Connection comes from $DATABASE_URL (psql honours it). Never hardcode credentials here.
set -uo pipefail

row=${1:?usage: db-evidence.sh <row> "<sql>" [expected]}
sql=${2:?}
want=${3:-}
out=${PL_OUT_DIR:?PL_OUT_DIR not set}

norm=$(printf '%s' "$sql" | sed 's/^[[:space:]]*//' | tr '[:lower:]' '[:upper:]')

case "$norm" in
  SELECT*|WITH*) ;;
  *)
    printf '%s\tFAIL\trefused: evidence queries must be read-only (got: %.40s)\n' "$row" "$sql" \
      >> "$out/status.tsv"
    echo "refused non-read-only query for $row" >&2
    exit 1
    ;;
esac

if ! command -v psql >/dev/null 2>&1; then
  printf '%s\tFAIL\tpsql not installed\n' "$row" >> "$out/status.tsv"
  exit 1
fi

: "${DATABASE_URL:?DATABASE_URL not set}"

if ! psql "$DATABASE_URL" -X -q -v ON_ERROR_STOP=1 \
     -c "BEGIN READ ONLY;" -c "$sql" -c "COMMIT;" > "$out/$row.txt" 2> "$out/$row.err.txt"; then
  printf '%s\tFAIL\tquery failed: %s\n' "$row" "$(head -1 "$out/$row.err.txt" | cut -c1-120)" \
    >> "$out/status.tsv"
  exit 1
fi

# Scalar for the assertion: last non-empty, non-header line of the output.
value=$(grep -vE '^\s*$|^-+$|^\([0-9]+ rows?\)$|^BEGIN$|^COMMIT$|^ *[a-z_]+ *$' "$out/$row.txt" \
        | tail -1 | tr -d '[:space:]')
printf '%s\n' "$value" > "$out/$row.value"

verdict=PASS
detail=""
if [ -n "$want" ] && [ "$value" != "$want" ]; then
  verdict=FAIL
  detail="value $value, wanted $want"
fi

printf '%s\t%s' "$row" "$verdict" >> "$out/status.tsv"
[ -n "$detail" ] && printf '\t%s' "$detail" >> "$out/status.tsv"
printf '\n' >> "$out/status.tsv"

[ "$verdict" = PASS ]
