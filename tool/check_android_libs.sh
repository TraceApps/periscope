#!/usr/bin/env bash
#
# Fails if a native library in an APK needs a shared library that is neither
# in the APK nor part of Android itself. Such an APK installs fine and then
# shows a black screen at launch, because the Rust library cannot load; that
# happened once with libc++_shared.so.
#
#   tool/check_android_libs.sh build/app/outputs/flutter-apk/app-release.apk
set -euo pipefail

apk="${1:-build/app/outputs/flutter-apk/app-release.apk}"
readelf=$(ls "${ANDROID_HOME:-$HOME/Android/Sdk}"/ndk/*/toolchains/llvm/prebuilt/*/bin/llvm-readelf | tail -1)

# Libraries every Android device provides to apps (NDK stable APIs).
system="libc.so libm.so libdl.so liblog.so libandroid.so libz.so libaaudio.so
libEGL.so libGLESv2.so libGLESv3.so libvulkan.so libjnigraphics.so
libmediandk.so libOpenSLES.so libnativewindow.so libsync.so libcamera2ndk.so"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
unzip -q -o "$apk" 'lib/*' -d "$work"

status=0
for abi_dir in "$work"/lib/*/; do
  abi=$(basename "$abi_dir")
  bundled=$(ls "$abi_dir")
  for so in "$abi_dir"*.so; do
    for need in $("$readelf" -d "$so" | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p'); do
      if ! grep -qw -- "$need" <<<"$system $bundled"; then
        echo "$abi/$(basename "$so") needs $need, which is not in the APK or Android"
        status=1
      fi
    done
  done
done

[ $status -eq 0 ] && echo "Android native libraries: OK ($apk)"
exit $status
