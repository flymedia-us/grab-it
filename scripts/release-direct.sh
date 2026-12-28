#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"

allow_unsigned="${ALLOW_UNSIGNED:-0}"
require_notarization="${REQUIRE_NOTARIZATION:-0}"
keychain_path="${KEYCHAIN_PATH:-}"
identity="${SIGNING_IDENTITY:-}"
out_dir="${OUTPUT_DIR:-build/direct}"
auth_key_path="${APP_STORE_CONNECT_API_KEY_PATH:-}"
ephemeral_auth_key=""

cleanup() {
  if [[ -n "$ephemeral_auth_key" ]]; then
    rm -f "$ephemeral_auth_key"
  fi
}
trap cleanup EXIT

find_identities() {
  if [[ -n "$keychain_path" ]]; then
    security find-identity -v -p codesigning "$keychain_path"
  else
    security find-identity -v -p codesigning
  fi
}

has_notary_credentials() {
  ( [[ -n "${APP_STORE_CONNECT_KEY_ID:-}" && -n "${APP_STORE_CONNECT_ISSUER_ID:-}" ]] &&
    [[ -n "$auth_key_path" || -n "${APP_STORE_CONNECT_API_KEY:-}" ]] ) ||
    [[ -n "${NOTARY_PROFILE:-}" ]]
}

prepare_notary_key() {
  if [[ -z "$auth_key_path" && -n "${APP_STORE_CONNECT_API_KEY:-}" ]]; then
    ephemeral_auth_key="$(mktemp "${TMPDIR:-/tmp}/grabit-asc-key.XXXXXX.p8")"
    chmod 600 "$ephemeral_auth_key"
    if [[ "$APP_STORE_CONNECT_API_KEY" == -----* ]]; then
      printf '%s\n' "$APP_STORE_CONNECT_API_KEY" > "$ephemeral_auth_key"
    else
      printf '%s' "$APP_STORE_CONNECT_API_KEY" | base64 --decode > "$ephemeral_auth_key"
    fi
    auth_key_path="$ephemeral_auth_key"
  fi
}

notarize_artifact() {
  local artifact="$1"
  if [[ -n "${APP_STORE_CONNECT_KEY_ID:-}" && -n "${APP_STORE_CONNECT_ISSUER_ID:-}" && -n "$auth_key_path" ]]; then
    xcrun notarytool submit "$artifact" \
      --key "$auth_key_path" \
      --key-id "$APP_STORE_CONNECT_KEY_ID" \
      --issuer "$APP_STORE_CONNECT_ISSUER_ID" \
      --wait
    return 0
  elif [[ -n "${NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$artifact" --keychain-profile "$NOTARY_PROFILE" --wait
    return 0
  fi
  return 1
}

if [[ "$allow_unsigned" != "1" ]]; then
  identities="$(find_identities)"
  if [[ "$identity" == "auto" ]]; then
    dev_id_lines=("${(@f)$(print -r -- "$identities" | /usr/bin/grep "Developer ID Application:" || true)}")
    dev_id_lines=(${dev_id_lines:#})
    if (( ${#dev_id_lines[@]} != 1 )); then
      print -u2 "SIGNING_IDENTITY=auto requires exactly one 'Developer ID Application' identity (found ${#dev_id_lines[@]})."
      exit 1
    fi
    identity="$(print -r -- "${dev_id_lines[1]}" | /usr/bin/awk '{print $2}')"
  fi

  if [[ -z "$identity" ]]; then
    print -u2 "Set SIGNING_IDENTITY to a valid 'Developer ID Application' certificate name, SHA-1 fingerprint, or 'auto'."
    exit 2
  fi

  matched_line="$(print -r -- "$identities" | /usr/bin/grep -F -- "$identity" || true)"
  if [[ -z "$matched_line" ]] || ! print -r -- "$matched_line" | /usr/bin/grep -q "Developer ID Application:"; then
    print -u2 "Required Developer ID Application signing identity is unavailable. No ad-hoc release fallback."
    exit 1
  fi

  if [[ "$require_notarization" == "1" ]] && ! has_notary_credentials; then
    print -u2 "REQUIRE_NOTARIZATION=1 is set, but no App Store Connect API credentials or NOTARY_PROFILE were provided."
    exit 2
  fi
fi

build_args=()
if [[ -n "${RELEASE_VERSION:-}" ]]; then
  marketing_version="${RELEASE_VERSION%%-*}"
  build_args+=("MARKETING_VERSION=$marketing_version")
fi
scripts/build.sh Release "${build_args[@]}"

rm -rf "$out_dir"
mkdir -p "$out_dir"

app="$out_dir/Grab It.app"
ditto ".build/xcode/Build/Products/Release/Grab It.app" "$app"

# Ensure GPLv3 LICENSE is bundled before codesigning so packaging never mutates a signed app.
if [[ -f LICENSE && ! -f "$app/Contents/Resources/LICENSE" ]]; then
  mkdir -p "$app/Contents/Resources"
  cp LICENSE "$app/Contents/Resources/LICENSE"
fi

version="${RELEASE_VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")}"
dmg_name="Grab-It-${version}-universal.dmg"
dmg="$out_dir/$dmg_name"

codesign_args=(--force --timestamp)
if [[ -n "$keychain_path" ]]; then
  codesign_args+=(--keychain "$keychain_path")
fi

notarized=0
if [[ "$allow_unsigned" != "1" ]]; then
  # This direct bundle contains no external engines and no nested executable runtimes.
  # Sign any future nested runtime explicitly before signing the app; do not use --deep to sign.
  codesign "${codesign_args[@]}" --options runtime --sign "$identity" "$app"
  codesign --verify --deep --strict --verbose=2 "$app"

  if has_notary_credentials; then
    prepare_notary_key
    app_zip="$out_dir/Grab-It-app-notary.zip"
    ditto -c -k --keepParent "$app" "$app_zip"
    notarize_artifact "$app_zip"
    rm -f "$app_zip"
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    spctl --assess --type execute --verbose=2 "$app"
    notarized=1
  else
    print -u2 "NOTARIZATION OUTSTANDING: provide APP_STORE_CONNECT_* credentials or NOTARY_PROFILE. Do not publish as a notarized release."
  fi
else
  print -u2 "WARNING: ALLOW_UNSIGNED=1 set. Producing an unsigned preview DMG only; do not publish as a signed release."
fi

scripts/package-dmg.sh "$app" "$dmg"

if [[ "$allow_unsigned" != "1" ]]; then
  codesign "${codesign_args[@]}" --sign "$identity" "$dmg"
  codesign --verify --verbose=2 "$dmg"

  if [[ "$notarized" == "1" ]]; then
    notarize_artifact "$dmg"
    xcrun stapler staple "$dmg"
    xcrun stapler validate "$dmg"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"

    # Verify the distributed copy inside the final DMG, since DMG layout can touch metadata.
    mount_point="$(mktemp -d "${TMPDIR:-/tmp}/grabit-verify.XXXXXX")"
    hdiutil attach -readonly -nobrowse -mountpoint "$mount_point" "$dmg" >/dev/null
    verification=0
    codesign --verify --deep --strict --verbose=2 "$mount_point/Grab It.app" || verification=$?
    xcrun stapler validate "$mount_point/Grab It.app" || verification=$?
    spctl --assess --type execute --verbose=2 "$mount_point/Grab It.app" || verification=$?
    hdiutil detach "$mount_point" -quiet || true
    rmdir "$mount_point" || true
    if (( verification != 0 )); then
      print -u2 "Packaged application verification inside DMG failed."
      exit "$verification"
    fi
  fi
fi

(
  cd "$out_dir"
  shasum -a 256 "$dmg_name" > "${dmg_name}.sha256"
)

print -r -- "Built release artifact: $dmg"
cat "${dmg}.sha256"
