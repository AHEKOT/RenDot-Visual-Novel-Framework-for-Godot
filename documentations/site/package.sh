#!/usr/bin/env bash
# Run from documentations/ with the matching Godot editor and Web template.
set -euo pipefail
: "${GODOT:?Set GODOT to the Godot 4.8 executable}"
: "${WEB_TEMPLATE:?Set WEB_TEMPLATE to web_nothreads_release.zip}"

npm ci --ignore-scripts
python3 tools/pack.py "$WEB_TEMPLATE" --godot "$GODOT" --probe
python3 checks/parity.py
python3 tools/pack.py --intro --godot "$GODOT"
node site/assemble.mjs
npm ci --prefix dist/app --omit=dev --ignore-scripts

# Exercise the packaged server at the same URL prefix used in production.
port=${PORT:-8147}
base="http://127.0.0.1:$port"
RENDOT_BIND=127.0.0.1 PORT="$port" node dist/app/server.mjs &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
curl -fsS --retry 6 --retry-connrefused --retry-delay 1 "$base/docs/version.json" | cmp dist/version.json -
kill -0 "$server"
curl -fsS "$base/" | grep -F 'href="/docs/"' >/dev/null
SITE_URL="$base" BOOK_URL="$base/docs/" npm run check

# Write a new archive so deleted pages cannot survive a local rebuild.
(cd dist/app && zip -q -r - . -x '*/.DS_Store' > ../site.zip)
unzip -tq dist/site.zip
