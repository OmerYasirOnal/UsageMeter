#!/bin/zsh
# Archive, check and export the App Store build. Version and build number come from
# the VERSION file. Nothing leaves this Mac unless UPLOAD=1 is set, and uploading
# does not submit anything for review.
#   ./Scripts/release/build_appstore.sh             -> signed .pkg in $SCRATCH/export
#   UPLOAD=1 ./Scripts/release/build_appstore.sh    -> the same, then upload it
set -euo pipefail
REPO="${REPO:-$(cd "$(dirname "$0")/../.." && pwd)}"
SCRATCH="${SCRATCH:-$REPO/.build/appstore}"
UPLOAD="${UPLOAD:-0}"
SIGNING=(CODE_SIGN_STYLE=Automatic)
if [[ "$UPLOAD" == 1 ]]; then
  : "${ASC_API_KEY_ID:?set ASC_API_KEY_ID}" "${ASC_API_ISSUER_ID:?set ASC_API_ISSUER_ID}"
fi
# May register a profile in the developer account, so only on request.
[[ "$UPLOAD" == 1 || "${PROVISION:-0}" == 1 ]] && SIGNING+=(-allowProvisioningUpdates)
cd "$REPO"
mkdir -p "$SCRATCH"
./Scripts/check_version.sh
VERSION="$(sed -n 1p VERSION)" BUILD="$(sed -n 2p VERSION)"

echo "### [1/5] xcodegen generate (v$VERSION build $BUILD)"
xcodegen generate

echo "### [2/5] archive UsageMeterApp"
rm -rf "$SCRATCH/UsageMeter.xcarchive"
xcodebuild archive -quiet -project UsageMeter.xcodeproj -scheme UsageMeterApp \
  -destination 'generic/platform=macOS' \
  -archivePath "$SCRATCH/UsageMeter.xcarchive" "${SIGNING[@]}"

APP="$SCRATCH/UsageMeter.xcarchive/Products/Applications/UsageMeter.app"
BIN="$APP/Contents/MacOS/UsageMeter"

echo "### [3/5] verify the reduced build + versions"
abort() { echo "!!! ABORT: $1"; exit 2 }
# Collected first: `strings | grep -q` under pipefail reports "absent" for text that is there.
TEXT="$(strings -a "$BIN")" IMPORTS="$(nm -u "$BIN")" LIBRARIES="$(otool -L "$BIN")"
ENTITLEMENTS="$(codesign -d --entitlements - --xml "$APP" 2>/dev/null)"
[[ "$TEXT" == *"status.claude.com"* ]] || abort "the check itself doesn't work (expected text not found)"
for forbidden in "account/rateLimits/read" "--no-session-persistence" "api.github.com" "/bin/sh" "usagemeter-statusline"; do
  [[ "$TEXT" != *"$forbidden"* ]] || abort "'$forbidden' belongs to the direct download, not the store build"
done
[[ "$IMPORTS" != *NSTask* && "$IMPORTS" != *posix_spawn* ]] || abort "the store build can start other programs"
[[ "${LIBRARIES:l}" != *webkit* ]] || abort "WebKit is linked"
[[ "$ENTITLEMENTS" == *"com.apple.security.app-sandbox"* ]] || abort "the App Sandbox entitlement is missing"
echo "   [OK] sandboxed, no command-line tools, no provider network access"
[[ -f "$APP/Contents/Resources/PrivacyInfo.xcprivacy" ]] || abort "the privacy manifest is missing"
V=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
B=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")
echo "   version=$V build=$B"
[[ "$V" == "$VERSION" && "$B" == "$BUILD" ]] || abort "wrong version/build"
[[ "$(/usr/libexec/PlistBuddy -c "Print :ITSAppUsesNonExemptEncryption" "$APP/Contents/Info.plist")" == false ]] || abort "the encryption key is missing"

[[ "$(xattr -lr "$APP")" != *com.apple.quarantine* ]] || abort "a file carries com.apple.quarantine, which App Store Connect rejects"

echo "### [4/5] export (app-store-connect .pkg)"
rm -rf "$SCRATCH/export"
xcodebuild -exportArchive -archivePath "$SCRATCH/UsageMeter.xcarchive" \
  -exportOptionsPlist Scripts/release/ExportOptions.plist -exportPath "$SCRATCH/export" "${SIGNING[@]:1}"
PKG=("$SCRATCH/export"/*.pkg(N))
[[ ${#PKG} -eq 1 ]] || abort "expected one .pkg, found ${#PKG}"
PKG="${PKG[1]}"
echo "PKG=$PKG"

if [[ "$UPLOAD" != 1 ]]; then
  echo "### [5/5] not uploaded (set UPLOAD=1 to upload)"
  exit 0
fi
echo "### [5/5] upload via altool"
xcrun altool --upload-app -f "$PKG" -t macos --apiKey "$ASC_API_KEY_ID" --apiIssuer "$ASC_API_ISSUER_ID"
echo "### UPLOAD DONE"
