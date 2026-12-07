#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 2 || ! -r "$2" ]]; then
  echo "Usage: bash deploy.sh <image:sha-or-image@digest> <env-file>" >&2
  exit 2
fi

image=$1
if [[ ! "$image" =~ ^ghcr\.io/[^[:space:]@]+(:[0-9a-f]{40}|@sha256:[0-9a-f]{64})$ ]]; then
  echo "Use a GHCR image reference with a full commit SHA tag or a SHA-256 digest." >&2
  exit 2
fi

script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export APP_IMAGE="$image"
compose=(docker compose -p spring-single-host --env-file "$2" -f "$script_dir/compose.yaml")

"${compose[@]}" config --quiet
"${compose[@]}" pull app
"${compose[@]}" up -d --pull missing --wait --wait-timeout 90

address=$("${compose[@]}" port app 8080)
if ! curl --fail --silent --show-error --retry 15 --retry-all-errors \
  --retry-delay 2 --max-time 3 "http://$address/messages" >/dev/null; then
  "${compose[@]}" logs --tail=100 app >&2 || true
  exit 1
fi

echo "Deployed $APP_IMAGE and verified GET /messages."
