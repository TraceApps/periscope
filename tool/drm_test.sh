#!/usr/bin/env bash
# Tries the DRM/KMS capture backend on this computer, as root (sudo).
#
#   sudo tool/drm_test.sh info    what the displays scan out and whether the GPU
#                                 can take each buffer (reads no pixels)
#   sudo tool/drm_test.sh grab    saves ONE frame of your screen to ./screen.ppm
#                                 (a picture of your screen; keep or delete it)
#   sudo tool/drm_test.sh serve   runs a throw-away agent as root that shows this
#                                 screen through DRM/KMS and takes input through
#                                 uinput; open the address it prints in a browser
#                                 (the mouse and keyboard you send DO move this
#                                 computer's). Ctrl+C stops it and cleans up.
#
# Uses rust/target/quick/periscope-agent unless AGENT=/path is set.
set -euo pipefail
cd "$(dirname "$0")/.."
AGENT="${AGENT:-rust/target/quick/periscope-agent}"
[ -x "$AGENT" ] || { echo "no agent at $AGENT: cargo build --profile quick -p periscope-agent (in rust/)"; exit 1; }
[ "$(id -u)" = 0 ] || { echo "run this with sudo"; exit 1; }
case "${1:-info}" in
  info) "$AGENT" drm-info ;;
  grab)
    "$AGENT" drm-grab "$PWD/screen.ppm"
    [ -n "${SUDO_USER:-}" ] && chown "$SUDO_USER" "$PWD/screen.ppm" || true
    ;;
  serve)
    tmp="$(mktemp -d /tmp/periscope-drm.XXXXXX)"
    trap 'rm -rf "$tmp"' EXIT
    pw="drm-$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n')"
    export HOME="$tmp" XDG_CONFIG_HOME="$tmp/c" XDG_DATA_HOME="$tmp/d" XDG_STATE_HOME="$tmp/s" PERISCOPE_CAPTURE=drm
    printf '%s\n%s\n' "$pw" "$pw" | "$AGENT" password >/dev/null
    ip="$(ip -4 route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p' | head -1)"
    echo "Open http://${ip:-this-computer}:8760 in a browser, choose Password, and type: $pw"
    echo "Ctrl+C to stop."
    "$AGENT" serve 8760
    ;;
  *) echo "usage: sudo tool/drm_test.sh info|grab|serve"; exit 1 ;;
esac
