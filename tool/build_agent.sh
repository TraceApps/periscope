#!/usr/bin/env bash
#
# Builds the standalone Periscope Agent: one file that runs on any Linux
# with glibc 2.36 and PipeWire 0.3.65 or newer (Debian 12, Ubuntu 23.04,
# Fedora 38 and everything since), with FFmpeg's encoder inside it and only
# what every desktop with a graphics driver has (libva, libdrm, PipeWire)
# taken from the system.
#
#   tool/build_agent.sh        -> build/periscope-agent-linux-<arch>
#
# In a Debian 12 container, so a build here matches one in CI. The Rust
# build and downloads are kept in Docker volumes between runs.
set -euo pipefail
cd "$(dirname "$0")/.."

FFMPEG=8.1

if [ -z "${IN_CONTAINER:-}" ]; then
  exec docker run --rm \
    -e IN_CONTAINER=1 -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" \
    -v "$PWD":/src -w /src \
    -v periscope-agent-cargo:/root/.cargo \
    -v periscope-agent-target:/target \
    -v periscope-agent-ffmpeg:/opt/ffmpeg \
    debian:12 tool/build_agent.sh
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq --no-install-recommends \
  build-essential clang libclang-dev pkg-config nasm cmake curl ca-certificates xz-utils \
  libva-dev libdrm-dev libpipewire-0.3-dev libasound2-dev >/dev/null

# pipewire-rs names the Opus media subtype, which PipeWire's headers have
# from 0.3.68 and Debian 12's 0.3.65 doesn't. The agent never uses it; it's
# added where newer headers have it (after "ape", before the video types'
# fixed start, so no other value moves), for the build only.
fmt=/usr/include/spa-0.2/spa/param/format.h
grep -q SPA_MEDIA_SUBTYPE_opus "$fmt" ||
  sed -i '/SPA_MEDIA_SUBTYPE_ape,/a\	SPA_MEDIA_SUBTYPE_opus,' "$fmt"

if ! command -v cargo >/dev/null && [ ! -x /root/.cargo/bin/cargo ]; then
  curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal >/dev/null
fi
export PATH="/root/.cargo/bin:$PATH"
rustup update stable >/dev/null 2>&1 || true

# FFmpeg, just the parts the agent uses: VAAPI's H.264 encoder, the H.264
# decoder (benchmarks), scaling, and raw H.264 files (the dump command).
if [ ! -f "/opt/ffmpeg/$FFMPEG/lib/libavcodec.a" ]; then
  echo "Building FFmpeg $FFMPEG"
  rm -rf /tmp/ffmpeg && mkdir -p /tmp/ffmpeg
  curl -sSL "https://ffmpeg.org/releases/ffmpeg-$FFMPEG.tar.xz" | tar xJ -C /tmp/ffmpeg --strip-components=1
  (
    cd /tmp/ffmpeg
    ./configure --prefix="/opt/ffmpeg/$FFMPEG" \
      --enable-static --disable-shared --enable-pic \
      --disable-programs --disable-doc --disable-network --disable-autodetect \
      --disable-everything \
      --enable-vaapi --enable-libdrm \
      --enable-encoder=h264_vaapi --enable-decoder=h264 --enable-parser=h264 \
      --enable-muxer=h264 --enable-protocol=file \
      --enable-avcodec --enable-avformat --enable-avutil --enable-swscale >/dev/null
    make -j"$(nproc)" >/dev/null
    make install >/dev/null
  )
fi

echo "Building the agent"
export PKG_CONFIG_PATH="/opt/ffmpeg/$FFMPEG/lib/pkgconfig"
export CARGO_TARGET_DIR=/target
(cd rust && cargo build --release -p periscope-agent --features portable)

arch=$(uname -m)
out="build/periscope-agent-linux-$arch"
mkdir -p build
cp /target/release/periscope-agent "$out"
strip "$out"
chown "$HOST_UID:$HOST_GID" build "$out"
echo "What it needs from the system:"
ldd "$out" | awk '{print "  " $1}'
ls -la "$out"
