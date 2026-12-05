#!/bin/sh
# Fetches Construct Design's look-up pictures into the asset catalog as PNGs (LookUpFigure, the
# transparent cut-out; LookUpDepth, its map), for Design/LookUp.swift and the splash. Run from client/.
# Both are kept lossless: the map's values are data, not a picture.
set -e
base="https://www.tobiadonadon.com/design/components/look-up"
dir="Sources/VeyaHealth/Resources/Assets.xcassets/LookUp"
tmp=$(mktemp -d)
mkdir -p "$dir"
printf '{\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' > "$dir/Contents.json"
for pair in figure:LookUpFigure depth:LookUpDepth; do
  src=${pair%%:*}; name=${pair##*:}
  curl -fsSL "$base/$src.webp" -o "$tmp/$src.webp"
  mkdir -p "$dir/$name.imageset"
  sips -s format png "$tmp/$src.webp" --out "$dir/$name.imageset/$name.png" >/dev/null
  printf '{\n  "images" : [ { "filename" : "%s.png", "idiom" : "universal" } ],\n  "info" : { "author" : "xcode", "version" : 1 },\n  "properties" : { "compression-type" : "lossless" }\n}\n' "$name" > "$dir/$name.imageset/Contents.json"
  echo "$name ✓"
done
rm -rf "$tmp"
