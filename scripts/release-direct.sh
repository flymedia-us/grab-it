#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
identity=120D2200993750D65F7CC0BC117EDE47DEA94AEC
security find-identity -v -p codesigning | tee /tmp/grabit-signing-identities.txt
if ! /usr/bin/grep -q "$identity" /tmp/grabit-signing-identities.txt; then
  print -u2 "Required Fly Media Developer ID identity is unavailable. No ad-hoc release fallback."
  exit 1
fi
scripts/build.sh Release
mkdir -p build/direct
app="build/direct/Grab It.app"
rm -rf "$app"
ditto ".build/xcode/Build/Products/Release/Grab It.app" "$app"
# This direct bundle contains no external engines and no nested executable runtimes.
# Sign any future nested runtime explicitly before signing the app; do not use --deep to sign.
codesign --force --options runtime --timestamp --sign "$identity" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
ditto -c -k --keepParent "$app" "build/direct/Grab It.zip"
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  xcrun notarytool submit "build/direct/Grab It.zip" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
  spctl --assess --type execute --verbose=2 "$app"
  ditto -c -k --keepParent "$app" "build/direct/Grab It.zip"
else
  print -u2 "NOTARIZATION OUTSTANDING: set NOTARY_PROFILE to an existing authorized keychain profile. Do not publish as a notarized release."
fi
shasum -a 256 "build/direct/Grab It.zip" > build/direct/SHA256SUMS
