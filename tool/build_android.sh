#!/usr/bin/env bash
#
# Builds the release APK a GitHub release carries, stamped with its version:
#
#   tool/build_android.sh 1.0.0-dev02
#   tool/build_android.sh 1.0.0-dev02 --arm64   # a quicker one, to test on a phone
#
# The version must match the release tag without its "v": the in-app updater
# compares the running version against release tags, so an unstamped build
# (pubspec's plain 1.0.0) would never see a dev build as newer. The Android
# version code is the commit count, so every build installs over the last.
#
# --arm64 builds for 64-bit ARM alone, which every current phone is, in
# about half the time; releases carry 32-bit ARM too.
#
# Also clears the Rust libraries' per-ABI output first (cargokit never cleans
# it, and an ABI left from an earlier build leaks into the APK), keeping
# Cargo's build beside it so only what changed is compiled again. Then checks
# the result: native dependencies, the R8 keep rules, and the signature.
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:?usage: tool/build_android.sh VERSION, e.g. 1.0.0-dev02}"
code=$(git rev-list --count HEAD)

platforms=android-arm64,android-arm
[ "${2:-}" = --arm64 ] && platforms=android-arm64

rm -rf build/periscope_api/jniLibs build/irondash_engine_context/jniLibs

# The folders a build runs in end up inside the APK (the Rust libraries keep
# their sources' paths for panic messages, Dart its plugin registrant's), so
# the build sees this checkout and Cargo's home at neutral paths instead of
# wherever they are on the builder's disk. Checked below.
neutral=/tmp/periscope-build
mkdir -p "$neutral/src" "$neutral/cargo"
command -v bwrap >/dev/null || { echo "bubblewrap (bwrap) is needed to build at a neutral path"; exit 1; }
bwrap --dev-bind / / \
  --bind "$PWD" "$neutral/src" \
  --bind "${CARGO_HOME:-$HOME/.cargo}" "$neutral/cargo" \
  --setenv CARGO_HOME "$neutral/cargo" \
  --chdir "$neutral/src" \
  flutter build apk --release \
  --target-platform "$platforms" \
  --build-name="$version" --build-number="$code"

apk=build/app/outputs/flutter-apk/app-release.apk
tool/check_android_libs.sh "$apk"

grep -q '^io.flutter.view.TextureRegistry -> io.flutter.view.TextureRegistry:' \
  build/app/outputs/mapping/release/mapping.txt ||
  { echo "R8 renamed TextureRegistry: every connection would crash"; exit 1; }

# Nothing in the APK names the builder's home folder or this checkout's.
leaks=$(mktemp -d)
unzip -q -o "$apk" -d "$leaks"
if grep -rlaF -e "$HOME/" -e "$(dirname "$PWD")/" "$leaks" | head -5 | grep .; then
  rm -rf "$leaks"
  echo "The APK carries this computer's folder paths (see the files above)"; exit 1
fi
rm -rf "$leaks"

apksigner=$(ls -d "${ANDROID_HOME:-$HOME/Android/Sdk}"/build-tools/*/apksigner | sort -V | tail -1)
# The TraceApps family key, the one NutriTrace, CookTrace and LiftTrace sign
# with (android/key.properties points at ~/.android/traceapps-release.keystore).
"$apksigner" verify --print-certs "$apk" |
  grep -q 'certificate SHA-256 digest: 3a48b7ac46a209d5d1cc1bf66ae1e6a0188fefe802df0b21718b7ba5fbbde4c6' ||
  { echo "Not signed with the TraceApps release key (android/key.properties)"; exit 1; }

aapt=$(ls -d "${ANDROID_HOME:-$HOME/Android/Sdk}"/build-tools/*/aapt2 | sort -V | tail -1)
"$aapt" dump badging "$apk" | grep -o "versionCode='[0-9]*' versionName='[^']*'"

# Released under the name the other apps use: Periscope-<version>.apk.
named="build/Periscope-$version.apk"
cp "$apk" "$named"

# Periscope signed with a key of its own before 1.0: a phone with such a
# build updates over this one because the APK carries the old key's handover
# to the TraceApps key (APK Signature Scheme v3 rotation; Android 9 and
# later, and Android 8 still sees the old key). The lineage and the old
# key's properties live beside the keystores, never in the repository.
lineage="$HOME/.android/periscope-to-traceapps.lineage"
old_props="${PERISCOPE_OLD_KEY_PROPERTIES:-$HOME/.android/periscope-key.properties.bak-2026-10-12}"
if [ -f "$lineage" ] && [ -f "$old_props" ]; then
  prop() { grep -o "^$2=.*" "$1" | cut -d= -f2-; }
  export OSP="$(prop "$old_props" storePassword)" OKP="$(prop "$old_props" keyPassword)"
  export NSP="$(prop android/key.properties storePassword)" NKP="$(prop android/key.properties keyPassword)"
  "$apksigner" sign \
    --ks "$(prop "$old_props" storeFile)" --ks-key-alias "$(prop "$old_props" keyAlias)" --ks-pass env:OSP --key-pass env:OKP \
    --next-signer --ks "$(prop android/key.properties storeFile)" --ks-key-alias "$(prop android/key.properties keyAlias)" --ks-pass env:NSP --key-pass env:NKP \
    --lineage "$lineage" --rotation-min-sdk-version 28 "$named"
  "$apksigner" lineage --in "$named" --print-certs | grep -q '3a48b7ac46a209d5d1cc1bf66ae1e6a0188fefe802df0b21718b7ba5fbbde4c6' ||
    { echo "The rotation to the TraceApps key isn't in $named"; exit 1; }
  echo "Signed with the old key's handover to the TraceApps key"
else
  echo "No key rotation (no $lineage): earlier builds can't update over this one"
fi
echo "Built $named"
