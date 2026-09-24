#!/usr/bin/env bash
#
# Installs a release build for the current user: the bundle under
# ~/.local/lib/periscope, a launcher in ~/.local/bin, and the desktop entry
# and icon so it appears in the application menu.
#
#   flutter build linux --release && linux/packaging/install.sh
set -euo pipefail
cd "$(dirname "$0")/../.."

bundle=build/linux/x64/release/bundle
[ -x "$bundle/periscope" ] || { echo "Build first: flutter build linux --release"; exit 1; }

prefix="${XDG_DATA_HOME:-$HOME/.local/share}"
libdir="$HOME/.local/lib/periscope"

rm -rf "$libdir"
mkdir -p "$libdir" "$HOME/.local/bin" "$prefix/applications" "$prefix/icons/hicolor/256x256/apps"
cp -r "$bundle"/. "$libdir"/
ln -sf "$libdir/periscope" "$HOME/.local/bin/periscope"
install -m 644 linux/runner/resources/app_icon.png "$prefix/icons/hicolor/256x256/apps/app.periscope.periscope.png"
sed "s|^Exec=.*|Exec=$libdir/periscope|" linux/packaging/app.periscope.periscope.desktop \
  > "$prefix/applications/app.periscope.periscope.desktop"
command -v update-desktop-database >/dev/null && update-desktop-database "$prefix/applications" || true
command -v gtk-update-icon-cache >/dev/null && gtk-update-icon-cache -q "$prefix/icons/hicolor" || true
echo "Installed. Periscope is in the application menu, and on PATH as periscope."
