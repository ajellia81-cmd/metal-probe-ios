#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
test "$(uname -m)" = arm64
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
app="$out/Payload/Probe.app"
mkdir -p "$app"
cp Info.plist "$app/"
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
xcrun --sdk iphoneos metal -isysroot "$sdk" -mios-version-min=16.0 -c probe.metal -o "$out/probe.air"
xcrun --sdk iphoneos metallib "$out/probe.air" -o "$app/default.metallib"
xcrun --sdk iphoneos clang -target arm64-apple-ios16.0 -isysroot "$sdk" -fobjc-arc -O2 \
  main.m bridge.c host.c -framework AVFoundation -framework UIKit -framework Metal -framework MetalKit -framework QuartzCore \
  -framework GameController -framework CoreHaptics -o "$app/Probe"
plutil -lint "$app/Info.plist"
file "$app/Probe"
dest="$PWD/MetalProbe-unsigned.ipa"
test ! -e "$dest"
(cd "$out" && zip -q -r "$dest" Payload)
unzip -t "$dest"
