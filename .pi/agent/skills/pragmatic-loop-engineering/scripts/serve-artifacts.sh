#!/usr/bin/env bash
# Serve a repo's run artifacts over HTTP, so links in the sign-off page are clickable.
#
#   serve-artifacts.sh [--repo PATH] [--port N] [--stop] [--print-only]
#
# Prints the base URL on stdout and nothing else, e.g.
#
#   https://desktop.tail75a12.ts.net:19500
#
# Why this exists: an `http(s)` page cannot navigate to a `file://` URL — the browser refuses it —
# so a sign-off page full of `file:///…` links is a page full of dead ends even though every path
# in it is correct. The artifacts are served read-only instead, and the page links to the served
# copy. The server is bound to 127.0.0.1 and, when tailscale is available, mapped onto the tailnet
# so the page works from the machine and from any other device on it. It is never exposed publicly:
# `tailscale serve` without `--funnel` stays inside the tailnet.
#
# Defaults: port 19500 (override with --port or PL_ARTIFACT_PORT), repo = cwd.
# `--stop` shuts the server down and removes the tailnet mapping.
set -uo pipefail

REPO=$(pwd); PORT=${PL_ARTIFACT_PORT:-19500}; STOP=0; PRINT_ONLY=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) REPO=$2; shift 2 ;;
    --port) PORT=$2; shift 2 ;;
    --stop) STOP=1; shift ;;
    --print-only) PRINT_ONLY=1; shift ;;
    -*) echo "serve-artifacts: unknown flag $1" >&2; exit 2 ;;
    *) echo "serve-artifacts: unexpected argument $1" >&2; exit 2 ;;
  esac
done

ROOT=$(cd "$REPO" 2>/dev/null && pwd -P) || { echo "serve-artifacts: no such repo: $REPO" >&2; exit 2; }
STATE="$ROOT/.pi/pragmatic-loop-engineering/state"
PIDFILE="$STATE/artifacts-$PORT.pid"
mkdir -p "$STATE"

host_name() {
  command -v tailscale >/dev/null 2>&1 || return 1
  tailscale status --json 2>/dev/null \
    | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d["Self"]["DNSName"].rstrip("."))' 2>/dev/null
}

url_for() {   # $1 = host (may be empty)
  if [ -n "${1:-}" ]; then printf 'https://%s:%s' "$1" "$PORT"; else printf 'http://127.0.0.1:%s' "$PORT"; fi
}

if [ "$STOP" -eq 1 ]; then
  [ -f "$PIDFILE" ] && kill "$(cat "$PIDFILE")" 2>/dev/null
  rm -f "$PIDFILE"
  command -v tailscale >/dev/null 2>&1 && tailscale serve --https="$PORT" off >/dev/null 2>&1 || true
  echo "serve-artifacts: stopped port $PORT" >&2
  exit 0
fi

HOST=$(host_name || true)
BASE=$(url_for "$HOST")

if [ "$PRINT_ONLY" -eq 1 ]; then
  echo "$BASE"; exit 0
fi

# Already serving this root on this port? Reuse it rather than starting a second one.
if curl -fsS -o /dev/null --max-time 2 "http://127.0.0.1:$PORT/"; then
  echo "$BASE"
  exit 0
fi

command -v python3 >/dev/null 2>&1 || { echo "serve-artifacts: python3 is required" >&2; exit 2; }

nohup python3 -m http.server "$PORT" --bind 127.0.0.1 --directory "$ROOT" \
  > "$STATE/artifacts-$PORT.log" 2>&1 &
echo $! > "$PIDFILE"

for _ in $(seq 1 40); do
  curl -fsS -o /dev/null --max-time 1 "http://127.0.0.1:$PORT/" && break
  sleep 0.25
done

if [ -n "$HOST" ]; then
  tailscale serve --bg --https="$PORT" "http://127.0.0.1:$PORT" >/dev/null 2>&1 || true
fi

if curl -fsS -o /dev/null --max-time 5 "$BASE/"; then
  echo "$BASE"
else
  echo "serve-artifacts: the server started but $BASE does not answer" >&2
  exit 1
fi
