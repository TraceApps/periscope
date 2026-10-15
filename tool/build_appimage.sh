#!/usr/bin/env bash
#
# Builds a Periscope AppImage from the Flutter Linux release bundle.
#
#   tool/build_appimage.sh                  # flutter build + package
#   SKIP_BUILD=1 tool/build_appimage.sh     # package an existing bundle
#   BUILD_NAME=1.0.0-dev04 tool/build_appimage.sh
#   OUT=build/other.AppImage tool/build_appimage.sh  # while the usual one runs
#
# Output: build/Periscope-$ARCH.AppImage (ARCH x86_64 by default, or aarch64
# on an arm64 machine; Flutter cannot cross-compile Linux desktop).
#
# An AppImage inherits the glibc of the machine that builds it, so a widely
# usable one is built in CI on an older base (.github/workflows/linux.yml);
# one built here runs on this machine and anything as new.
set -euo pipefail

APP_ID="app.periscope.remote"
BIN="periscope"
ARCH="${ARCH:-x86_64}"
case "$ARCH" in
  x86_64)  flutter_arch="x64" ;;
  aarch64) flutter_arch="arm64" ;;
  *) echo "Unsupported ARCH: $ARCH (use x86_64 or aarch64)" >&2; exit 1 ;;
esac

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pkg="$root/linux/packaging"
bundle="$root/build/linux/${flutter_arch}/release/bundle"
work="$root/build/appimage"
cache="$work/tools"

# 1. Release build. BUILD_NAME stamps the version, so a tagged CI build
# reports its tag to the updater rather than whatever pubspec says.
if [[ "${SKIP_BUILD:-0}" != "1" ]]; then
  args=(--release)
  [[ -n "${BUILD_NAME:-}" ]] && args+=(--build-name="$BUILD_NAME")
  echo "==> flutter build linux ${args[*]}"
  (cd "$root" && flutter build linux "${args[@]}")
fi
[[ -x "$bundle/$BIN" ]] || { echo "No release bundle at $bundle/$BIN" >&2; exit 1; }

# 2. Tools: linuxdeploy with its GTK plugin, and appimagetool.
mkdir -p "$cache"
fetch() {
  if [[ ! -x "$2" ]]; then
    echo "==> downloading $(basename "$2")"
    wget -qO "$2" "$1"
    chmod +x "$2"
  fi
}
ld="$cache/linuxdeploy-$ARCH.AppImage"
gtk="$cache/linuxdeploy-plugin-gtk.sh"
tool="$cache/appimagetool-$ARCH.AppImage"
fetch "https://github.com/linuxdeploy/linuxdeploy/releases/download/continuous/linuxdeploy-$ARCH.AppImage" "$ld"
fetch "https://raw.githubusercontent.com/linuxdeploy/linuxdeploy-plugin-gtk/master/linuxdeploy-plugin-gtk.sh" "$gtk"
fetch "https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-$ARCH.AppImage" "$tool"
export PATH="$cache:$PATH"

# 3. The AppDir. Flutter wants lib/ and data/ beside the executable (its
# rpath is $ORIGIN/lib), so the bundle stays whole under usr/bin.
appdir="$work/AppDir"
rm -rf "$appdir"
mkdir -p "$appdir/usr/bin" "$appdir/usr/share/applications" \
  "$appdir/usr/share/icons/hicolor/256x256/apps"
cp -a "$bundle/." "$appdir/usr/bin/"
cp "$pkg/$APP_ID.desktop" "$appdir/usr/share/applications/$APP_ID.desktop"
cp "$root/linux/runner/resources/app_icon.png" \
  "$appdir/usr/share/icons/hicolor/256x256/apps/$APP_ID.png"

# 4. Libraries and GTK. No stripping: linuxdeploy's strip cannot read the
# .relr.dyn sections recent toolchains emit. The system patchelf, because
# linuxdeploy's own is too old for those libraries and corrupts them.
export DEPLOY_GTK_VERSION=3 NO_STRIP=1
if command -v patchelf >/dev/null 2>&1; then
  export PATCHELF="$(command -v patchelf)"
else
  echo "WARNING: no system patchelf (>= 0.18); the AppImage may crash on start." >&2
fi
"$ld" --appimage-extract-and-run \
  --appdir "$appdir" \
  --executable "$appdir/usr/bin/$BIN" \
  --desktop-file "$appdir/usr/share/applications/$APP_ID.desktop" \
  --icon-file "$root/linux/runner/resources/app_icon.png" \
  --icon-filename "$APP_ID" \
  --plugin gtk

# GPU and driver libraries must come from the host: they have to match its
# Mesa or NVIDIA driver, and every graphical system has them.
for lib in libGL.so libEGL.so libGLX libGLdispatch.so libOpenGL.so libglapi.so \
  libvulkan.so libva.so libva-drm.so libva-x11.so libva-wayland.so libdrm.so \
  libgbm.so; do
  rm -f "$appdir"/usr/lib/"$lib"*
done

# The GTK plugin forces GDK_BACKEND=x11, which runs the app through XWayland
# on a Wayland session; prefer Wayland, fall back to X11, honor an override.
if grep -qs 'GDK_BACKEND=x11' "$appdir"/apprun-hooks/*gtk*.sh; then
  sed -i 's|export GDK_BACKEND=x11.*|export GDK_BACKEND="${GDK_BACKEND:-wayland,x11}"|' \
    "$appdir"/apprun-hooks/*gtk*.sh
fi

# The agent, for Settings > This Computer (tool/build_agent.sh builds it).
# Added after linuxdeploy on purpose: it's self-contained, and is copied out
# of the AppImage to run on its own, so nothing here may be rewired for it.
agent="$root/build/periscope-agent-linux-$ARCH"
if [[ -x "$agent" ]]; then
  cp "$agent" "$appdir/usr/bin/periscope-agent"
else
  echo "WARNING: no agent at $agent; Settings > This Computer won't work." >&2
fi

# The hardware decoder library (tool/build_agent.sh with WITH_HWDEC=1), in
# the bundle's lib folder where the app looks for it. After linuxdeploy, as
# the agent: it takes libva and libdrm from the computer (they must match
# its graphics driver), and where they're missing it simply isn't loaded.
hwdec="$root/build/libperiscope_hwdec-linux-$ARCH.so"
if [[ -f "$hwdec" ]]; then
  cp "$hwdec" "$appdir/usr/bin/lib/libperiscope_hwdec.so"
else
  echo "WARNING: no hardware decoder at $hwdec; the app decodes in software." >&2
fi

# 5. Package. No update information: Periscope updates itself in the app.
export ARCH
out="${OUT:-$root/build/Periscope-$ARCH.AppImage}"
"$tool" --appimage-extract-and-run "$appdir" "$out"
echo
echo "==> Built $out"
