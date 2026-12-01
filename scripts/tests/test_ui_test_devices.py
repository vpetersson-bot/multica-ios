"""Exercise simulator recovery on Linux without hiding actual test failures."""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).resolve().parents[1] / "ui-test-devices.sh"
MOCK = r'''#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
command = Path(sys.argv[0]).name
args = sys.argv[1:]
with open("commands.jsonl", "a") as log:
    log.write(json.dumps([command] + args) + "\n")
mode = os.environ["SCENARIO"]
if command == "xcrun":
    if args[:4] == ["simctl", "list", "runtimes", "available"]:
        print(json.dumps({"runtimes": [{"platform": "iOS", "version": "26.2",
            "identifier": "runtime", "supportedDeviceTypes": [{
                "name": "iPad Pro 11-inch (M4)", "identifier": "device-type"}]}]}))
    elif args[:2] == ["simctl", "create"]:
        print("exact-device-udid")
    elif args[:2] == ["simctl", "boot"] and mode == "boot-failure":
        sys.exit(1)
    elif args[:2] == ["xcresulttool", "get"]:
        if mode == "missing-summary":
            sys.exit(1)
        if mode == "runner-error":
            print(json.dumps({"totalTestCount": 1, "passedTests": 0, "failedTests": 1, "testFailures": [{
                "testName": "MulticaUITests-Runner (19912) encountered an error",
                "failureText": "The test runner failed to initialize for UI testing. "
                               "(Underlying Error: Timed out waiting for AX loaded notification)"}]}))
        elif mode == "one-assertion":
            print(json.dumps({"totalTestCount": 1, "passedTests": 0, "failedTests": 1, "testFailures": [{
                "testName": "testTourOfMainScreens()",
                "failureText": "Timed out waiting for AX loaded notification"}]}))
        else:
            print(json.dumps({"totalTestCount": 3 if mode in ("assertion", "started-ax") else 0}))
elif command == "xcodebuild":
    count = Path("attempts")
    attempt = int(count.read_text()) + 1 if count.exists() else 1
    count.write_text(str(attempt))
    Path(args[args.index("-resultBundlePath") + 1]).mkdir()
    if mode == "pass" or (mode in ("recover", "early-exit", "runner-error") and attempt == 2):
        sys.exit(0)
    if mode == "early-exit":
        print("Multica (123) encountered an error (Early unexpected exit, operation never finished "
              "bootstrapping - no restart will be attempted. (Underlying Error: Test crashed with signal "
              "kill before establishing connection.))")
        sys.exit(65)
    print("An assertion failed" if mode in ("assertion", "zero-assertion") else
          "The test runner failed to initialize: Timed out waiting for AX loaded notification")
    sys.exit(65)
'''


class SimulatorRecoveryTests(unittest.TestCase):
    def run_scenario(self, scenario, attempts, success, erases):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            binary = root / "bin"
            binary.mkdir()
            mock = binary / "mock"
            mock.write_text(MOCK)
            mock.chmod(0o755)
            for command in ("xcrun", "xcodebuild", "defaults", "sleep"):
                (binary / command).symlink_to(mock)
            result = subprocess.run(
                ["bash", str(SCRIPT), "ipad"],
                cwd=root,
                env=dict(os.environ, PATH=f"{binary}:{os.environ['PATH']}",
                         SCENARIO=scenario, UI_TEST_CLASSES="ipad-pro-11",
                         UI_TEST_RUNTIME_VERSION="26.2", GITHUB_STEP_SUMMARY=str(root / "summary")),
                capture_output=True, text=True, timeout=15,
            )
            self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
            commands = [json.loads(line) for line in (root / "commands.jsonl").read_text().splitlines()]
            tests = [c for c in commands if c[0] == "xcodebuild"]
            self.assertEqual(len(tests), attempts)
            self.assertEqual(commands.count(["xcrun", "simctl", "erase", "exact-device-udid"]), erases)
            for test in tests:
                self.assertIn("id=exact-device-udid", test)
                self.assertIn("-retry-tests-on-failure", test)
                self.assertIn("-test-timeouts-enabled", test)
                self.assertIn("1200", test)
            if tests:
                first_test = commands.index(tests[0])
                self.assertIn(["xcrun", "simctl", "bootstatus", "exact-device-udid", "-b"], commands[:first_test])
                self.assertIn(["sleep", "20"], commands[:first_test])
                self.assertTrue((root / "results/ipad-pro-11.xcresult").exists())
            if erases:
                self.assertTrue((root / "results/ipad-pro-11-startup-retry.xcresult").exists())
                self.assertEqual(commands.count(["sleep", "20"]), 2)

    def test_recovers_once_and_preserves_both_bundles(self):
        self.run_scenario("recover", 2, True, 1)

    def test_runner_start_up_error_counted_as_a_test_recovers_once(self):
        self.run_scenario("runner-error", 2, True, 1)

    def test_a_real_test_failure_counted_as_one_test_never_erases(self):
        self.run_scenario("one-assertion", 1, False, 0)

    def test_runner_killed_before_connecting_recovers_once(self):
        self.run_scenario("early-exit", 2, True, 1)

    def test_repeated_startup_failure_stops_after_one_recovery(self):
        self.run_scenario("repeat", 2, False, 1)

    def test_assertion_failure_never_erases_the_simulator(self):
        self.run_scenario("assertion", 1, False, 0)

    def test_ax_failure_after_tests_started_never_erases_the_simulator(self):
        self.run_scenario("started-ax", 1, False, 0)

    def test_zero_tests_without_startup_error_does_not_retry(self):
        self.run_scenario("zero-assertion", 1, False, 0)

    def test_unreadable_summary_fails_closed(self):
        self.run_scenario("missing-summary", 1, False, 0)

    def test_success_needs_no_recovery(self):
        self.run_scenario("pass", 1, True, 0)

    def test_failed_boot_does_not_start_xctest(self):
        self.run_scenario("boot-failure", 0, False, 0)


if __name__ == "__main__":
    unittest.main()
