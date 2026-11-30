# Contributing to Grab It

Thanks for your interest in Grab It. Bug reports, clear reproductions, and pull requests are all welcome.

## Before you start

- **Bugs and features:** Open an issue first for anything larger than a small fix so we can align on the design before you invest time.
- **Architecture boundary:** Keep `Packages/DownloaderCore` free of SwiftUI and AppKit dependencies (Foundation, CryptoKit, ImageIO, UniformTypeIdentifiers, and the minimal `ProcessBridge` C target only) so the core pipeline stays unit-testable and portable toward future Apple platforms such as iOS. UI state and macOS window chrome belong in `App/`.
- **Strict concurrency & warnings:** The project builds with Swift 6 strict concurrency (`SWIFT_STRICT_CONCURRENCY: complete`). Keep builds warning-free rather than silencing warnings locally.
- **Tests:** Run `scripts/test.sh` and `scripts/test-app-ui.sh` after building. New core behavior needs deterministic offline tests using generated local media or loopback HTTP fixtures — never live third-party sites.
- **Public media only:** Grab It does not support browser-cookie import, session extraction, DRM bypass, or authenticated private downloads. Do not add cookie/login features or commit private URLs, signed CDN links, or credentials to tests or docs.

## Developer Certificate of Origin and distribution

Grab It is developed openly under the [MIT License](LICENSE) on GitHub, and Fly Media LLC also plans to ship paid, self-contained editions on the Mac App Store (and potentially iOS) under Apple's standard distribution terms.

By submitting a pull request you agree that:

1. Your contribution is your original work, or you have the right to submit it under the [Developer Certificate of Origin 1.1](https://developercertificate.org/).
2. Your contribution is provided under the repository's [MIT License](LICENSE), which permits use, modification, and redistribution in both open-source GitHub releases and commercial App Store builds.
3. You retain copyright in your own contribution.

Record your DCO sign-off on commits with `-s`:

```sh
git commit -s -m "your message"
```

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
