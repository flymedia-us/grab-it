# Changelog

## Unreleased

- **Tool Updates & Diagnostics:** Added Homebrew tool update checks in Settings and improved `yt-dlp` challenge error guidance.
- **UI Polish:** Refined intake controls, window spacing, and destination folder control styling.
- **Public Launch & Automated DMG Releases:** Aligned with Fly Media's release conventions (`DEVELOPER_ID_P12_*` and `APP_STORE_CONNECT_*` secrets), removed hardcoded signing identifiers from configs/scripts/docs, embedded `LICENSE` in `Grab It.app/Contents/Resources/LICENSE` and GitHub Releases for GPLv3 compliance, added styled drag-to-Applications DMG packaging (`packaging/dmg/`, `scripts/package-dmg.sh`), automated tag-triggered Releases (`.github/workflows/release.yml`), SHA-pinned CI with Intel macOS 15 compatibility tests, `.github/CODEOWNERS`, `CODE_OF_CONDUCT.md`, GitHub issue/PR templates, and grouped Dependabot updates.

## 0.2.0 — 2026-11-30

- **App Icon:** Added a full macOS continuous-squircle app icon (`AppIcon.appiconset`).
- **MP3 Audio Export:** Added `MP3` alongside `M4A (AAC)` (default) for Audio Only downloads, including `libmp3lame` encoding, compliant MP3 stream copy, validation, and backward-compatible queue decoding.
- **Reflexive Intake UI:** Show the Video / Audio Only switch and Quality/Format controls only when a link or inspected collection contains video; keep photo posts and Instagram `/p/` albums clutter-free and prevent leftover Audio Only settings from blocking photo saves.
- **Destination Folder Creation:** Enabled native **New Folder** creation inside the save-folder picker (`NSOpenPanel.canCreateDirectories`).
- **Cleaner Single-Item Filenames:** Omitted `-01` suffixes on single-item downloads while preserving ordered `-01`/`-02` suffixes for multi-item albums and carousels.
- **Redesigned UI & Cards:** Polished the intake card, high-contrast Video/Audio switch, queue cards (full-width titles, bottom-aligned **View Online ↗**, completion timestamps with elapsed time, per-card dismiss, right-click context menus), severity-aware dismissible status banners, auto-saving settings (moving Output Preset and Retain Originals into Settings → General), and off-main-thread thumbnail decoding.
- **Queue & Toolchain Improvements:** Fixed stale job-index updates during active downloads (enabling `Clear Finished` and individual `Remove` while downloads run), cleared retained staging paths on staging cleanup, parallelized tool discovery and capability probes in `ToolchainResolver`, and expanded URL query normalization for X/Twitter subdomains and TikTok photo posts.
- **Public Launch Documentation:** Rewrote `README.md` and `docs/DISTRIBUTION.md`, added `CONTRIBUTING.md`, `SECURITY.md`, `CHANGELOG.md`, and `docs/privacy-policy.md`.

## 0.1.0 — 2026-10-06

- Initial direct-edition macOS SwiftUI app and `DownloaderCore` Swift 6 package.
- Public media inspection, queuing, background metadata prefetch, H.264/AAC MP4 & Original MKV output, AAC M4A audio export, Instagram photo/mixed carousel support, process-group cancellation, checksum-verified atomic saving, and privacy-safe diagnostic export.
