#!/bin/zsh
# Archive, check, export and UPLOAD the App Store build. Version and build number
# come from the VERSION file. Uploading does not submit anything for review.
set -euo pipefail
SCRATCH="${SCRATCH:?set SCRATCH to a scratch dir containing ExportOptions.plist}"
: "${ASC_API_KEY_ID:?set ASC_API_KEY_ID}" "${ASC_API_ISSUER_ID:?set ASC_API_ISSUER_ID}"
REPO="${REPO:-$(cd "$(dirname "$0")/../.." && pwd)}"
cd "$REPO"
./Scripts/check_version.sh
VERSION="$(sed -n 1p VERSION)" BUILD="$(sed -n 2p VERSION)"

echo "### [1/5] xcodegen generate (v$VERSION build $BUILD)"
xcodegen generate

echo "### [2/5] archive UsageMeterApp"
rm -rf "$SCRATCH/UsageMeter.xcarchive"
xcodebuild archive -project UsageMeter.xcodeproj -scheme UsageMeterApp \
  -destination 'generic/platform=macOS' \
  -archivePath "$SCRATCH/UsageMeter.xcarchive" \
  -allowProvisioningUpdates CODE_SIGN_STYLE=Automatic

APP="$SCRATCH/UsageMeter.xcarchive/Products/Applications/UsageMeter.app"
BIN="$APP/Contents/MacOS/UsageMeter"

echo "### [3/5] verify the reduced build + versions"
if otool -L "$BIN" | grep -qi webkit; then echo "!!! ABORT: WebKit still linked — not the App Store build"; exit 2; fi
echo "   [OK] no WebKit linked"
if strings "$BIN" | grep -qF "backend-api/wham"; then echo "!!! ABORT: the live ChatGPT query is in the store build"; exit 2; fi
echo "   [OK] no provider network access"
V=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
B=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$APP/Contents/Info.plist")
echo "   version=$V build=$B"
[[ "$V" == "$VERSION" && "$B" == "$BUILD" ]] || { echo "!!! ABORT: wrong version/build"; exit 2; }
plutil -p "$APP/Contents/Info.plist" | grep -i ITSApp || echo "   [WARN] no ITSApp key"

echo "### [4/5] export (app-store-connect .pkg)"
rm -rf "$SCRATCH/export"
xcodebuild -exportArchive -archivePath "$SCRATCH/UsageMeter.xcarchive" \
  -exportOptionsPlist "$SCRATCH/ExportOptions.plist" -exportPath "$SCRATCH/export" \
  -allowProvisioningUpdates

echo "### [5/5] upload via altool"
PKG=("$SCRATCH/export"/*.pkg(N))
[[ ${#PKG} -eq 1 ]] || { echo "!!! ABORT: expected one .pkg, found ${#PKG}"; exit 2; }
PKG="${PKG[1]}"
echo "PKG=$PKG"
xcrun altool --upload-app -f "$PKG" -t macos \
  --apiKey "${ASC_API_KEY_ID:?set ASC_API_KEY_ID}" \
  --apiIssuer "${ASC_API_ISSUER_ID:?set ASC_API_ISSUER_ID}"

echo "### UPLOAD DONE"
