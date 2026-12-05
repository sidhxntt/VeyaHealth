#!/bin/sh
# Fetches Construct Design's blurred grounds for onboarding into the asset catalog (Assets › Onboarding), for
# Views/Onboarding/OnboardingView.swift. Run from client/. Without them each screen shows its light as a gradient.
# Only the photographs come over: they're blurred until no face or object can be read, and carry no branding.
set -e
base="https://www.tobiadonadon.com/design/apps/lull"
dir="Sources/VeyaHealth/Resources/Assets.xcassets/Onboarding"
tmp=$(mktemp -d)
mkdir -p "$dir"
printf '{\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' > "$dir/Contents.json"
for pair in onboard:OnboardingDusk name:OnboardingEmber date:OnboardingNight gender:OnboardingAmber splash:OnboardingField \
            vision:OnboardingBlue routine:OnboardingBokeh trial:OnboardingPlum premium:OnboardingRose; do
  src=${pair%%:*}; name=${pair##*:}
  curl -fsSL "$base/$src.webp" -o "$tmp/$src.webp"
  mkdir -p "$dir/$name.imageset"
  sips -s format jpeg -s formatOptions 85 "$tmp/$src.webp" --out "$dir/$name.imageset/$name.jpg" >/dev/null
  printf '{\n  "images" : [ { "filename" : "%s.jpg", "idiom" : "universal" } ],\n  "info" : { "author" : "xcode", "version" : 1 }\n}\n' "$name" > "$dir/$name.imageset/Contents.json"
  echo "$name ✓"
done
rm -rf "$tmp"
