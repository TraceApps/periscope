#!/usr/bin/env bash
# Builds the Windows Periscope Agent (x86_64) on Linux, in the MinGW
# container tool/windows-builder.Dockerfile builds, with FFmpeg's Media
# Foundation, AMD and NVIDIA encoders inside it.
#   tool/build_agent_windows.sh [check]   -> build/periscope-agent-windows-x64.exe
# PERISCOPE_WIN_TARGET names the Docker volume its build files are kept in
# (periscope-win-target unless set): one per worktree keeps two from
# sharing stale build files. PERISCOPE_DOCKER_MEM caps the container's
# memory (6g unless set), so a build that grows too big stops, not the desktop.
set -euo pipefail
cd "$(dirname "$0")/.."
MODE="${1:-build}"

if [ -z "${IN_CONTAINER:-}" ]; then
  docker build -q -t periscope-windows-builder -f tool/windows-builder.Dockerfile tool >/dev/null
  exec docker run --rm --memory="${PERISCOPE_DOCKER_MEM:-6g}" --memory-swap="${PERISCOPE_DOCKER_MEM:-6g}" -e IN_CONTAINER=1 -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)" -e MODE="$MODE" -e PROFILE -e CARGO_BUILD_JOBS \
    -v "$PWD":/src -w /src \
    -v periscope-win-cargo:/root/.cargo \
    -v periscope-win-rustup:/root/.rustup \
    -v "${PERISCOPE_WIN_TARGET:-periscope-win-target}":/target \
    periscope-windows-builder tool/build_agent_windows.sh "$MODE"
fi

if [ ! -x /root/.cargo/bin/cargo ]; then
  curl -sSf https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain stable >/dev/null
fi
export PATH="/root/.cargo/bin:$PATH"
rustup target add x86_64-pc-windows-gnu >/dev/null 2>&1 || true

export CARGO_TARGET_DIR=/target
export CARGO_TARGET_X86_64_PC_WINDOWS_GNU_LINKER=x86_64-w64-mingw32-gcc
export CC_x86_64_pc_windows_gnu=x86_64-w64-mingw32-gcc
export CXX_x86_64_pc_windows_gnu=x86_64-w64-mingw32-g++
export AR_x86_64_pc_windows_gnu=x86_64-w64-mingw32-ar
# C++ built in (OpenH264, the software H.264 encoder) links its standard
# library in too: the agent stays one exe, with no libstdc++-6.dll beside it.
export CXXSTDLIB_x86_64_pc_windows_gnu="static=stdc++"
export CARGO_TARGET_X86_64_PC_WINDOWS_GNU_RUSTFLAGS="-L native=$(dirname "$(x86_64-w64-mingw32-g++ -print-file-name=libstdc++.a)")"
export PKG_CONFIG_ALLOW_CROSS=1
export PKG_CONFIG_PATH=/opt/ffmpeg/lib/pkgconfig
export PKG_CONFIG_ALL_STATIC=1
export FFMPEG_DIR=/opt/ffmpeg
# The bundled C (libopus) is built by MinGW with the stack protector and
# fortify on, whose helper symbols (__stack_chk_fail, __memcpy_chk) MinGW
# doesn't link by default. FFmpeg is already built without them; build the
# rest the same way so the final link resolves.
export CFLAGS_x86_64_pc_windows_gnu="-fno-stack-protector -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0"
export CXXFLAGS_x86_64_pc_windows_gnu="-fno-stack-protector -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=0"

cd rust
if [ "$MODE" = "check" ]; then
  cargo check --profile quick --target x86_64-pc-windows-gnu -p periscope-agent --features portable
  exit 0
fi
# The agent's tests, built for Windows to run there (the Windows-only ones
# are #[ignore]d: run them on a test VM with --ignored)
# -> build/periscope-agent-tests-windows-x64.exe
if [ "$MODE" = "test" ]; then
  export CARGO_TARGET_X86_64_PC_WINDOWS_GNU_RUSTFLAGS="$CARGO_TARGET_X86_64_PC_WINDOWS_GNU_RUSTFLAGS -C link-arg=-Wl,-Bstatic -C link-arg=-lssp -C link-arg=-Wl,-Bdynamic -C link-arg=-ladvapi32 -C link-arg=-lmingwex -C link-arg=-lmsvcrt -C link-arg=-lstrmiids -C link-arg=-lmfuuid -C link-arg=-lole32"
  cargo test --profile quick --target x86_64-pc-windows-gnu -p periscope-agent --features portable --bin periscope-agent --no-run
  # Again, built now, for where it put the test binary.
  exe=$(cargo test --profile quick --target x86_64-pc-windows-gnu -p periscope-agent --features portable --bin periscope-agent --no-run --message-format=json \
    | grep '"test":true' | grep -o '"executable":"[^"]*"' | sed 's/"executable":"\(.*\)"/\1/' | tail -1)
  mkdir -p ../build
  cp "$exe" ../build/periscope-agent-tests-windows-x64.exe
  chown "$HOST_UID:$HOST_GID" ../build ../build/periscope-agent-tests-windows-x64.exe
  ls -la ../build/periscope-agent-tests-windows-x64.exe
  exit 0
fi
# The app's hardware decoder library (periscope-hwdec), from the same FFmpeg:
# a DLL with a plain C interface, which the Windows app (built with MSVC in
# CI) loads beside its exe -> build/periscope_hwdec.dll.
if [ "$MODE" = "hwdec" ]; then
  PROFILE="${PROFILE:-release}"
  cargo rustc --profile "$PROFILE" --target x86_64-pc-windows-gnu -p periscope-hwdec --features portable --crate-type cdylib \
    -- -C link-arg=-ladvapi32 -C link-arg=-lmingwex -C link-arg=-lmsvcrt \
       -C link-arg=-lstrmiids -C link-arg=-lmfuuid -C link-arg=-lole32 -C link-arg=-lbcrypt
  out=../build/periscope_hwdec.dll
  mkdir -p ../build
  cp "/target/x86_64-pc-windows-gnu/$PROFILE/periscope_hwdec.dll" "$out"
  x86_64-w64-mingw32-strip "$out" || true
  chown "$HOST_UID:$HOST_GID" ../build "$out"
  echo "What it needs from Windows:"
  x86_64-w64-mingw32-objdump -p "$out" | awk '/DLL Name/ {print "  " $3}'
  ls -la "$out"
  exit 0
fi
# Rebuild libopus with the flags above once, when its cached object predates
# them (a marker says it's been done); not on every build, which cost a
# C compile of the whole library each time.
if [ ! -f /target/.opus-flags-v1 ]; then
  rm -rf /target/x86_64-pc-windows-gnu/*/build/*opus* /target/x86_64-pc-windows-gnu/*/deps/*opus* 2>/dev/null || true
  touch /target/.opus-flags-v1
fi
# PROFILE=image (dev server images) builds fast; release by default.
PROFILE="${PROFILE:-release}"
# -lstrmiids again at the end: FFmpeg's Media Foundation encoder references
# IID_ICodecAPI from it, and a single-pass linker needs it after avcodec.
cargo rustc --profile "$PROFILE" --target x86_64-pc-windows-gnu -p periscope-agent --features portable \
  -- -C link-arg=-Wl,-Bstatic -C link-arg=-lssp -C link-arg=-Wl,-Bdynamic \
     -C link-arg=-ladvapi32 -C link-arg=-lmingwex -C link-arg=-lmsvcrt \
     -C link-arg=-lstrmiids -C link-arg=-lmfuuid -C link-arg=-lole32
out=../build/periscope-agent-windows-x64.exe
mkdir -p ../build
cp "/target/x86_64-pc-windows-gnu/$PROFILE/periscope-agent.exe" "$out"
x86_64-w64-mingw32-strip "$out" || true
chown "$HOST_UID:$HOST_GID" ../build "$out"
ls -la "$out"
