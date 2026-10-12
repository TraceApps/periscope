#!/usr/bin/env bash
#
# i18n guard: fails if a likely hardcoded user-facing English string appears
# in lib/ outside the localization layer, so translations don't silently
# regress. A heuristic, not a proof: it matches common widget literals and
# filters an allowlist of brands, protocol names and technical tokens.
#
# If it flags a legitimate literal (a brand, a protocol, a code token), add it
# to ALLOW below. If it flags real copy, move it into lib/l10n/app_en.arb.
set -euo pipefail
cd "$(dirname "$0")/.."

PATTERN="(Text\(|Tab\(text: |tooltip: |labelText: |hintText: |helperText: |title: |subtitle: |label: |message: |content: )'[A-Za-z][^']*'"

ALLOW="message: 'ready'|Periscope|SSH|RDP|VNC|SFTP|SOCKS|NLA|CredSSP|TLS|Tailscale|tailnet|OpenSSH|krdp|x11vnc|Weblate|JetBrains Mono|Inter'|tskey-|-----BEGIN|monospace|https?://|e\.g\.|Ko-fi|periscope-agent install-service|remote\.example\.com|label: 'Agent'"

matches=$(grep -rnoE "$PATTERN" lib --include='*.dart' 2>/dev/null \
  | grep -vE '/l10n/|/src/rust/|_test\.dart' \
  | grep -vE "$ALLOW" || true)

if [ -n "$matches" ]; then
  count=$(printf '%s\n' "$matches" | wc -l)
  echo "i18n guard FAILED: $count hardcoded user-facing strings."
  echo "Move them into lib/l10n/app_en.arb, or add brands and tokens to ALLOW:"
  echo
  echo "$matches"
  exit 1
fi

echo "i18n guard: OK (no hardcoded UI strings)."
