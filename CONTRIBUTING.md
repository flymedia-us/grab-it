# Contributing to Grab It

Thanks for your interest in Grab It. Bug reports, clear reproductions, and pull requests are all welcome. All participation is governed by our [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md).

## Before you start

- **Bugs and features:** Open an issue first for anything larger than a small fix so we can align on the design before you invest time.
- **Architecture boundary:** Keep `Packages/DownloaderCore` free of SwiftUI and AppKit dependencies (Foundation, CryptoKit, ImageIO, UniformTypeIdentifiers, and the minimal `ProcessBridge` C target only) so the core pipeline stays unit-testable and portable toward future Apple platforms such as iOS. UI state and macOS window chrome belong in `App/`.
- **Strict concurrency & warnings:** The project builds with Swift 6 strict concurrency (`SWIFT_STRICT_CONCURRENCY: complete`). Keep builds warning-free rather than silencing warnings locally.
- **Tests:** Run `scripts/test.sh` and `scripts/test-app-ui.sh` after building. New core behavior needs deterministic offline tests using generated local media or loopback HTTP fixtures — never live third-party sites.
- **Public media only:** Grab It does not support browser-cookie import, session extraction, DRM bypass, or authenticated private downloads. Do not add cookie/login features or commit private URLs, signed CDN links, or credentials to tests or docs.

## Developer Certificate of Origin and license grant

Grab It is designed to be distributed two ways from one codebase: as GPLv3 source from this repository, and as a planned paid, self-contained binary on the Mac App Store (and potentially iOS). Apple's App Store distribution terms are not compatible with the GPL, so this only works while Fly Media LLC holds the rights to every line of the code. A single contribution that Fly Media LLC cannot relicense would block App Store distribution — forcing us to either withdraw the Store app or revert your work.

To keep both channels open, **by submitting a pull request you agree to the following**:

1. You certify the contribution is your original work, or that you have the right to submit it under these terms (the [Developer Certificate of Origin 1.1](https://developercertificate.org/)).
2. You grant Fly Media LLC a perpetual, worldwide, non-exclusive, royalty-free, irrevocable license to use, reproduce, modify, publicly display, sublicense, and distribute your contribution **under any license terms**, including GPLv3 and including proprietary App Store distribution terms.
3. You retain full copyright in your contribution. This is a license grant, not an assignment — you may continue to use your own work however you wish.

Add a `Signed-off-by` line to your commits to record this:

```sh
git commit -s -m "your message"
```

If you would rather not grant that license, please open an issue describing the change instead of a pull request — we can implement it independently.

## Third-party material and licensing

- Do not commit code, icons, screenshots, or assets copied from competing applications.
- Do not commit third-party media binaries (`yt-dlp`, `ffmpeg`, `gallery-dl`, `deno`, Python runtimes) into this repository.
- Any new dependency or bundled asset must be documented in [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) with its exact license text or identifier.

## Running checks locally

```sh
scripts/test.sh
scripts/build.sh Release
scripts/test-app-ui.sh .build/xcode Release --headless
```
