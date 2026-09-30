#!/usr/bin/env bash
#
# Builds the Periscope Server image, with the agent in it for install and
# help links to hand out, and pushes it with --push (to a private package
# on GitHub's registry, for pulling on your own server):
#
#   tool/build_server_image.sh            -> ghcr.io/thebigjoe1/periscope-server:dev
#   tool/build_server_image.sh --push
#
# Pushing needs `docker login ghcr.io` with a token that may write
# packages (`gh auth refresh -s write:packages`, then
# `gh auth token | docker login ghcr.io -u <you> --password-stdin`).
set -euo pipefail
cd "$(dirname "$0")/.."

IMAGE="${IMAGE:-ghcr.io/thebigjoe1/periscope-server}"
TAG="${TAG:-dev}"

# The agent, as the install links give it out: this machine's architecture.
tool/build_agent.sh
rm -rf build/server-agents
mkdir -p build/server-agents
cp build/periscope-agent-linux-* build/server-agents/

docker build \
  -f rust/crates/periscope-server/Dockerfile \
  --label org.opencontainers.image.source=https://github.com/thebigjoe1/periscope \
  -t "$IMAGE:$TAG" .

if [ "${1:-}" = "--push" ]; then
  docker push "$IMAGE:$TAG"
fi
echo "==> $IMAGE:$TAG"
