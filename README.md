<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Grab It">
</p>

# Grab It

A fast, native macOS downloader for public video, audio, and photo posts.

Paste or drop a link and Grab It acquires the best available source, converts it into clean editing-ready files (or preserves original codecs), validates the output, and saves it straight to your chosen folder — no accounts, no cookies, no browser extensions.

**[GitHub Releases](https://github.com/flymedia-us/grab-it/releases)** · **Mac App Store (Planned)** · **[GPLv3](LICENSE)** · [![CI](https://github.com/flymedia-us/grab-it/actions/workflows/ci.yml/badge.svg)](https://github.com/flymedia-us/grab-it/actions/workflows/ci.yml)

Requires macOS 15 or later. Runs natively on Apple silicon and Intel.

## Getting Grab It

Grab It is designed around two distribution editions from one codebase:

- **Open Source Edition (GitHub — Free):** This repository is the complete source code under the [GNU General Public License v3](LICENSE) or later. You can read it, modify it, build it yourself, or download the signed macOS `.dmg` installer directly from [GitHub Releases](https://github.com/flymedia-us/grab-it/releases) at no cost (open the DMG and drag **Grab It** to **Applications**). The GitHub edition does not bundle third-party media engines and uses your local Homebrew tools (`yt-dlp`, `ffmpeg`, `gallery-dl`, and `deno`), which Grab It can detect, install, and update from **Settings → Tools**.
- **All-in-One Edition (Mac App Store — Planned, Paid):** We plan to ship a paid, self-contained Mac App Store edition with everything bundled inside the app, zero external tool setup, and automatic updates through the App Store to support continued development. See [`docs/DISTRIBUTION.md`](docs/DISTRIBUTION.md) for the sandbox, dependency-licensing, and App Review gates required before Store launch.
- **iPhone / iOS (Future):** We are also exploring bringing Grab It to iPhone in the future as a companion app with the same clean, privacy-first workflow.

## Features

- **Paste, drop, and go** — paste one or more links (or drag-and-drop URLs onto the window) and press Return to start immediately; additional links queue in FIFO order while downloads run.
- **Reflexive controls** — the **Video / Audio Only** switch and quality/format pickers appear automatically for video links (YouTube, TikTok videos, Instagram Reels, X, Vimeo, Twitch, news articles, and more) and stay out of the way for photo posts and Instagram albums.
- **Clean, editing-ready output** — Video exports default to **Compatible for editing** (SDR H.264 / AAC MP4 with hardware VideoToolbox encoding and software fallback, CFR normalization, and optional resolution caps up to 2160p), or **Original quality** (codec copy in Matroska MKV) via **Settings → General**.
- **Audio Only in M4A or MP3** — extract clean audio tracks as **M4A (AAC)** (default) or **MP3** (256 kbps), skipping re-encoding when the source stream already matches.
- **Complete photo posts & carousels** — Instagram posts and mixed photo/video carousels download in original order, keeping photos as validated original image files without substituting posters for unavailable videos.
- **Optional Inspect workflow** — preview media, check estimated download sizes, and pick individual slides from multi-item posts before queuing.
- **Background metadata prefetch** — waiting queue items fetch titles, thumbnails, lengths, and size estimates in the background without blocking the active download.
- **Smart file naming & safe saving** — sanitizes reserved characters and control characters while keeping Unicode and emoji, omits `-01` suffixes on single-item downloads, preserves `-01`/`-02` ordering on multi-item albums, verifies SHA-256 checksums, and uses atomic exclusive renames so existing files are never overwritten.
- **Reliable cancellation & retry** — each engine runs in its own OS process group for clean cancellation and quit cleanup; failed conversions retain their downloaded source so retries skip re-downloading.
- **Native macOS polish** — Light, Dark, and System appearance modes, Create New Folder directly in the destination picker, **View Online ↗** and **Show in Finder** links, right-click card actions, and keyboard shortcuts (`⌘⇧V`, `⌘Return`, `⌘I`, `⌘K`).
- **Private and public-only** — no accounts, no analytics, no browser-cookie or session import, and no ambient extractor config files.

## Requirements & external tools (GitHub edition)

The free GitHub edition invokes local tools outside the app bundle rather than redistributing them:

```sh
brew install yt-dlp ffmpeg gallery-dl deno
```

Grab It discovers Homebrew tools automatically (no shell startup scripts required). You can inspect versions, verify YouTube EJS and hardware H.264 readiness, choose custom tool paths or Homebrew prefixes, and install/update missing formulae from **Settings → Tools**.

## Building

Requires Xcode 16 or later (Swift 6). The app targets macOS 15+.

```sh
open GrabIt.xcodeproj
```

Or build from the command line:

```sh
scripts/build.sh Release
open ".build/xcode/Build/Products/Release/Grab It.app"
```

The Xcode project is checked in; [`project.yml`](project.yml) is only needed if you regenerate it with [XcodeGen](https://github.com/yonaskolb/XcodeGen) after adding or removing files (`xcodegen generate`).

## Testing

```sh
scripts/test.sh
```

Automated tests run offline against generated local media and a loopback HTTP server — never commercial websites. They require Homebrew `yt-dlp`, `ffmpeg`/`ffprobe`, `deno`, and `gallery-dl`.

After building the app, run the offline UI model checks:

```sh
scripts/test-app-ui.sh .build/xcode Release --headless
```

Pass `--ui` instead of `--headless` to open an interactive fixture window for inspecting buttons and queue cards without starting downloads or touching your saved queue history.

Opt-in live testing against your own authorized public URLs is also supported outside CI:

```sh
MD_LIVE_URL='https://your-authorized-public-link' scripts/test.sh --filter authorizedLivePipeline
```

Keep personal or test URLs out of source control and CI.

## Release builds & distribution

See [`docs/DISTRIBUTION.md`](docs/DISTRIBUTION.md) for automated GitHub Release DMG builds (`.github/workflows/release.yml`), Developer ID signing and notarization (`scripts/release-direct.sh`), and the engineering, licensing, and App Review gates for the planned Mac App Store and future iPhone editions. Pull-request CI builds unsigned verification artifacts only.

## Project structure

```text
App/                         macOS SwiftUI app target (AppModel, views, Assets.xcassets)
Packages/DownloaderCore/     Swift 6 core package: process groups, extractors, planners,
                             transcoding, validation, atomic file finalization, persistent queue
Tests/                       Offline SwiftUI model & fixture window checks
packaging/dmg/               Styled drag-to-Applications DMG background and dmgbuild layout
scripts/                     Build, test, UI check, DMG packaging, and signed direct-release scripts
docs/                        Specification, distribution gates, compatibility evidence, privacy
```

## Privacy & public media

Grab It supports **public media only**. It has no login flow, no browser-cookie import, no analytics, and no cloud backend. Network requests for thumbnails and public pages use ephemeral `URLSession` configurations with cookie and credential storage disabled. Queue history stays local on your Mac in `Application Support/Grab It/jobs.json`, and **Settings → Advanced → Export Diagnostics** exports only allowlisted tool versions, capability flags, and queue stage counts — never URLs, titles, or file paths. See [`docs/privacy-policy.md`](docs/privacy-policy.md) for details.

## Contributing

See [`CONTRIBUTING.md`](CONTRIBUTING.md) and our [`CODE_OF_CONDUCT.md`](CODE_OF_CONDUCT.md). Please open an issue before starting anything larger than a small fix.

## Support and security

Use GitHub Issues for bugs and feature requests. Please report security-sensitive issues privately according to [`SECURITY.md`](SECURITY.md).

## License

Copyright © 2026 Fly Media LLC.

Grab It is free software under the [GNU General Public License v3](LICENSE) or later. Bundled platform icons are sourced from Simple Icons under CC0 1.0, and external tools used by the GitHub edition remain under their own upstream licenses — see [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

Fly Media LLC is the sole copyright holder and also plans to distribute paid, self-contained editions through the Mac App Store (and potentially iOS) under Apple's standard terms. That dual distribution is not a GPL violation: a copyright holder may license its own work on any terms it chooses. The GPLv3 grant remains in force for every copy obtained from this repository.

Contributions must be licensed to Fly Media LLC under terms that permit App Store redistribution — see [`CONTRIBUTING.md`](CONTRIBUTING.md).
