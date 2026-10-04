#!/usr/bin/env bash
# One version for all of Periscope: the app, the agent, the server and its
# web console are released together from one tag, so they carry the same
# number. Run this in the release commit, before tagging:
#
#   tool/set_version.sh 1.0.0-dev09      # stamp every version file
#   tool/set_version.sh --check 1.0.0-dev09   # fail unless they all say it
#
# Which agent build a computer runs is still told apart by the build (a hash
# of the program), so a rebuild without a new version is still offered as an
# update.
set -euo pipefail
cd "$(dirname "$0")/.."

check=0
if [[ "${1:-}" == "--check" ]]; then check=1; shift; fi
version="${1:?usage: tool/set_version.sh [--check] VERSION, e.g. 1.0.0-dev09}"
if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]]; then
  echo "not a version: $version" >&2
  exit 1
fi

cargo=rust/Cargo.toml
web=rust/crates/periscope-server/web/package.json

# Whether every version file says $version.
check_all() {
  local bad=0
  grep -q "^version = \"$version\"$" "$cargo" || { echo "$cargo: not $version" >&2; bad=1; }
  grep -q "^version: $version+" pubspec.yaml || { echo "pubspec.yaml: not $version" >&2; bad=1; }
  grep -q "^  \"version\": \"$version\",$" "$web" || { echo "$web: not $version" >&2; bad=1; }
  return $bad
}

if (( check )); then
  check_all
  exit $?
fi

# The build number after "+" is left as it is: release builds stamp their own.
sed -i "/^\[workspace.package\]/,/^\[/ s/^version = \".*\"$/version = \"$version\"/" "$cargo"
sed -i "s/^version: [^+]*+/version: $version+/" pubspec.yaml
sed -i "0,/^  \"version\": \".*\",$/ s//  \"version\": \"$version\",/" "$web"
# The lock file carries the crates' versions too.
(cd rust && cargo update --workspace --offline >/dev/null 2>&1 || cargo metadata --format-version 1 >/dev/null)
(cd rust/crates/periscope-server/web && npm version "$version" --no-git-tag-version --allow-same-version >/dev/null)
check_all
echo "Periscope is now $version"
