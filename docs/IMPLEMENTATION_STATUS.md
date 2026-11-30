# Implementation Status — 30 November 2026

## Stage 1: foundation and process safety

Implemented: independent Swift 6 `DownloaderCore` package; minimal Darwin `posix_spawn` bridge (`ProcessBridge`) behind `ProcessRunning`; absolute argument-array launches with no shell; process groups; concurrent bounded stdout/stderr drainage; arbitrary chunk framing; timeout/cancellation/escalation; parallelized deterministic Homebrew/custom discovery (`ToolchainResolver`); stable paths/ownership; concurrent encoder/filter/VideoToolbox/EJS probes; versioned JSON adapters and typed source/output plans.

Evidence: real local `yt-dlp` separately downloads best VP9 video plus Opus audio and merges them, followed by H.264/AAC conversion, complete decode validation, and destination save. AV1 is separately tested with real FFmpeg. Gallery schema fixtures preserve ordered images/video and refuse incomplete membership. Parent/child cancellation and runner-wide shutdown leave no owned processes. Automated suite runs **51 local tests across 17 suites** (`scripts/test.sh`) plus offline SwiftUI regression checks (`scripts/test-app-ui.sh`).

Open: live 4K AV1/VP9 YouTube acquisition (existing live corpus tops out at 1080p).

## Stages 2–3: macOS app & queue

Implemented: native SwiftUI macOS 15+ app with bundled macOS squircle app icon (`AppIcon.appiconset`); paste/Return/text drop intake (up to 20 links per batch); reflexive Video/Audio Only controls that appear for video-capable links and hide for photo posts and Instagram `/p/` albums; high-contrast animated Video/Audio switch; Video output (**Compatible for editing** H.264/AAC MP4 with metadata-derived resolution caps, or **Original quality** MKV in Settings); Audio Only in **M4A (AAC)** (default) or **MP3** (256 kbps `libmp3lame` or compliant copy); destination folder picker with **New Folder** creation; optional **Inspect** workflow for previewing and selecting collection children; single-item clean filenames (no `-01` suffix) with ordered `-01`/`-02` suffixes for multi-item albums; background metadata prefetch for waiting items; ID-safe concurrent `Clear Finished` and per-card `Remove` during active downloads; off-main-thread thumbnail decoding with cached remote preview and local fallback; completion timestamps + elapsed time; **View Online ↗** and **Show in Finder** actions; Light/Dark/System appearance modes; allowlisted privacy-tested diagnostic export; process-group cancellation, retained-source retry, and staging cleanup.

Open: second news-site acceptance case, live X multi-video posts, repeated release-build performance/memory profiling, and optional completion notifications.

## Stage 4: hard media cases

Implemented/tested locally: full-stream bounded packet timing for VFR and raw ADTS AAC; explicit nominal-rate CFR conversion; decoded flash/tone synchronization; portrait short-edge caps with no stretching/upscaling; silent video; H.264/Opus video-copy/audio-encode; H.264/AAC copy plan; MP3 (`libmp3lame`) encode, compliant copy, and container/codec validation; HDR/PQ/HLG capability gates and `zscale`/`tonemap` plan; Dolby Vision rejection; preserved source on validation/conversion failure; future database version rejection; clean quit confirmation and shutdown.

Public-only policy: browser/cookie-import controls are excluded; legacy authenticated references decode passively for history but are rejected before file access or engine launch.

Open: installed Homebrew FFmpeg lacks `zscale` so real HDR→SDR conversion remains untested on local hardware; rotation metadata corpus; missing hardware encoder failure injection; external-drive removal and OS-enforced full-disk/permission tests.

## Stage 5: Open Source Direct Release (GitHub)

Universal `arm64`/`x86_64` Release builds cleanly with zero compiler warnings under Swift 6 strict concurrency (`0.2.0`). `scripts/release-direct.sh` supports Fly Media Developer ID signing, hardened runtime, and `notarytool` notarization/stapling. No external engines are bundled. Public open-source documentation (`README.md`, `CONTRIBUTING.md`, `SECURITY.md`, `CHANGELOG.md`, `docs/privacy-policy.md`, `docs/DISTRIBUTION.md`) is ready for GitHub publication.

Open before v1.0 release: notarization/stapling run with authorized profile, macOS 15 and Intel runtime checks, editor compatibility checks beyond QuickTime Player, and full VoiceOver/keyboard accessibility pass.

## Stage 6: Paid Mac App Store Edition & Future iPhone Exploration

Documented in [`docs/DISTRIBUTION.md`](DISTRIBUTION.md). No sandboxed Store target, bundled runtime, or iOS target is implemented yet. Sandbox feasibility, full dependency license clearance, and App Review guidance remain separate pre-launch gates.
