#!/usr/bin/env bash
set -euo pipefail

# Both local and Developer ID builds use Xcode's extension embedding and
# App Intents metadata extraction. The Store scheme has no Sparkle dependency.
[[ $# == 4 ]] || { echo "Usage: $0 Debug|Release CACHE_ROOT NEW_APP_PATH SIGN_IDENTITY" >&2; exit 2; }
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
CONFIGURATION="$1"
APP_BUNDLE="$3"
IDENTITY="$4"
[[ ! -e "$APP_BUNDLE" && "$APP_BUNDLE" == */WindowWeather.app ]] || {
  echo "Provide a fresh staging path ending in /WindowWeather.app." >&2; exit 2
}
case "$CONFIGURATION" in
  Debug) BUILD_SETTINGS=(-destination "platform=macOS,arch=$(uname -m)" ONLY_ACTIVE_ARCH=YES) ;;
  Release) BUILD_SETTINGS=(-destination 'generic/platform=macOS' ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64') ;;
  *) echo "Expected Debug or Release." >&2; exit 2 ;;
esac
mkdir -p "$2"
CACHE_ROOT="$(cd "$2" && pwd -P)"
RESOLVE_OPTIONS=(--scratch-path "$CACHE_ROOT" --cache-path "$CACHE_ROOT/swiftpm-cache" --force-resolved-versions)
if [[ "${WEATHER_DISABLE_SWIFTPM_SANDBOX:-0}" == "1" ]]; then RESOLVE_OPTIONS+=(--disable-sandbox); fi
swift package "${RESOLVE_OPTIONS[@]}" resolve
export WEATHER_SPARKLE_XCFRAMEWORK="$CACHE_ROOT/artifacts/sparkle/Sparkle/Sparkle.xcframework"
test -s "$WEATHER_SPARKLE_XCFRAMEWORK/Info.plist"
xcodegen generate --spec project-direct.yml --quiet
xcodebuild -project WindowWeatherDirect.xcodeproj -scheme WindowWeather \
  -configuration "$CONFIGURATION" -derivedDataPath "$CACHE_ROOT/xcode" \
  "${BUILD_SETTINGS[@]}" CODE_SIGNING_ALLOWED=NO ENABLE_DEBUG_DYLIB=NO -quiet build

/usr/bin/ditto --norsrc --noextattr \
  "$CACHE_ROOT/xcode/Build/Products/$CONFIGURATION/WindowWeather.app" "$APP_BUNDLE"
WIDGET="$APP_BUNDLE/Contents/PlugIns/WeatherWidgets.appex"
SIGN_OPTIONS=(--force --sign "$IDENTITY")
if [[ "$IDENTITY" != "-" ]]; then SIGN_OPTIONS+=(--options runtime --timestamp); fi
/usr/bin/codesign "${SIGN_OPTIONS[@]}" --entitlements "$ROOT_DIR/Config/WeatherWidgets.entitlements" "$WIDGET"
/usr/bin/python3 "$ROOT_DIR/script/embed_sparkle.py" "$CACHE_ROOT" "$APP_BUNDLE" "$IDENTITY"
/usr/bin/codesign "${SIGN_OPTIONS[@]}" "$APP_BUNDLE"
/usr/bin/codesign --verify --deep --strict "$APP_BUNDLE"
/usr/bin/python3 "$ROOT_DIR/script/verify_widgets.py" "$APP_BUNDLE"
/usr/bin/python3 "$ROOT_DIR/script/verify_localizations.py" "$APP_BUNDLE" \
  --extracted "$CACHE_ROOT/xcode/Build/Intermediates.noindex/WindowWeatherDirect.build/$CONFIGURATION"
