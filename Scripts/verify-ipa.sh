#!/usr/bin/env bash
set -euo pipefail

IPA_PATH="${1:-build/AliPlay-unsigned.ipa}"
MAX_IPA_MB=120

[[ -f "$IPA_PATH" ]] || {
  echo "ERROR: IPA not found at $IPA_PATH" >&2
  exit 1
}

echo "=== 1. IPA File Size ==="
IPA_BYTES=$(stat -f%z "$IPA_PATH" 2>/dev/null || stat -c%s "$IPA_PATH")
IPA_MB=$(awk "BEGIN { printf \"%.2f\", $IPA_BYTES / 1048576 }")
echo "IPA: $IPA_PATH"
echo "Exact size: $IPA_BYTES bytes ($IPA_MB MB)"
awk "BEGIN { exit ($IPA_BYTES <= $MAX_IPA_MB * 1048576) ? 0 : 1 }" || {
  echo "ERROR: IPA size ${IPA_MB} MB exceeds budget of ${MAX_IPA_MB} MB" >&2
  exit 1
}

echo ""
echo "=== 2. IPA Zip Structure (top entries) ==="
unzip -l "$IPA_PATH" | head -60

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
unzip -q "$IPA_PATH" -d "$WORK_DIR"

APP_DIR="$WORK_DIR/Payload/AliPlay.app"
[[ -d "$APP_DIR" ]] || {
  echo "ERROR: Payload/AliPlay.app missing inside IPA" >&2
  exit 1
}

INFO_PLIST="$APP_DIR/Info.plist"
[[ -f "$INFO_PLIST" ]] || {
  echo "ERROR: Info.plist missing inside AliPlay.app" >&2
  exit 1
}

echo ""
echo "=== 3. Info.plist Integrity & Core Metadata ==="
plutil -lint "$INFO_PLIST"
JSON_PLIST="$WORK_DIR/info.json"
plutil -convert json -o "$JSON_PLIST" "$INFO_PLIST"

python3 - "$JSON_PLIST" <<'PY'
import json, sys

with open(sys.argv[1], "r", encoding="utf-8") as f:
    info = json.load(f)

def assert_eq(key, expected):
    actual = info.get(key)
    print(f"  {key}: {actual}")
    if actual != expected:
        raise SystemExit(f"ERROR: Expected {key} == {expected!r}, got {actual!r}")

assert_eq("CFBundleIdentifier", "com.ali.aliplay")
assert_eq("CFBundleDisplayName", "AliPlay")
assert_eq("MinimumOSVersion", "26.0")
assert_eq("LSSupportsOpeningDocumentsInPlace", True)
assert_eq("UIFileSharingEnabled", True)

print(f"  CFBundleShortVersionString: {info.get('CFBundleShortVersionString')}")
print(f"  CFBundleVersion: {info.get('CFBundleVersion')}")
primary_icon = info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {})
icon_name = info.get("CFBundleIconName") or primary_icon.get("CFBundleIconName")
print(f"  CFBundleIconName: {icon_name}")
if not icon_name:
    raise SystemExit("ERROR: CFBundleIconName missing from compiled Info.plist")

bg = info.get("UIBackgroundModes", [])
print(f"  UIBackgroundModes: {bg}")
if "audio" not in bg:
    raise SystemExit("ERROR: UIBackgroundModes missing 'audio'")

doc_types = info.get("CFBundleDocumentTypes", [])
imported_types = info.get("UTImportedTypeDeclarations", [])

registered_utis = set()
for dt in doc_types:
    role = dt.get("CFBundleTypeRole")
    rank = dt.get("LSHandlerRank")
    if role != "Viewer" or not rank:
        raise SystemExit(f"ERROR: Invalid CFBundleDocumentTypes entry: {dt}")
    for uti in dt.get("LSItemContentTypes", []):
        registered_utis.add(uti)

imported_map = {}
for decl in imported_types:
    uti = decl.get("UTTypeIdentifier")
    exts = decl.get("UTTypeTagSpecification", {}).get("public.filename-extension", [])
    if uti and exts:
        imported_map[uti] = [e.lower() for e in exts]

system_map = {
    "public.mpeg-4": ["mp4"],
    "com.apple.m4v-video": ["m4v"],
    "com.apple.quicktime-movie": ["mov"],
    "public.avi": ["avi"],
    "public.mpeg": ["mpg", "mpeg"],
    "public.3gpp": ["3gp"],
    "public.3gpp2": ["3g2"],
    "public.mpeg-2-transport-stream": ["ts"],
    "public.iso-image": ["iso"],
}

registered_exts = set()
for uti in registered_utis:
    registered_exts.update(imported_map.get(uti, []))
    registered_exts.update(system_map.get(uti, []))

required_video = [
    "mkv", "webm", "avi", "ts", "m2ts", "mts", "wmv", "flv", "rmvb",
    "ogv", "divx", "vob", "mpg", "mpeg", "mxf", "wtv", "iso", "mp4",
    "m4v", "mov", "3gp"
]
required_subs = ["srt", "ass", "ssa", "vtt", "sub", "sup", "idx"]

missing_video = [e for e in required_video if e not in registered_exts]
missing_subs = [e for e in required_subs if e not in registered_exts]

print(f"  Registered UTIs ({len(registered_utis)}): {', '.join(sorted(registered_utis))}")
print(f"  Registered Extensions ({len(registered_exts)}): {', '.join(sorted(registered_exts))}")

if missing_video:
    raise SystemExit(f"ERROR: Missing required video extensions: {missing_video}")
if missing_subs:
    raise SystemExit(f"ERROR: Missing required subtitle extensions: {missing_subs}")
print("  OK: All 21 required video extensions and 7 subtitle extensions verified!")
PY

echo ""
echo "=== 4. Architecture Verification (arm64) ==="
BINARY="$APP_DIR/AliPlay"
[[ -f "$BINARY" ]] || {
  echo "ERROR: Executable AliPlay missing inside AliPlay.app" >&2
  exit 1
}
ARCH_INFO=$(lipo -info "$BINARY")
echo "  $ARCH_INFO"
echo "$ARCH_INFO" | grep -q "arm64" || {
  echo "ERROR: AliPlay executable is not arm64" >&2
  exit 1
}

echo ""
echo "=== 5. Embedded Frameworks ==="
if [[ -d "$APP_DIR/Frameworks" ]]; then
  ls -la "$APP_DIR/Frameworks"
  for fw in "$APP_DIR/Frameworks"/*.framework; do
    [[ -d "$fw" ]] || continue
    fw_name=$(basename "$fw" .framework)
    if [[ -f "$fw/$fw_name" ]]; then
      fw_arch=$(lipo -info "$fw/$fw_name")
      echo "  Framework $fw_name: $fw_arch"
      echo "$fw_arch" | grep -q "arm64" || {
        echo "ERROR: Embedded framework $fw_name missing arm64 slice" >&2
        exit 1
      }
    fi
  done
else
  echo "  (No embedded frameworks in this stage)"
fi

echo ""
echo "=== 6. Icon & Privacy Manifest Verification ==="
[[ -f "$APP_DIR/Assets.car" ]] || {
  echo "ERROR: Assets.car missing from AliPlay.app (AppIcon.icon did not compile)" >&2
  exit 1
}
echo "  Assets.car size: $(du -h "$APP_DIR/Assets.car" | awk '{print $1}')"
if command -v xcrun >/dev/null 2>&1; then
  xcrun --sdk iphoneos assetutil --info "$APP_DIR/Assets.car" | grep -E '"Name"|"RenditionName"|"Icon"' | head -30 || true
fi

[[ -f "$APP_DIR/PrivacyInfo.xcprivacy" ]] || {
  echo "ERROR: PrivacyInfo.xcprivacy missing from AliPlay.app" >&2
  exit 1
}
plutil -lint "$APP_DIR/PrivacyInfo.xcprivacy"
echo "  OK: PrivacyInfo.xcprivacy present and valid"

echo ""
echo "=== 7. Localization Bundles ==="
ls -d "$APP_DIR"/*.lproj 2>/dev/null || echo "  (Checking compiled strings)"
ls -la "$APP_DIR/en.lproj" "$APP_DIR/ar.lproj" 2>/dev/null || true

echo ""
echo "ALL IPA CHECKS PASSED! Exact IPA size: $IPA_MB MB ($IPA_BYTES bytes)"
