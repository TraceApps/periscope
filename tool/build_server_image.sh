#!/usr/bin/env bash
#
# Builds the Periscope Server image, with the agent in it for install and
# help links to hand out, and pushes it with --push (to a private package
# on GitHub's registry, for pulling on your own server):
#
#   tool/build_server_image.sh            -> ghcr.io/thebigjoe1/periscope-server:dev
#   tool/build_server_image.sh --push
#
# Quick after the first time: the web interface is built here, the server
# and agent in a Debian 12 container that keeps its compile cache (so only
# what changed is compiled again, see build_agent.sh), and the image only
# packs them (Dockerfile.prebuilt).
#
# Pushing needs `docker login ghcr.io` with a token that may write
# packages (`gh auth refresh -s write:packages`, then
# `gh auth token | docker login ghcr.io -u <you> --password-stdin`).
set -euo pipefail
cd "$(dirname "$0")/.."

IMAGE="${IMAGE:-ghcr.io/thebigjoe1/periscope-server}"
TAG="${TAG:-dev}"
ARCH="$(uname -m)"

echo "==> Web interface"
(
  cd rust/crates/periscope-server/web
  # Its packages again only when they changed.
  if [ ! -d node_modules ] || [ package-lock.json -nt node_modules ]; then
    npm ci --no-audit --no-fund
    touch node_modules
  fi
  npm run build
)

echo "==> Server and agent"
WITH_SERVER=1 tool/build_agent.sh
rm -rf build/server-agents
mkdir -p build/server-agents
cp build/periscope-agent-linux-* build/server-agents/

echo "==> Image"
docker build \
  -f rust/crates/periscope-server/Dockerfile.prebuilt \
  --build-arg ARCH="$ARCH" \
  --label org.opencontainers.image.source=https://github.com/thebigjoe1/periscope \
  -t "$IMAGE:$TAG" .

if [ "${1:-}" = "--push" ]; then
  docker push "$IMAGE:$TAG"
fi
echo "==> $IMAGE:$TAG"
