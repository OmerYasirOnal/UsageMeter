#!/bin/bash
# Regenerates every picture of the app from its real views and sample data:
# the README, the website (light and dark), the link preview and the App Store set.
#   ./Scripts/screenshots/make.sh        (or: make screenshots)
# Needs cwebp (brew install webp). The installed app and its settings are not touched.
set -euo pipefail
cd "$(dirname "$0")/../.."
command -v cwebp >/dev/null || { echo "✗ cwebp is missing: brew install webp" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"; defaults delete UsageMeterShots >/dev/null 2>&1 || true' EXIT
mkdir -p "$work/package" "$work/raw/site" "$work/raw/store"
cp -R Package.swift Sources Tests "$work/package/"
sed -i '' 's/^@main$/\/\/ the screenshot renderer has the entry point/' "$work/package/Sources/UsageMeter/App/UsageMeterApp.swift"
# Drawn off screen, the prominent button's label comes out black: say what it is on screen.
button='Label("Dashboard", systemImage: "chart.bar.xaxis")'
view="$work/package/Sources/UsageMeter/MenuBar/MenuBarContentView.swift"
grep -qF "$button" "$view" || { echo "✗ the popover's Dashboard button moved: update make.sh" >&2; exit 1; }
sed -i '' "s/$button/$button.foregroundStyle(.white)/" "$view"
cp Scripts/screenshots/Shots.swift "$work/package/Sources/UsageMeter/App/Shots.swift"

render() { # <name> <extra swift build flags…>
  local name="$1"; shift
  echo "▸ Building and rendering the $name views…"
  (cd "$work/package" && swift build -c release --scratch-path ".build-$name" "$@" >"$work/$name.log" 2>&1) ||
    { grep "error:" "$work/$name.log" | head -5; exit 1; }
  cp "$(cd "$work/package" && swift build -c release --scratch-path ".build-$name" "$@" --show-bin-path)/UsageMeter" "$work/UsageMeterShots"
  SHOTS_OUT="$work/raw/$name" USAGEMETER_DEMO=1 USAGEMETER_SCREENSHOT=1 "$work/UsageMeterShots" >/dev/null
}
render site
render store -Xswiftc -DAPPSTORE

site="$work/raw/site" store="$work/raw/store"
resize() { sips -Z "$2" "$1" --out "$3" >/dev/null; }          # <in> <longest side> <out>
webp() { cwebp -quiet -q 90 -m 6 "$1" -o "$2"; }

echo "▸ README and website…"
# The menu-bar window is drawn at 4x; the pages show it at 2x.
for look in light dark; do
  sips -Z "$(($(sips -g pixelHeight "$site/popover-$look.png" | awk '/pixelHeight/{print $2}') / 2))" \
    "$site/popover-$look.png" --out "$work/popover-$look.png" >/dev/null
done
cp "$work/popover-light.png" docs/screenshots/popover.png
resize "$site/daily-log-light.png" 2000 docs/screenshots/dashboard.png
webp "$work/popover-light.png" docs/img/popover.webp
webp "$work/popover-dark.png" docs/img/popover-dark.webp
for look in light dark; do
  suffix=""; [[ $look == dark ]] && suffix="-dark"
  resize "$site/daily-log-$look.png" 1800 "$work/large.png"
  resize "$site/daily-log-$look.png" 1000 "$work/small.png"
  webp "$work/large.png" "docs/img/dashboard$suffix.webp"
  webp "$work/small.png" "docs/img/dashboard$suffix-small.webp"
done
swiftc -O -o "$work/social" Scripts/screenshots/social.swift
"$work/social" docs/icon.png "$site/daily-log-light.png" docs/img/social.png

echo "▸ App Store set (only what the store build shows)…"
swiftc -O -o "$work/caption" Scripts/release/caption.swift
frame() { # <number-name> <view> <headline> <subhead>
  local in="$store/$2-light.png" w h
  w=$(sips -g pixelWidth "$in" | awk '/pixelWidth/{print $2}')
  h=$(sips -g pixelHeight "$in" | awk '/pixelHeight/{print $2}')
  "$work/caption" "$in" 0 0 "$w" "$h" "docs/screenshots/appstore/$1.png" "$3" "$4" >/dev/null
}
frame 1-daily-log daily-log "See where your AI tokens go" "Every day, split by project or by exact model"
frame 2-live live "What is using tokens right now" "The last five hours, by project and model"
frame 3-compare compare "Compare projects and models" "This period against the one before, or two side by side"
frame 4-heatmap heatmap "Spot your busy days" "Your busiest projects, day by day"
frame 5-menu-bar popover "One click in the menu bar" "Your closest limit, reset times and today's tokens"

echo "✓ Pictures updated. Their sizes, for the width/height attributes in docs/index.html:"
for f in docs/img/popover.webp docs/img/dashboard.webp docs/screenshots/popover.png; do
  echo "  $f $(sips -g pixelWidth -g pixelHeight "$f" | awk '/pixel/{printf "%s ", $2}')"
done
