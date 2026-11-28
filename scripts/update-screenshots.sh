#!/usr/bin/env bash
# Refreshes the README screenshots in docs/screenshots/ from a CI run.
#
#   scripts/update-screenshots.sh            # latest successful CI run on master
#   scripts/update-screenshots.sh <run-id>   # a specific run, e.g. a PR's
#
# CI's UI tests take the README frames (App/UITests/ReadmeScreenshotTests.swift)
# from the demo data on one iPhone and one iPad screen class, and upload them in
# the screenshots-iphone and screenshots-ipad artifacts. This downloads those,
# copies the chosen frames and scales them down with sips.
#
# Needs: gh (signed in) and sips (macOS). Set REPO to use another repository.
set -euo pipefail

repo=${REPO:-vpetersson/swift-multica}
iphone_class=iphone-pro
ipad_class=ipad-pro-13
iphone_width=500
ipad_width=1000
# Frame suffix from the test, and the name it gets in docs/screenshots/.
screens=(
  "1-inbox|inbox"
  "2-issue|issue"
  "3-work|work"
  "4-project|project"
  "5-chat|chat"
  "6-team|team"
  "7-autopilot|autopilot"
  "8-settings|settings"
)

for tool in gh sips; do
  command -v "$tool" >/dev/null || { echo "error: $tool is required" >&2; exit 1; }
done

root=$(cd "$(dirname "$0")/.." && pwd)
out="$root/docs/screenshots"

run=${1:-}
if [[ -z "$run" ]]; then
  run=$(gh run list -R "$repo" --workflow CI --branch master --status success --limit 1 \
    --json databaseId --jq '.[0].databaseId // empty')
  [[ -n "$run" ]] || { echo "error: no successful CI run on master" >&2; exit 1; }
fi
echo "Using CI run $run ($(gh run view "$run" -R "$repo" --json url --jq .url))"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
gh run download "$run" -R "$repo" -n screenshots-iphone -n screenshots-ipad -D "$work"

# copy <source.png> <dest name> <width>
copy() {
  local src=$1 dest="$out/$2.png" width=$3
  if [[ ! -f "$src" ]]; then
    echo "error: $src is missing from run $run" >&2
    exit 1
  fi
  sips --resampleWidth "$width" -s format png "$src" --out "$dest" >/dev/null
  printf "  %-28s %4d KB\n" "$2.png" $(($(wc -c <"$dest") / 1024))
}

mkdir -p "$out"
for entry in "${screens[@]}"; do
  frame=${entry%%|*}
  name=${entry#*|}
  copy "$work/screenshots-iphone/$iphone_class/readme-light-$frame.png" "iphone-light-$name" "$iphone_width"
  copy "$work/screenshots-iphone/$iphone_class/readme-dark-$frame.png" "iphone-dark-$name" "$iphone_width"
  copy "$work/screenshots-ipad/$ipad_class/readme-ipad-$frame.png" "ipad-$name" "$ipad_width"
done
echo "Updated $out. Review the images, then commit them."
