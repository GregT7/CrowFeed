#!/bin/bash
# Build, sign, and upload CrowFeed to TestFlight from a macOS cloud agent.
# Reads ASC_KEY_ID, ASC_ISSUER_ID, APPLE_TEAM_ID, and ASC_KEY_P8_BASE64.
# Never prints those values.
#
#   bash deploy/upload_testflight.sh
#   bash deploy/upload_testflight.sh --check

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MOBILE="$ROOT/src/mobile"
BUNDLE_ID="com.gregt7.crowfeed"
CHECK_ONLY=0

if [ "${1:-}" = "--check" ]; then
  CHECK_ONLY=1
elif [ "${1:-}" != "" ]; then
  echo "Usage: bash deploy/upload_testflight.sh [--check]"
  exit 1
fi

need() {
  local name="$1"
  local value
  eval "value=\${$name:-}"
  if [ -z "$value" ]; then
    echo "$name is missing"
    exit 1
  fi
}

echo_set() {
  local name="$1"
  local value
  eval "value=\${$name:-}"
  if [ -n "$value" ]; then
    echo "$name: set"
  else
    echo "$name: missing"
  fi
}

if [ "$(uname -s)" != "Darwin" ]; then
  echo "This script needs macOS."
  exit 1
fi

need ASC_KEY_ID
need ASC_ISSUER_ID
need APPLE_TEAM_ID
need ASC_KEY_P8_BASE64

ASC_KEY_ID="$(printf '%s' "$ASC_KEY_ID" | tr -d '[:space:]')"
ASC_ISSUER_ID="$(printf '%s' "$ASC_ISSUER_ID" | tr -d '[:space:]')"
APPLE_TEAM_ID="$(printf '%s' "$APPLE_TEAM_ID" | tr -d '[:space:]')"
export ASC_KEY_ID ASC_ISSUER_ID APPLE_TEAM_ID

if [ -x "$HOME/flutter/bin/flutter" ]; then
  FLUTTER="$HOME/flutter/bin/flutter"
elif command -v flutter >/dev/null 2>&1; then
  FLUTTER="$(command -v flutter)"
else
  echo "Flutter is missing."
  exit 1
fi

KEY_DIR="${TMPDIR:-/tmp}/crowfeed-asc-$$"
KEY_PATH="$KEY_DIR/AuthKey_${ASC_KEY_ID}.p8"
WORK="$ROOT/build/testflight"
ARCHIVE="$WORK/Runner.xcarchive"
EXPORT="$WORK/export"
EXPORT_PLIST="$WORK/ExportOptions.plist"

ALTOOL_KEY=""
cleanup() {
  rm -rf "$KEY_DIR"
  if [ -n "$ALTOOL_KEY" ]; then
    rm -f "$ALTOOL_KEY"
  fi
}
trap cleanup EXIT

umask 077
mkdir -p "$KEY_DIR" "$WORK"
chmod 700 "$KEY_DIR"

if printf '%s' "$ASC_KEY_P8_BASE64" | grep -q "BEGIN PRIVATE KEY"; then
  printf '%s\n' "$ASC_KEY_P8_BASE64" > "$KEY_PATH"
else
  printf '%s' "$ASC_KEY_P8_BASE64" | tr -d '\n\r ' | base64 -D > "$KEY_PATH"
fi
chmod 600 "$KEY_PATH"

if ! grep -q "BEGIN PRIVATE KEY" "$KEY_PATH"; then
  echo "ASC_KEY_P8_BASE64 did not decode to a private key."
  exit 1
fi

# altool looks here for AuthKey_<id>.p8
mkdir -p "$HOME/.appstoreconnect/private_keys"
ALTOOL_KEY="$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_KEY_ID}.p8"
cp "$KEY_PATH" "$ALTOOL_KEY"
chmod 600 "$ALTOOL_KEY"

export ASC_KEY_PATH="$KEY_PATH"
export PATH="$HOME/flutter/bin:/usr/bin:/bin:/usr/sbin:/sbin:$PATH"

if ! python3 -c "import jwt, cryptography" >/dev/null 2>&1; then
  python3 -m pip install --user --quiet "PyJWT>=2" "cryptography>=41"
fi

echo "macOS: yes"
echo "Flutter: $("$FLUTTER" --version | head -n 1)"
echo_set ASC_KEY_ID
echo_set ASC_ISSUER_ID
echo_set APPLE_TEAM_ID
echo_set ASC_KEY_P8_BASE64

NEXT="$(python3 "$ROOT/deploy/asc_next_build.py")"
APP_ID="$(printf '%s\n' "$NEXT" | awk -F= '/^app_id=/{print $2}')"
VERSION_NAME="$(printf '%s\n' "$NEXT" | awk -F= '/^version_name=/{print $2}')"
BUILD_NUMBER="$(printf '%s\n' "$NEXT" | awk -F= '/^build_number=/{print $2}')"

if [ -z "$APP_ID" ] || [ -z "$VERSION_NAME" ] || [ -z "$BUILD_NUMBER" ]; then
  echo "Could not read the next App Store Connect build number."
  exit 1
fi

echo "App Store Connect app: $APP_ID"
echo "Version: $VERSION_NAME"
echo "Build number: $BUILD_NUMBER"

if [ "$CHECK_ONLY" -eq 1 ]; then
  echo "Check only. No build or upload."
  exit 0
fi

cd "$MOBILE"
"$FLUTTER" pub get
"$FLUTTER" build ios --release --no-codesign \
  --build-name "$VERSION_NAME" \
  --build-number "$BUILD_NUMBER"

AUTH=(
  -allowProvisioningUpdates
  -authenticationKeyPath "$KEY_PATH"
  -authenticationKeyID "$ASC_KEY_ID"
  -authenticationKeyIssuerID "$ASC_ISSUER_ID"
)

# Archive unsigned so no development device is needed. The export signs it.
rm -rf "$ARCHIVE"
xcodebuild archive \
  -workspace ios/Runner.xcworkspace \
  -scheme Runner \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "$ARCHIVE" \
  DEVELOPMENT_TEAM="$APPLE_TEAM_ID" \
  CODE_SIGNING_ALLOWED=NO

cat > "$EXPORT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key>
  <string>app-store-connect</string>
  <key>teamID</key>
  <string>${APPLE_TEAM_ID}</string>
  <key>signingStyle</key>
  <string>automatic</string>
  <key>uploadSymbols</key>
  <true/>
  <key>manageAppVersionAndBuildNumber</key>
  <false/>
</dict>
</plist>
EOF

rm -rf "$EXPORT"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportPath "$EXPORT" \
  -exportOptionsPlist "$EXPORT_PLIST" \
  "${AUTH[@]}"

IPA="$(find "$EXPORT" -name "*.ipa" | head -n 1)"
if [ -z "$IPA" ]; then
  echo "The export did not produce an IPA."
  exit 1
fi

export API_PRIVATE_KEYS_DIR="$HOME/.appstoreconnect/private_keys"

if xcrun altool --upload-package "$IPA" \
  --type ios \
  --apple-id "$APP_ID" \
  --bundle-id "$BUNDLE_ID" \
  --bundle-short-version-string "$VERSION_NAME" \
  --bundle-version "$BUILD_NUMBER" \
  --apiKey "$ASC_KEY_ID" \
  --apiIssuer "$ASC_ISSUER_ID"; then
  echo "Upload succeeded with altool --upload-package."
elif xcrun altool --upload-app \
  --type ios \
  --file "$IPA" \
  --apiKey "$ASC_KEY_ID" \
  --apiIssuer "$ASC_ISSUER_ID"; then
  echo "Upload succeeded with altool --upload-app."
else
  echo "Upload failed."
  exit 1
fi

echo "Apple still has to process the build before TestFlight shows it."
