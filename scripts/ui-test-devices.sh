#!/usr/bin/env bash
# Runs the UI test suite on one simulator per supported screen class.
#
# Expects a prior `xcodebuild build-for-testing` with -derivedDataPath build.
# For each class, picks the newest matching device type the installed Xcode
# offers, creates a fresh simulator on the newest iOS runtime, and runs the
# tests without rebuilding. Screenshots land in screenshots/<class>/.
# Exits non-zero if any device fails; classes the runner can't provide are
# reported and skipped.
set -uo pipefail
mkdir -p results screenshots

# label|device-type name pattern (extended regex, newest match wins)
CLASSES=(
  "iphone-se|^iPhone SE"
  "iphone-mini|^iPhone 1[0-9] mini$"
  "iphone-standard|^iPhone 1[6-9]$|^iPhone 1[6-9]e$"
  "iphone-plus|^iPhone 1[6-9] Plus$|^iPhone Air$"
  "iphone-pro|^iPhone 1[6-9] Pro$"
  "iphone-pro-max|^iPhone 1[6-9] Pro Max$"
  "ipad-mini|^iPad mini"
  "ipad|^iPad \\((A1[0-9]|1[0-9]th generation)\\)$"
  "ipad-air-11|^iPad Air 11-inch"
  "ipad-air-13|^iPad Air 13-inch"
  "ipad-pro-11|^iPad Pro 11-inch"
  "ipad-pro-13|^iPad Pro 13-inch"
)

runtime=$(xcrun simctl list runtimes available --json \
  | jq -r '[.runtimes[] | select(.platform == "iOS")] | sort_by(.version | split(".") | map(tonumber)) | last | .identifier')
echo "Using runtime $runtime"
devicetypes=$(xcrun simctl list devicetypes --json)

failures=()
skipped=()
summary="| Class | Device | Result |\n| --- | --- | --- |\n"

for entry in "${CLASSES[@]}"; do
  label=${entry%%|*}
  pattern=${entry#*|}
  name=$(jq -r --arg p "$pattern" '[.devicetypes[] | select(.name | test($p))] | last | .name // empty' <<<"$devicetypes")
  if [[ -z "$name" ]]; then
    echo "::warning::No device type for $label ($pattern) on this runner"
    skipped+=("$label")
    summary+="| $label | – | skipped (not available) |\n"
    continue
  fi
  type_id=$(jq -r --arg n "$name" '.devicetypes[] | select(.name == $n) | .identifier' <<<"$devicetypes")
  udid=$(xcrun simctl create "ci-$label" "$type_id" "$runtime")
  echo "::group::$label — $name ($udid)"
  xcrun simctl boot "$udid" >/dev/null 2>&1 || true
  if TEST_RUNNER_SCREENSHOT_DIR="$PWD/screenshots/$label" xcodebuild test-without-building \
      -project App/Multica.xcodeproj -scheme Multica -derivedDataPath build \
      -destination "id=$udid" -only-testing:MulticaUITests \
      -resultBundlePath "results/$label.xcresult" 2>&1 | tee "results/$label.log" | xcbeautify --renderer github-actions; then
    summary+="| $label | $name | ✅ |\n"
  else
    failures+=("$label")
    summary+="| $label | $name | ❌ |\n"
  fi
  echo "::endgroup::"
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
  xcrun simctl delete "$udid" >/dev/null 2>&1 || true
done

printf "%b" "$summary" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
if ((${#failures[@]})); then
  echo "::error::UI tests failed on: ${failures[*]}"
  exit 1
fi
