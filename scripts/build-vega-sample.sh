#!/usr/bin/env bash
# Use Amazon's installed WebView template, with a loopback-only development server.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$root/dist/vega"
project=$(mktemp -d "$root/dist/vega/sample.XXXXXX")
vega project generate -t vegaWebview -n EngageTV --packageId com.engage.example.vegatv \
  --uri http://127.0.0.1:8794/tv -o "$project"
cd "$project"
cat >>manifest.toml <<'TOML'

[network-traffic-policy.cleartext]
allowed-domains = ["127.0.0.1"]
TOML
npm install --no-audit --no-fund
npm run build:release
for arch in aarch64 armv7; do
  cp "build/$arch-release/engagetv_$arch.vpkg" "$root/dist/vega/"
done
echo "Sample packages are in $root/dist/vega"
