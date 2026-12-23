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
#   --signed     Build and export a signed .ipa. Needs an Apple Developer team
#                (--team or TEAM_ID), signed in to Xcode, or an App Store
#                Connect API key (ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH).
#                Export method (--method):
#                  testflight  -> App Store Connect build (TestFlight / App Store)
#                  ad-hoc      -> installs only on registered iPhones
#                (app-store / app-store-connect are accepted as aliases of testflight)
#   --build-number N  Set the build number (CFBundleVersion). Default: pubspec.yaml.
#
# Examples:
#   ./scripts/build_ios_ipa.sh --unsigned
#   TEAM_ID=ABCDE12345 ./scripts/build_ios_ipa.sh --signed --method testflight
#   TEAM_ID=ABCDE12345 ./scripts/build_ios_ipa.sh --signed --method ad-hoc
#   TEAM_ID=ABCDE12345 ASC_KEY_ID=XXXXXXXXXX ASC_ISSUER_ID=<uuid> \
#     ASC_KEY_PATH=~/Downloads/AuthKey_XXXXXXXXXX.p8 \
#     ./scripts/build_ios_ipa.sh --signed --method testflight --build-number 3
# ---------------------------------------------------------------------------
set -euo pipefail

SCRIPT_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$PROJECT_DIR"

APP_NAME="AIRA"
MODE="unsigned"
METHOD="ad-hoc"
TEAM_ID="${TEAM_ID:-${IOS_TEAM_ID:-}}"
BUILD_NUMBER="${BUILD_NUMBER:-}"

usage() {
  sed -n '2,/^set -euo/{/^set -euo/d;p;}' "$SCRIPT_PATH" | sed 's/^# \{0,1\}//'
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --unsigned) MODE="unsigned"; shift ;;
    --signed)   MODE="signed"; shift ;;
    --method)   METHOD="${2:?Missing value for --method}"; shift 2 ;;
    --team)     TEAM_ID="${2:?Missing value for --team}"; shift 2 ;;
    --build-number) BUILD_NUMBER="${2:?Missing value for --build-number}"; shift 2 ;;
    -h|--help)  usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "ERROR: iOS builds need macOS with Xcode. This machine is $(uname -s)." >&2
  echo "Use GitHub Actions (see .github/workflows/build-ios-ipa.yml or build-ios-ipa-signed.yml) or a Mac." >&2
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
  echo "  TEAM_ID=ABCDE12345 ./scripts/build_ios_ipa.sh --signed --method testflight" >&2
  exit 1
fi

case "$METHOD" in
  ad-hoc|adhoc)                        METHOD="ad-hoc" ;;
  testflight|app-store|app-store-connect) METHOD="testflight" ;;
  *) echo "ERROR: Unknown --method '$METHOD'. Use 'testflight' or 'ad-hoc'." >&2; exit 1 ;;
esac

# Xcode 26 renamed the export methods: app-store -> app-store-connect,
# ad-hoc -> release-testing. Older Xcode needs the old names.
XCODE_MAJOR="$(xcodebuild -version | awk '/^Xcode /{split($2,v,"."); print v[1]; exit}')"
XCODE_MAJOR="${XCODE_MAJOR:-0}"
if [[ "$XCODE_MAJOR" -ge 26 ]]; then
  if [[ "$METHOD" == "testflight" ]]; then EXPORT_METHOD="app-store-connect"; else EXPORT_METHOD="release-testing"; fi
else
  if [[ "$METHOD" == "testflight" ]]; then EXPORT_METHOD="app-store"; else EXPORT_METHOD="ad-hoc"; fi
fi

echo "==> Using Apple team $TEAM_ID (Xcode $XCODE_MAJOR, export method: $EXPORT_METHOD)"
# The Xcode project includes ios/Flutter/Team.xcconfig when it exists.
printf 'DEVELOPMENT_TEAM = %s\n' "$TEAM_ID" > ios/Flutter/Team.xcconfig

# Optional App Store Connect API key, for Macs that are not signed in to Xcode.
ASC_KEY_ID="${ASC_KEY_ID:-}"
ASC_ISSUER_ID="${ASC_ISSUER_ID:-}"
ASC_KEY_PATH="${ASC_KEY_PATH:-}"
AUTH_ARGS=()
if [[ -n "$ASC_KEY_ID" && -n "$ASC_ISSUER_ID" && -n "$ASC_KEY_PATH" ]]; then
  if [[ ! -f "$ASC_KEY_PATH" ]]; then
    echo "ERROR: ASC_KEY_PATH not found: $ASC_KEY_PATH" >&2
    exit 1
  fi
  AUTH_ARGS=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
fi

echo "==> Preparing Flutter build (no signing)"
if [[ -n "$BUILD_NUMBER" ]]; then
  flutter build ios --release --no-codesign --build-number "$BUILD_NUMBER"
else
  flutter build ios --release --no-codesign
fi

EXPORT_PLIST="$PROJECT_DIR/build/ios/ExportOptions.plist"
mkdir -p "$(dirname "$EXPORT_PLIST")"
cat > "$EXPORT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key>
  <string>${EXPORT_METHOD}</string>
  <key>teamID</key>
  <string>${TEAM_ID}</string>
  <key>signingStyle</key>
  <string>automatic</string>
  <key>destination</key>
  <string>export</string>
  <key>stripSwiftSymbols</key>
  <true/>
  <key>compileBitcode</key>
  <false/>
  <key>uploadSymbols</key>
  <true/>
  <key>manageAppVersionAndBuildNumber</key>
  <false/>
</dict>
</plist>
EOF

ARCHIVE_PATH="$PROJECT_DIR/build/ios/Runner.xcarchive"
rm -rf "$ARCHIVE_PATH"

echo "==> Archiving with automatic signing"
ARCHIVE_CMD=(xcodebuild
  -workspace ios/Runner.xcworkspace
  -scheme Runner
  -configuration Release
  -destination 'generic/platform=iOS'
  -archivePath "$ARCHIVE_PATH"
  archive
  -allowProvisioningUpdates
  DEVELOPMENT_TEAM="$TEAM_ID"
  CODE_SIGN_STYLE=Automatic)
if [[ -n "$BUILD_NUMBER" ]]; then ARCHIVE_CMD+=("CURRENT_PROJECT_VERSION=$BUILD_NUMBER"); fi
if [[ ${#AUTH_ARGS[@]} -gt 0 ]]; then ARCHIVE_CMD+=("${AUTH_ARGS[@]}"); fi
"${ARCHIVE_CMD[@]}"

echo "==> Exporting signed IPA"
rm -rf "$PROJECT_DIR/build/ios/ipa"
EXPORT_CMD=(xcodebuild -exportArchive
  -archivePath "$ARCHIVE_PATH"
  -exportPath "$PROJECT_DIR/build/ios/ipa"
  -exportOptionsPlist "$EXPORT_PLIST"
  -allowProvisioningUpdates)
if [[ ${#AUTH_ARGS[@]} -gt 0 ]]; then EXPORT_CMD+=("${AUTH_ARGS[@]}"); fi
"${EXPORT_CMD[@]}"

IPA_FILE="$(find build/ios/ipa -maxdepth 1 -name '*.ipa' | head -n 1)"
if [[ -z "$IPA_FILE" ]]; then
  echo "ERROR: No .ipa was exported. Check the Xcode signing settings, team ID and API key." >&2
  exit 1
fi

VERSION="$(grep -E '^version:' pubspec.yaml | awk '{print $2}' | cut -d'+' -f1)"
OUT_IPA="$PROJECT_DIR/dist/${APP_NAME}-${VERSION}-${METHOD}.ipa"
cp "$IPA_FILE" "$OUT_IPA"

echo ""
echo "IPA ready: $OUT_IPA"
if [[ "$METHOD" == "testflight" ]]; then
  echo "Upload it to App Store Connect / TestFlight with the Transporter app or Xcode Organizer."
  echo "(The GitHub workflow build-ios-ipa-signed.yml uploads it for you.)"
else
  echo "Install it on a registered iPhone with Apple Configurator, Xcode, or a link (e.g. Diawi)."
  echo "Only iPhones whose UDID is registered in your Apple Developer account can install it."
fi
