#!/bin/bash
# Print the Homebrew cask for a release zip. It goes to Casks/usagemeter.rb in
# OmerYasirOnal/homebrew-tap, after the GitHub release is published.
#   ./Scripts/release/make_cask.sh [UsageMeter-macOS.zip]
# Use the very zip that was uploaded: its sha256 goes into the cask.
set -euo pipefail
# A path you give is relative to where you stand; the default is the zip in the repository.
zip="${1:-}"
[[ -z "$zip" || "$zip" == /* ]] || zip="$PWD/$zip"
cd "$(dirname "$0")/../.."
zip="${zip:-UsageMeter-macOS.zip}"
[[ -f "$zip" ]] || { echo "✗ $zip not found." >&2; exit 1; }
version="$(sed -n 1p VERSION)"
sha="$(shasum -a 256 "$zip" | cut -d' ' -f1)"

cat <<CASK
cask "usagemeter" do
  version "$version"
  sha256 "$sha"

  url "https://github.com/OmerYasirOnal/UsageMeter/releases/download/v#{version}/UsageMeter-macOS.zip"
  name "UsageMeter"
  desc "Menu-bar meter for Claude, ChatGPT and AGY limits and token usage"
  homepage "https://omeryasironal.github.io/UsageMeter/"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sequoia

  app "UsageMeter.app"

  zap trash: [
    "~/Library/Application Support/UsageMeter",
    "~/Library/Caches/com.omeryasir.usagemeter",
    "~/Library/HTTPStorages/com.omeryasir.usagemeter",
    "~/Library/Preferences/com.omeryasir.usagemeter.plist",
    "~/Library/WebKit/com.omeryasir.usagemeter",
  ]
end
CASK
