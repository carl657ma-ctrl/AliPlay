#!/usr/bin/env bash
set -euo pipefail

BUNDLE="${1:-AliPlay/Resources/AppIcon.icon}"
[[ -d "$BUNDLE" && -f "$BUNDLE/icon.json" ]] || {
  echo "ERROR: Missing .icon bundle or icon.json at $BUNDLE" >&2
  exit 1
}

OUT="$(mktemp -d)"
trap 'rm -rf "$OUT"' EXIT

NAME="$(basename "$BUNDLE" .icon)"
PLIST="$OUT/partial-info.plist"

echo "Validating layered Liquid Glass icon bundle: $BUNDLE"
xcrun actool "$BUNDLE" \
  --compile "$OUT" \
  --app-icon "$NAME" \
  --include-all-app-icons \
  --platform iphoneos \
  --minimum-deployment-target 26.0 \
  --target-device iphone \
  --target-device ipad \
  --output-partial-info-plist "$PLIST" \
  --errors --warnings --notices \
  --output-format human-readable-text

[[ -f "$OUT/Assets.car" ]] || {
  echo "ERROR: actool did not produce Assets.car for $BUNDLE" >&2
  exit 1
}

echo "OK: Compiled $OUT/Assets.car ($(du -h "$OUT/Assets.car" | awk '{print $1}'))"
if [[ -f "$PLIST" ]]; then
  echo "Partial Info.plist:"
  plutil -p "$PLIST"
fi
