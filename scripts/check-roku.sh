#!/usr/bin/env bash
# Validate the distributable BrightScript file in an isolated app with a simulated RAF.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/source"
cp "${1:-$root/roku/EngageAds.brs}" "$work/source/EngageAds.brs"
cp "$root/roku/test/main.brs" "$work/source/main.brs"
cd "$work"
npm install --no-audit --no-fund --no-save --ignore-scripts brighterscript@0.73.10 brs-node@2.7.3
node_modules/.bin/bsc --no-project --files 'source/**/*.brs' --create-package false --copy-to-staging false
node_modules/.bin/brs-cli source/EngageAds.brs source/main.brs | tee run.log
# The interpreter may exit zero after a BrightScript runtime failure.
grep -q '^PASS Engage Roku adapter' run.log
grep -q 'EXIT_USER_NAV' run.log
