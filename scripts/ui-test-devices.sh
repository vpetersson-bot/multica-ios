#!/usr/bin/env bash
# Runs the UI test suite on one simulator per supported screen class.
#
# Expects a prior `xcodebuild build-for-testing` with -derivedDataPath build.
# For each class, picks the newest matching device type the installed Xcode
# offers, creates a fresh simulator on the newest iOS runtime, and runs the
# tests without rebuilding. Screenshots land in screenshots/<class>/.
# The README screenshots (ReadmeScreenshotTests) are only taken on the classes
# in README_CLASSES; scripts/update-screenshots.sh picks them up from there.
# Exits non-zero if any device fails; classes the runner can't provide are
# reported and skipped. Pass "iphone" or "ipad" to run only that family, and
# set UI_TEST_CLASSES (comma-separated labels) to run only those classes.
# UI_TEST_RUNTIME_VERSION optionally pins the simulator runtime (e.g. 26.2).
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

# Screen classes that also take the README screenshots.
README_CLASSES=" iphone-pro ipad-pro-13 "

family=${1:-}
runtime_json=$(xcrun simctl list runtimes available --json \
  | jq --arg version "${UI_TEST_RUNTIME_VERSION:-}" \
    '[.runtimes[] | select(.platform == "iOS") | select($version == "" or .version == $version)] | sort_by(.version | split(".") | map(tonumber)) | last')
runtime=$(jq -r '.identifier' <<<"$runtime_json")
if [[ -z "$runtime" || "$runtime" == null ]]; then
  echo "::error::No available iOS runtime matches ${UI_TEST_RUNTIME_VERSION:-the default selection}"
  exit 1
fi
echo "Using runtime $runtime"
# Only device types this runtime supports, oldest to newest.
devicetypes=$(jq '{devicetypes: .supportedDeviceTypes}' <<<"$runtime_json")

failures=()
skipped=()
summary="| Class | Device | Result |\n| --- | --- | --- |\n"

prepare_simulator() {
  defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false || return 1
  xcrun simctl boot "$udid" || return 1
  xcrun simctl bootstatus "$udid" -b || return 1
  xcrun simctl spawn "$udid" defaults write com.apple.keyboard.preferences \
    KeyboardDidShowContinuousPathIntroduction -bool true || return 1
  xcrun simctl spawn "$udid" defaults write com.apple.keyboard.preferences \
    KeyboardContinuousPathEnabled -bool false || return 1
  # bootstatus can finish before accessibility services settle on Intel hosts.
  sleep 20
  xcrun simctl status_bar "$udid" override --time 9:41 --dataNetwork wifi --wifiBars 3 \
    --cellularBars 4 --batteryState charged --batteryLevel 100 >/dev/null 2>&1 || true
}

run_ui_tests() {
  local suffix=$1
  TEST_RUNNER_SCREENSHOT_DIR="$PWD/screenshots/$label" TEST_RUNNER_README_SCREENSHOTS=$readme \
    xcodebuild test-without-building \
    -project App/Multica.xcodeproj -scheme Multica -derivedDataPath build \
    -destination "id=$udid" -only-testing:MulticaUITests \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 900 \
    -maximum-test-execution-time-allowance 1200 \
    -retry-tests-on-failure -test-iterations 2 \
    -resultBundlePath "results/$label$suffix.xcresult" -quiet 2>&1 | tee "results/$label$suffix.log"
}

failed_before_tests() {
  # Fail closed: a missing/unreadable bundle or count must never qualify.
  xcrun xcresulttool get test-results summary --path "results/$label.xcresult" \
    > "results/$label-summary.json" 2> "results/$label-summary-error.log" || return 1
  # No tests ran, or the only "tests" are the runner's own start-up error
  # ("MulticaUITests-Runner (pid) encountered an error"), which Xcode counts
  # as one failed test.
  jq -e '.totalTestCount == 0
    or ((.passedTests // 0) == 0
      and ((.testFailures // []) | length) > 0
      and ((.testFailures // []) | length) == .totalTestCount
      and all(.testFailures[]; (.testName // "") | test("-Runner \\([0-9]+\\) encountered an error")))' \
    "results/$label-summary.json" >/dev/null || return 1
  # AX/launch timeouts, or the runner killed before XCTest connected
  # ("Early unexpected exit ... crashed with signal kill before establishing connection").
  grep -Eiq 'Timed out waiting for AX loaded notification|[Tt]imed out (waiting for|while).*([Ll]aunch|[Tt]est runner)|([Ll]aunch|[Tt]est runner).*([Tt]imed out|[Tt]imeout)|Early unexpected exit|before establishing connection' \
    "results/$label-summary.json" "results/$label.log"
}

for entry in "${CLASSES[@]}"; do
  label=${entry%%|*}
  pattern=${entry#*|}
  if [[ -n "${UI_TEST_CLASSES:-}" && ",${UI_TEST_CLASSES}," != *",$label,"* ]]; then
    continue
  fi
  if [[ -n "$family" && "$label" != "$family"* ]]; then
    continue
  fi
  name=$(jq -r --arg p "$pattern" '[.devicetypes[] | select(.name | test($p))] | last | .name // empty' <<<"$devicetypes")
  if [[ -z "$name" ]]; then
    echo "::warning::No device type for $label ($pattern) on this runner"
    skipped+=("$label")
    summary+="| $label | – | skipped (not available) |\n"
    continue
  fi
  type_id=$(jq -r --arg n "$name" '.devicetypes[] | select(.name == $n) | .identifier' <<<"$devicetypes")
  if ! udid=$(xcrun simctl create "ci-$label" "$type_id" "$runtime"); then
    failures+=("$label")
    summary+="| $label | $name | ❌ (could not create simulator) |\n"
    continue
  fi
  echo "::group::$label — $name ($udid)"
  readme=0
  [[ "$README_CLASSES" == *" $label "* ]] && readme=1
  passed=0
  if prepare_simulator; then
    if run_ui_tests ""; then
      passed=1
    elif failed_before_tests; then
      echo "::warning::No tests started after a simulator start-up failure; erase and retry once."
      # Preserve the original bundle/log and use a separate path for recovery.
      if xcrun simctl shutdown "$udid" && xcrun simctl erase "$udid" && prepare_simulator; then
        if run_ui_tests "-startup-retry"; then passed=1; fi
      fi
    fi
  fi
  if ((passed)); then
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
