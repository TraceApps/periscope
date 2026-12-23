#!/usr/bin/env bash
#
# Builds the Periscope Server image, with the agent in it for install and
# help links to hand out, and pushes it with --push (to the public package
# on GitHub's registry):
#
#   tool/build_server_image.sh            -> ghcr.io/traceapps/periscope-server:dev
#   tool/build_server_image.sh --push
#
# A release is pushed under its version and :dev both (the version tag
# lets a server stay on it or go back to it):
#
#   TAG=1.0.0-preview.1 ALSO=dev tool/build_server_image.sh --push
#
# Then copy it to Docker Hub (traceapps/periscope-server), same tags:
#
#   gh workflow run dockerhub.yml -f tags="1.0.0-preview.1 dev"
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

IMAGE="${IMAGE:-ghcr.io/traceapps/periscope-server}"
TAG="${TAG:-dev}"
ALSO="${ALSO:-}"
ARCH="$(uname -m)"

echo "==> Web interface"
(
  cd rust/crates/periscope-server/web
  # Its packages again only when they changed.
  if [ ! -d node_modules ] || [ package-lock.json -nt node_modules ]; then
    npm ci --no-audit --no-fund
    touch node_modules
  fi
  npm test
  npm run build
)

# A dev image builds with the fast profile (see rust/Cargo.toml's
# [profile.image]); a tagged one, PROFILE=release, the slow, smallest one.
if [ "$TAG" = "dev" ]; then export PROFILE="${PROFILE:-image}"; else export PROFILE="${PROFILE:-release}"; fi
echo "==> Server and agent ($PROFILE)"
WITH_SERVER=1 tool/build_agent.sh

# The Windows agent too, so a Windows computer's install link has something
# to download (and its agent something to update from). Cross-built here in
# its own container (tool/build_agent_windows.sh), and only again when the
# agent's code is newer than the one built; SKIP_WINDOWS=1 leaves it out.
if [ -z "${SKIP_WINDOWS:-}" ]; then
  win=build/periscope-agent-windows-x64.exe
  if [ ! -f "$win" ] || [ -n "$(find rust/crates/periscope-agent rust/crates/periscope-stream -newer "$win" \( -name '*.rs' -o -name '*.html' -o -name Cargo.toml \) -print -quit)" ]; then
    echo "==> Windows agent"
    tool/build_agent_windows.sh
  fi
fi

rm -rf build/server-agents
mkdir -p build/server-agents
cp build/periscope-agent-linux-* build/server-agents/
[ -f build/periscope-agent-windows-x64.exe ] && cp build/periscope-agent-windows-x64.exe build/server-agents/ || true

# The Android app, for the help page to hand to a phone being helped: APK=
# names one; otherwise the newest built here (tool/build_android.sh), or
# the newest release's. SKIP_ANDROID=1 leaves it out (the help page then
# links to the releases instead).
if [ -z "${SKIP_ANDROID:-}" ]; then
  apk="${APK:-$(ls build/Periscope-*.apk 2>/dev/null | sort -V | tail -1)}"
  if [ -z "$apk" ] && command -v gh >/dev/null; then
    tag="$(gh release list -L 1 --json tagName -q '.[0].tagName' 2>/dev/null || true)"
    if [ -n "$tag" ] && gh release download "$tag" -p '*.apk' -D build --clobber 2>/dev/null; then
      apk="$(ls build/Periscope-*.apk 2>/dev/null | sort -V | tail -1)"
    fi
  fi
  if [ -n "$apk" ]; then
    echo "==> Android app: $apk"
    cp "$apk" build/server-agents/periscope-android.apk
  else
    echo "==> No Android app to include (the help page links to the releases)"
  fi
fi

echo "==> Image"
docker build \
  -f rust/crates/periscope-server/Dockerfile.prebuilt \
  --build-arg ARCH="$ARCH" \
  --label org.opencontainers.image.source=https://github.com/TraceApps/periscope \
  -t "$IMAGE:$TAG" .

for t in $ALSO; do docker tag "$IMAGE:$TAG" "$IMAGE:$t"; done

if [ "${1:-}" = "--push" ]; then
  docker push "$IMAGE:$TAG"
  for t in $ALSO; do docker push "$IMAGE:$t"; done
fi
echo "==> $IMAGE:$TAG${ALSO:+ (and ${ALSO// /, })}"
