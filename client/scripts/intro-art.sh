#!/bin/sh
# Fetches Construct Design's kinra photographs into the asset catalog (IntroConnected, IntroGuidance, IntroSignal)
# for the intro, Views/Splash/IntroView.swift. Run from client/. Without them each page shows its light as a
# gradient.
set -e
base="https://www.tobiadonadon.com/design/apps/kinra"
dir="Sources/VeyaHealth/Resources/Assets.xcassets/Intro"
tmp=$(mktemp -d)
mkdir -p "$dir"
printf '{\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' > "$dir/Contents.json"
for pair in connected:IntroConnected guidance:IntroGuidance signal:IntroSignal; do
  src=${pair%%:*}; name=${pair##*:}
  curl -fsSL "$base/$src.webp" -o "$tmp/$src.webp"
  mkdir -p "$dir/$name.imageset"
  sips -s format jpeg -s formatOptions 88 "$tmp/$src.webp" --out "$dir/$name.imageset/$name.jpg" >/dev/null
  printf '{\n  "images" : [ { "filename" : "%s.jpg", "idiom" : "universal" } ],\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' "$name" > "$dir/$name.imageset/Contents.json"
  echo "$name ✓"
done
rm -rf "$tmp"
