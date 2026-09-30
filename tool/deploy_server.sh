#!/usr/bin/env bash
#
# Puts Periscope Server on your own machine over SSH: the image copied
# straight across (no registry, nothing to sign in to there), the compose
# file beside its .env, and started. Updating is running it again.
#
#   tool/deploy_server.sh sam@198.51.100.50
#
# The first time, with the two addresses (kept in the .env there after):
#
#   PUBLIC_URL=https://periscope.example.com \
#   RELAY=yourname.asuscomm.com:8080 \
#   tool/deploy_server.sh sam@198.51.100.50
#
# SKIP_BUILD=1 sends the image already built. DIR is the folder there
# (periscope, in the home folder).
set -euo pipefail
cd "$(dirname "$0")/.."

HOST="${1:?where to: tool/deploy_server.sh user@machine}"
DIR="${DIR:-periscope}"
IMAGE="ghcr.io/thebigjoe1/periscope-server:dev"

[ -n "${SKIP_BUILD:-}" ] || tool/build_server_image.sh

echo "==> Copying the image to $HOST"
ssh "$HOST" "mkdir -p $DIR"
docker save "$IMAGE" | gzip -1 | ssh "$HOST" 'gunzip | docker load'
scp -q rust/crates/periscope-server/compose.yml "$HOST:$DIR/compose.yml"

if [ -n "${PUBLIC_URL:-}" ] || [ -n "${RELAY:-}" ]; then
  : "${PUBLIC_URL:?PUBLIC_URL too, e.g. https://periscope.example.com}"
  : "${RELAY:?RELAY too, e.g. yourname.asuscomm.com:8080}"
  printf 'PERISCOPE_PUBLIC_URL=%s\nPERISCOPE_RELAY_ADDRESS=%s\n' "$PUBLIC_URL" "$RELAY" |
    ssh "$HOST" "cat > $DIR/.env"
elif ! ssh "$HOST" "test -f $DIR/.env"; then
  echo "The first time, give PUBLIC_URL and RELAY (see the top of this script)." >&2
  exit 1
fi

echo "==> Starting it"
ssh "$HOST" "cd $DIR && docker compose up -d"
sleep 3
# The first time: the code that makes the admin account.
ssh "$HOST" "docker logs periscope 2>&1 | grep 'First run' | tail -n 1" || true
echo "==> Running on $HOST"
