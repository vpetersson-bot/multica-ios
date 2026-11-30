#!/bin/sh
# Shared by setup and the checkout/merge/rewrite hooks.
set -eu
cd "$(git rev-parse --show-toplevel)"
if command -v xcodegen >/dev/null 2>&1; then
  exec xcodegen generate --spec App/project.yml
fi
printf '%s\n' 'XcodeGen is not installed; run brew install xcodegen, then scripts/setup.sh to generate the Xcode project.'
