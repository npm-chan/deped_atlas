#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# Build an installable iPhone package (.ipa) for AIRA (AIRAMP).
#
# Run this on macOS with Xcode and the Flutter SDK installed.
#
# Modes:
#   --unsigned   Build without code signing and wrap Runner.app into an .ipa.
#                Use this when you will sign/install with Sideloadly, AltStore,
#                Apple Configurator or another re-signing tool.
#   --signed     Build and export a signed .ipa. Needs an Apple Developer team.
#                Set TEAM_ID (or pass --team) and choose an export method.
#
# Examples:
#   ./scripts/build_ios_ipa.sh --unsigned
#   TEAM_ID=ABCDE12345 ./scripts/build_ios_ipa.sh --signed --method ad-hoc
#   TEAM_ID=ABCDE12345 ./scripts/build_ios_ipa.sh --signed --method app-store
# ---------------------------------------------------------------------------
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"

APP_NAME="AIRA"
MODE="unsigned"
METHOD="ad-hoc"
TEAM_ID="${TEAM_ID:-${IOS_TEAM_ID:-}}"

usage() {
  sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --unsigned) MODE="unsigned"; shift ;;
    --signed)   MODE="signed"; shift ;;
    --method)   METHOD="${2:?Missing value for --method}"; shift 2 ;;
    --team)     TEAM_ID="${2:?Missing value for --team}"; shift 2 ;;
    -h|--help)  usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERROR: iOS builds need macOS with Xcode. This machine is $(uname -s)." >&2
  echo "Use GitHub Actions (see .github/workflows/build-ios-ipa.yml) or a Mac." >&2
  exit 1
fi

for tool in flutter xcodebuild; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "ERROR: '$tool' was not found. Install Xcode and the Flutter SDK first." >&2
    exit 1
  fi
done

# Some plugins (flutter_local_notifications, flutter_tts, path_provider_foundation)
# still use CocoaPods, and Flutter creates the Podfile automatically when needed.
if ! command -v pod >/dev/null 2>&1; then
  echo "WARNING: CocoaPods ('pod') was not found. Install it with: sudo gem install cocoapods" >&2
fi

echo "==> Flutter version"
flutter --version

echo "==> Getting Dart packages"
flutter pub get

mkdir -p dist

if [[ "$MODE" == "unsigned" ]]; then
  echo "==> Building iOS release (no code signing)"
  flutter build ios --release --no-codesign

  APP_PATH="build/ios/iphoneos/Runner.app"
  if [[ ! -d "$APP_PATH" ]]; then
    echo "ERROR: $APP_PATH not found after the build." >&2
    exit 1
  fi

  echo "==> Packing unsigned IPA"
  STAGE_DIR="$(mktemp -d)"
  trap 'rm -rf "$STAGE_DIR"' EXIT
  mkdir -p "$STAGE_DIR/Payload"
  cp -R "$APP_PATH" "$STAGE_DIR/Payload/Runner.app"

  VERSION="$(grep -E '^version:' pubspec.yaml | awk '{print $2}' | cut -d'+' -f1)"
  OUT_IPA="$PROJECT_DIR/dist/${APP_NAME}-${VERSION}-unsigned.ipa"
  rm -f "$OUT_IPA"
  (cd "$STAGE_DIR" && zip -qry "$OUT_IPA" Payload)

  echo ""
  echo "IPA ready: $OUT_IPA"
  echo "Sign and install it with Sideloadly, AltStore or a Mac (Apple Configurator / Xcode)."
  exit 0
fi

# ----------------------------- Signed build -------------------------------
if [[ -z "$TEAM_ID" ]]; then
  echo "ERROR: Signed builds need an Apple Developer Team ID." >&2
  echo "Find it at https://developer.apple.com/account (Membership details), then run:" >&2
  echo "  TEAM_ID=ABCDE12345 ./scripts/build_ios_ipa.sh --signed --method $METHOD" >&2
  exit 1
fi

echo "==> Using Apple team $TEAM_ID (export method: $METHOD)"
# The Xcode project includes ios/Flutter/Team.xcconfig when it exists.
printf 'DEVELOPMENT_TEAM = %s\n' "$TEAM_ID" > ios/Flutter/Team.xcconfig

EXPORT_PLIST="$PROJECT_DIR/build/ios/ExportOptions.plist"
mkdir -p "$(dirname "$EXPORT_PLIST")"
cat > "$EXPORT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key>
  <string>${METHOD}</string>
  <key>teamID</key>
  <string>${TEAM_ID}</string>
  <key>signingStyle</key>
  <string>automatic</string>
  <key>stripSwiftSymbols</key>
  <true/>
  <key>compileBitcode</key>
  <false/>
  <key>uploadSymbols</key>
  <false/>
</dict>
</plist>
EOF

echo "==> Building signed iOS archive and exporting IPA"
flutter build ipa --release --export-options-plist="$EXPORT_PLIST"

IPA_FILE="$(find build/ios/ipa -maxdepth 1 -name '*.ipa' | head -n 1)"
if [[ -z "$IPA_FILE" ]]; then
  echo "ERROR: No .ipa was exported. Check the Xcode signing settings." >&2
  exit 1
fi

VERSION="$(grep -E '^version:' pubspec.yaml | awk '{print $2}' | cut -d'+' -f1)"
OUT_IPA="$PROJECT_DIR/dist/${APP_NAME}-${VERSION}-${METHOD}.ipa"
cp "$IPA_FILE" "$OUT_IPA"

echo ""
echo "IPA ready: $OUT_IPA"
echo "Install options: Apple Configurator / Xcode (ad-hoc or development),"
echo "or upload to App Store Connect / TestFlight (app-store)."
