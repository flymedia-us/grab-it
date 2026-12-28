# Distribution & Release Strategy

Grab It follows a dual-distribution model similar to Fly Media's [AppleTree](https://github.com/flymedia-us/appletree):

1. **Open Source Edition (GitHub — Free):** Complete GPLv3-licensed source code and free direct macOS builds using the user's own local Homebrew tools.
2. **All-in-One Edition (Mac App Store — Planned, Paid):** A paid, self-contained macOS app with zero external tool setup and automatic updates via the App Store to fund ongoing development.
3. **iPhone / iOS Edition (Future):** A potential future iOS version bringing the same privacy-first public-media workflow to iPhone.

---

## 1. Open Source Direct Edition (GitHub — Free)

- **Target & identity:** `GrabIt` target, display name **Grab It**, bundle identifier `us.flymedia.GrabIt`, macOS 15.0 deployment target, universal `arm64` + `x86_64` binary.
- **License:** Original Swift code and the small `ProcessBridge` C helper are licensed under the [GNU General Public License v3](../LICENSE) or later, copyright © 2026 Fly Media LLC. Dual distribution on the App Store relies on Fly Media LLC holding sole copyright plus the contributor license grant in [`CONTRIBUTING.md`](../CONTRIBUTING.md).
- **No bundled engines:** The GitHub edition intentionally bundles no Homebrew binaries, Python runtimes, `yt-dlp`, `gallery-dl`, `ffmpeg`, or `deno`. Users install and manage external tools locally via Homebrew (or point to custom tool paths in **Settings → Tools**).
- **Updates:** Direct GitHub builds are downloaded manually (no Sparkle auto-updater or background update feed).

### Signing, notarization, and DMG packaging (`scripts/release-direct.sh` & `scripts/package-dmg.sh`)

Run `SIGNING_IDENTITY="Developer ID Application: ..." scripts/release-direct.sh` from a clean, tested commit:

- Requires `SIGNING_IDENTITY` to match a valid **Developer ID Application** certificate in the local keychain (by certificate name, SHA-1 fingerprint, or `auto` when exactly one Developer ID Application identity is installed). Never substitute an Apple Development certificate or ad-hoc signature for a public release.
- Builds the universal `Release` binary with automatic signing disabled and embeds `LICENSE` inside `Grab It.app/Contents/Resources/LICENSE` (required by GPLv3 for binary distributions) before signing.
- Signs `Grab It.app` explicitly with hardened runtime (`--options runtime`) and a secure timestamp, without blanket `--deep` signing (`--deep` is used only during `codesign --verify --deep --strict`). Any future nested runtime must be signed inside-out before signing the outer app bundle.
- Supports notarization via the shared Fly Media App Store Connect API credentials (`APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_API_KEY` or `APP_STORE_CONNECT_API_KEY_PATH`), or a local `notarytool` keychain profile (`NOTARY_PROFILE`).
- Staples the notarization ticket to `Grab It.app`, builds the styled retina drag-to-Applications disk image (`Grab-It-<version>-universal.dmg`) via `scripts/package-dmg.sh` and `packaging/dmg/`, signs/notarizes/staples the DMG, mounts the final DMG read-only to re-verify `codesign --verify --deep --strict`, `stapler validate`, and `spctl --assess` on the packaged `.app`, and writes `Grab-It-<version>-universal.dmg.sha256`.
- Keep signing certificates, `.p12`/`.p8` keys, and keychain profiles out of source control and CI logs.

### Automated GitHub Releases (`.github/workflows/release.yml`)

Pushing a version tag (`v*.*.*`, e.g., `git tag v0.2.1 && git push origin v0.2.1`) runs the full CI suite (tests, universal `arm64` + `x86_64` build, headless UI checks, and DMG layout verification), verifies that the tagged commit is on `origin/main` and matches `MARKETING_VERSION` in [`project.yml`](../project.yml), builds and notarizes the universal DMG, and publishes `Grab-It-<version>-universal.dmg`, `Grab-It-<version>-universal.dmg.sha256`, and `LICENSE` to GitHub Releases.

Grab It follows the **shared Fly Media release convention** used by [AppleTree](https://github.com/flymedia-us/appletree) and Neutron. No signing identifiers or certificates are committed to the repository; configure these five repository (or organization) secrets in **Settings → Secrets and variables → Actions**:

| Secret | Format |
| --- | --- |
| `DEVELOPER_ID_P12_BASE64` | Base64 of a Fly Media Developer ID Application `.p12` including its private key |
| `DEVELOPER_ID_P12_PASSWORD` | The `.p12` export password |
| `APP_STORE_CONNECT_KEY_ID` | App Store Connect team API key ID |
| `APP_STORE_CONNECT_ISSUER_ID` | App Store Connect API issuer ID |
| `APP_STORE_CONNECT_API_KEY` | Raw `.p8` text including its BEGIN/END lines (not base64) |

A manual **Actions → Release → Run workflow** on `main` builds and uploads the DMG as a workflow artifact without publishing a Release (with an optional `allow_unsigned` dry-run flag for smoke-testing before uploading secrets).

---

## 2. Paid All-in-One Mac App Store Edition (Planned)

The paid Mac App Store edition is intended to be the effortless, turn-key option: everything self-contained inside the `.app` bundle, sandboxed, signed for the Mac App Store, and automatically updated by macOS.

There is no Store target or bundled runtime in this repository yet. Three separate gates must be completed before shipping a Mac App Store build:

1. **App Sandbox & self-contained runtime:**
   - Build a dedicated Store target/configuration with `ENABLE_APP_SANDBOX = YES` and exclude all Homebrew discovery, installation, and update code at compile time (not merely hidden in UI views).
   - Bundle and inside-out sign every embedded runtime/executable with sandbox inheritance entitlements, using app-container staging and security-scoped bookmarks for user-selected destination folders.
   - Verify Python/JS imports, TLS certificates, temp directories, and subprocess IPC strictly inside the macOS App Sandbox.
2. **Complete dependency licensing audit:**
   - Inventory every bundled binary, shared library, and transitive dependency with exact versions, build flags, and license texts.
   - Resolve GPL/LGPL obligations for any bundled media libraries (e.g., building an LGPL-only FFmpeg configuration or using native Apple AVFoundation/VideoToolbox pipelines where feasible, and auditing `gallery-dl`/GPL components). See [`THIRD_PARTY_NOTICES.md`](../THIRD_PARTY_NOTICES.md).
3. **App Review & media-source compliance:**
   - Disclose the exact intended supported sources cleanly during review against [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) §§2.4.5, 2.5.2, and 5.2.3.
   - Never hide, gate, or remotely unlock undisclosed capabilities after review.
   - The free GitHub edition remains independent; if App Store policies constrain certain sources, any Store edition scope differences will be stated transparently.

---

## 3. Future iPhone / iOS Edition (Exploratory)

Bringing Grab It to iPhone is a long-term goal, sharing `DownloaderCore`'s data models, URL normalization, naming, storage estimation, and queue state design wherever possible.

Key architectural differences to plan for before starting an iOS target:

- **No external CLI subprocesses:** iOS does not permit spawning external binaries (`posix_spawn` for `yt-dlp`, `ffmpeg`, `deno`, or `gallery-dl` is unavailable). An iOS edition must execute extraction and media remuxing/transcoding strictly in-process using native Swift networking (`URLSession`), Apple frameworks (`AVFoundation`, `VideoToolbox`, `ImageIO`, `Photos`), and/or reviewed embeddable libraries.
- **Save destinations:** Integrate with the iOS Photos library (`PHPhotoLibrary`) and Files app (document picker / Share Sheet extension) rather than macOS `NSOpenPanel`.
- **Same privacy & review bar:** Public media only, no account/cookie harvesting, and full App Review disclosure.

---

## Pre-publication checklist (GitHub 1.0 release)

- [ ] Run `scripts/test.sh` (all core & local media fixture suites passing) and `scripts/test-app-ui.sh .build/xcode Release --headless`.
- [ ] Run `scripts/release-direct.sh` with a valid Developer ID identity and `NOTARY_PROFILE`; verify `codesign --verify --deep --strict`, `xcrun stapler validate`, and `spctl --assess`.
- [ ] Runtime-verify the notarized universal build on both Apple silicon and Intel Macs, including macOS 15.
- [ ] Complete remaining live-corpus checks (4K AV1/VP9, additional news site, HDR visual check on a `zscale`-capable FFmpeg, editor import/scrubbing checks).
- [ ] Publish the canonical privacy policy URL before any Mac App Store submission.
