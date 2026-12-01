#!/bin/sh
# Enable the committed hooks and generate the initial Xcode project.
set -eu
cd "$(dirname "$0")/.."
git config --local core.hooksPath .githooks
exec ./scripts/generate-project.sh
