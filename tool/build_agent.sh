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
# WITH_SERVER=1 builds Periscope Server beside it (for its image, see
# tool/build_server_image.sh) -> build/periscope-server-linux-<arch>.
#
# WITH_HWDEC=1 builds the app's hardware decoder library beside it (the
# AppImage carries it, see tool/build_appimage.sh)
# -> build/libperiscope_hwdec-linux-<arch>.so.
#
# TEST=1 runs the agent's tests instead, against the same FFmpeg and
# libraries (the CI test workflow, .github/workflows/test.yml).
#
# In a Debian 12 container, so a build here matches one in CI. The Rust
# build and downloads are kept in Docker volumes between runs.
set -euo pipefail
cd "$(dirname "$0")/.."

FFMPEG=8.1

if [ -z "${IN_CONTAINER:-}" ]; then
  # The container's memory is capped (PERISCOPE_DOCKER_MEM, 6g unless set).
  # The build tools, installed once (tool/linux-builder.Dockerfile); Docker
  # keeps the image, so this is instant after the first time.
  docker build -q -t periscope-linux-builder -f tool/linux-builder.Dockerfile tool >/dev/null
  exec docker run --rm --memory="${PERISCOPE_DOCKER_MEM:-6g}" --memory-swap="${PERISCOPE_DOCKER_MEM:-6g}" \
    -e IN_CONTAINER=1 -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" -e WITH_SERVER -e WITH_HWDEC -e TEST -e PROFILE -e CARGO_BUILD_JOBS \
    -v "$PWD":/src -w /src \
    -v periscope-agent-cargo:/root/.cargo \
    -v periscope-agent-rustup:/root/.rustup \
    -v periscope-agent-target:/target \
    -v periscope-agent-ffmpeg:/opt/ffmpeg \
    periscope-linux-builder tool/build_agent.sh
fi

if [ ! -x /root/.cargo/bin/cargo ]; then
  curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal >/dev/null
fi
export PATH="/root/.cargo/bin:$PATH"
# The toolchain is kept (in its own volume), and brought up to date once a
# week, not downloaded on every build.
if ! rustup toolchain list 2>/dev/null | grep -q '^stable'; then
  rustup default stable >/dev/null
elif [ -z "$(find /root/.rustup/.updated -mtime -7 2>/dev/null)" ]; then
  rustup update stable >/dev/null 2>&1 || true
fi
touch /root/.rustup/.updated

# FFmpeg, just the parts used: VAAPI's and NVIDIA's H.264 and H.265 encoders
# (the agent; NVIDIA's is loaded from its driver at run time, so nothing of
# theirs is in the file),
# the H.264 and H.265 decoders with VAAPI's decoding (the app's hardware
# decoder library; the agent's benchmarks), VAAPI's video processor turning
# pictures to RGB on the card (the library's pictures kept there), scaling,
# and raw H.264 files (the dump command). FFMPEG_PARTS goes up when this list
# changes: it's in the folder's name, so FFmpeg is built again, and so is
# what was linked with the one before (Cargo looks at the path, not the files).
NV_HEADERS=n12.2.72.0
FFMPEG_PARTS=4
ffmpeg="/opt/ffmpeg/$FFMPEG-$FFMPEG_PARTS"
if [ ! -f "$ffmpeg/lib/libswscale.a" ]; then
  echo "Building FFmpeg $FFMPEG"
  rm -rf /tmp/ffmpeg && mkdir -p /tmp/ffmpeg
  curl -sSL "https://ffmpeg.org/releases/ffmpeg-$FFMPEG.tar.xz" | tar xJ -C /tmp/ffmpeg --strip-components=1
  rm -rf /tmp/nv && mkdir -p /tmp/nv
  curl -sSL "https://github.com/FFmpeg/nv-codec-headers/archive/refs/tags/$NV_HEADERS.tar.gz" | tar xz -C /tmp/nv --strip-components=1
  make -C /tmp/nv PREFIX=/tmp/nv/out install >/dev/null
  (
    cd /tmp/ffmpeg
    export PKG_CONFIG_PATH=/tmp/nv/out/lib/pkgconfig
    ./configure --prefix="$ffmpeg" \
      --enable-static --disable-shared --enable-pic \
      --disable-programs --disable-doc --disable-network --disable-autodetect \
      --disable-everything \
      --enable-vaapi --enable-libdrm --enable-ffnvcodec --enable-nvenc \
      --enable-encoder=h264_vaapi,hevc_vaapi,h264_nvenc,hevc_nvenc --enable-decoder=h264,hevc --enable-parser=h264,hevc \
      --enable-hwaccel=h264_vaapi,hevc_vaapi \
      --enable-muxer=h264 --enable-protocol=file \
      --enable-avfilter --enable-filter=buffer,buffersink,scale_vaapi \
      --enable-avcodec --enable-avformat --enable-avutil --enable-swscale >/dev/null
    make -j"$(nproc)" >/dev/null
    make install >/dev/null
  )
fi

export PKG_CONFIG_PATH="$ffmpeg/lib/pkgconfig"
export CARGO_TARGET_DIR=/target

if [ -n "${TEST:-}" ]; then
  echo "Testing the agent"
  # Docker's default of 1,024 open files is less than the forwarding
  # tests' floods take (up to the hard limit, if that's lower).
  ulimit -n 65536 2>/dev/null || ulimit -n "$(ulimit -Hn)"
  (cd rust && cargo test -p periscope-agent --features portable)
  exit 0
fi

# PROFILE=image (dev server images) builds fast; release by default.
PROFILE="${PROFILE:-release}"
echo "Building the agent ($PROFILE)"
(cd rust && cargo build --profile "$PROFILE" -p periscope-agent --features portable)

arch=$(uname -m)
out="build/periscope-agent-linux-$arch"
mkdir -p build
cp "/target/$PROFILE/periscope-agent" "$out"
strip "$out"
chown "$HOST_UID:$HOST_GID" build "$out"
echo "What it needs from the system:"
ldd "$out" | awk '{print "  " $1}'
ls -la "$out"

# The server, from the same cache: only what changed is compiled again. Its
# web interface is built in beside it (web/dist, built first on the host).
if [ -n "${WITH_SERVER:-}" ]; then
  echo "Building the server"
  (cd rust && cargo build --profile "$PROFILE" -p periscope-server)
  server="build/periscope-server-linux-$arch"
  cp "/target/$PROFILE/periscope-server" "$server"
  strip "$server"
  chown "$HOST_UID:$HOST_GID" "$server"
  ls -la "$server"
fi

# The app's hardware decoder library, from the same FFmpeg: libva and libdrm
# from the system (an AppImage on a computer without them just doesn't load
# it, and decodes in software).
if [ -n "${WITH_HWDEC:-}" ]; then
  echo "Building the hardware decoder library"
  (cd rust && cargo build --profile "$PROFILE" -p periscope-hwdec --features portable)
  hwdec="build/libperiscope_hwdec-linux-$arch.so"
  cp "/target/$PROFILE/libperiscope_hwdec.so" "$hwdec"
  strip "$hwdec"
  chown "$HOST_UID:$HOST_GID" "$hwdec"
  echo "What it needs from the system:"
  ldd "$hwdec" | awk '{print "  " $1}'
  ls -la "$hwdec"
fi
