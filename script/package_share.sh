#!/usr/bin/env bash
set -euo pipefail

# Builds a universal Release app independently of the running development app.
# Developer ID signing requires WEATHER_SIGN_IDENTITY.
# For distribution use release.sh, which also notarizes, staples, and verifies.
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
source "$ROOT_DIR/Config/Version.xcconfig"
VERSION="$MARKETING_VERSION"
if [[ "${1:-}" == "--print-version" ]]; then printf '%s\n' "$VERSION"; exit 0; fi
[[ "$#" == 0 ]] || { echo "Usage: $0 [--print-version]" >&2; exit 2; }
/usr/bin/python3 "$ROOT_DIR/script/embed_sparkle.py" --validate-config "$ROOT_DIR/Config/Updates.plist"
SIGN_IDENTITY="${WEATHER_SIGN_IDENTITY:?Set WEATHER_SIGN_IDENTITY to a Developer ID Application identity}"
[[ "$SIGN_IDENTITY" == "Developer ID Application: "* ]] || {
  echo "Sharing requires a Developer ID Application identity." >&2
  exit 1
}
CACHE_ROOT="${WEATHER_SHARE_BUILD_ROOT:-/private/tmp/window-weather-share-universal}"
STAGE_ROOT="$(mktemp -d /private/tmp/window-weather-package.XXXXXX)"
PACKAGE_NAME="WindowWeather-$VERSION-macOS"
PACKAGE_DIR="$STAGE_ROOT/$PACKAGE_NAME"
APP_BUNDLE="$PACKAGE_DIR/WindowWeather.app"
OUTPUT_DIR="$ROOT_DIR/dist/releases/$VERSION"
ZIP_PATH="$OUTPUT_DIR/WindowWeather-$VERSION-macOS-universal.zip"
mkdir -p "$PACKAGE_DIR" "$OUTPUT_DIR"
/bin/bash "$ROOT_DIR/script/build_direct.sh" Release "$CACHE_ROOT" "$APP_BUNDLE" "$SIGN_IDENTITY"
ARCHITECTURES="$(/usr/bin/lipo -archs "$APP_BUNDLE/Contents/MacOS/WindowWeather")"
[[ " $ARCHITECTURES " == *" arm64 "* && " $ARCHITECTURES " == *" x86_64 "* ]]
/usr/bin/plutil -lint "$APP_BUNDLE/Contents/Info.plist"
/usr/bin/ditto -c -k --keepParent --norsrc --noextattr "$APP_BUNDLE" "$ZIP_PATH"
/usr/bin/python3 - "$STAGE_ROOT" "$PACKAGE_DIR" "$APP_BUNDLE" "$ZIP_PATH" "$OUTPUT_DIR/package-state.json" <<'PY'
import json, pathlib, sys
state = dict(zip(('stage_root', 'package_dir', 'app_bundle', 'zip_path'), sys.argv[1:5]))
pathlib.Path(sys.argv[5]).write_text(json.dumps(state, indent=2) + '\n')
print(json.dumps(state, indent=2))
PY
