# Grab It — product specification and implementation guide

Version 1.0 · 6 October 2026 · Product name: Grab It.

> **Historical note:** This document preserves the original October 2026 product specification and architecture brief. Two launch decisions were updated after it was written:
> 1. **License:** The open-source repository is licensed under **GPLv3+** (not MIT); see [`LICENSE`](../LICENSE) and [`CONTRIBUTING.md`](../CONTRIBUTING.md).
> 2. **Public media only:** Browser-cookie import and authenticated session handling were intentionally excluded from the shipped app; see [`docs/privacy-policy.md`](privacy-policy.md).

This document is the build brief for a new repository. Implement the app from scratch. Use Downer as a behavioral and architectural reference, not as the starting codebase. The product owner wants a small personal tool that can later be released as open source, free on GitHub and ideally sold through the Mac App Store.

## 1. Product definition

A lightweight, entirely native SwiftUI macOS app that turns a media link into files ready for editing. The primary flow is:

**Paste a link → inspect available media → choose Video or Audio → download the best suitable source → make compatible output → reveal in Finder.**

The interface must stay simple even when extraction, authentication, separate streams, or transcoding are necessary. External command-line tools are the media engine; the app's interface, orchestration, settings and persistence are Swift.

### Required outcomes

- macOS 15+ at launch; native Apple Silicon and Intel app builds. Intel external-tool availability is a separate capability check.
- SwiftUI for all app-owned screens. Apple system APIs and narrow AppKit bridges for native panels, Finder, window lifecycle or permissions are acceptable. No Electron, Tauri, React, HTML UI, embedded web app or general browser.
- Reuse existing Homebrew installations of yt-dlp, FFmpeg/ffprobe and other necessary tools.
- In the direct GitHub edition, offer installation of missing formulae through an existing Homebrew installation.
- YouTube videos and Shorts; ordinary supported video pages including news sites; X video posts; TikTok videos; Instagram photo/video posts, mixed carousels and Reels.
- Video with audio, video without audio when the source is silent, and Audio Only.
- Default video export: MP4 with H.264 and AAC when audio exists.
- Highest-quality acquisition must not be restricted to H.264. YouTube AV1/VP9/HEVC sources may be downloaded and then converted.
- Resolution and destination controls without raw codec/format IDs in the primary UI.
- A small persistent queue with honest progress, cancellation, retries and relaunch recovery.
- Free direct releases and public source. Paid Mac App Store distribution is a goal with explicit technical and review gates, not a promised v1 capability.

### Meaning of “works with a site”

Support is item-level and based on current extractors. It does not mean every URL, private item, subscription, region or live stream works. Show actionable failure states. Do not silently return an HTML page, thumbnail, missing carousel items or a lower-quality file and call that success.

### Recommended launch decisions

These are defaults for implementation, not questions blocking development:

- Minimum macOS: 15.0. Do not spend v1 effort supporting older releases.
- Own Swift source license: MIT, with separate dependency notices and license review for redistributed components.
- One main window, standard toolbar, queue below the intake area, native Settings window. Optional menu bar access after the core flow works.
- Video default: **Compatible for editing**.
- Resolution default: **Highest available**. Show expected resolution and a “conversion required” note before enqueueing when known.
- Audio default: **M4A (AAC)**. MP3 and WAV are optional secondary choices.
- Default download folder: Downloads; let the user choose and remember another folder.
- Scheduling: one active media item end to end; two concurrent metadata inspections maximum.
- Originals: remove successful intermediates by default; an Advanced option can retain them.
- No account, cloud service, analytics or subscription requirement.
- No product name, icon or branding copied from Downer. The owner selected Grab It as the product name.

## 2. Scope and priority

All named source categories are v1 requirements. Deliver them in stages, but do not label v1 complete before Instagram's photo and mixed-carousel cases work.

### P0: foundation and ordinary video

Native UI; dependency discovery; explicit Homebrew installs; link inspection; YouTube/Shorts; supported news-page videos; X/TikTok video; resolution controls; best-source download; compatible video/audio output; basic queue; cancellation; destination; error handling.

### P1: complete launch scope

Instagram photos, posts, Reels and mixed carousels; selective item downloads; opt-in browser authentication; persisted jobs; conversion-only retry; HDR handling; final validation; recovery from interruption; release signing and notarization.

### P2: later additions

YouTube playlist item selection, subtitles/chapters/metadata sidecars, video-only toggle, ProRes export, Safari Share Extension, Shortcuts/App Intents, global shortcut, optional menu bar window, local-file conversion, per-site defaults.

If a YouTube video URL contains a playlist parameter, inspect the single video by default. A playlist-only URL must explain that playlist selection is not yet supported rather than starting a large download automatically. Multi-item posts/carousels are required and are not treated as optional playlists.

### Out of scope

DRM decryption, paywall circumvention, full profile/channel crawling, Instagram Stories and Highlights, recording ongoing live streams, scheduled subscriptions, browser extensions in v1, remote extraction servers, AI features, torrent/HTTP download-manager features, an integrated media library/player, arbitrary FFmpeg flags, scripts/plugins, background daemons or launch at login. Completed live-stream recordings can be treated as ordinary videos when the extractor supports them.

TikTok photo posts are a future extension; v1's TikTok requirement is video. News-page support covers extractor-supported pages and direct non-DRM media, not arbitrary browser network capture.

## 3. User experience

### Main window

Use standard macOS controls, SF Symbols, system typography/materials, keyboard navigation, VoiceOver labels, light/dark appearance and Reduce Motion behavior. Avoid custom gesture-only controls and macOS 26-only styling.

The intake area contains:

- URL field with Paste, drag-and-drop links/text and Return to inspect.
- Video / Audio segmented control.
- Resolution picker: Highest available plus only the actual useful caps found in metadata, such as 2160p, 1440p, 1080p, 720p and 480p.
- Output preset: Compatible for editing by default; Original quality in an Advanced disclosure.
- Destination folder label with Change.
- One primary action that progresses from Inspect to Add to Queue/Download.

Inspection shows thumbnail, title, site, duration, available resolution and item count. An unsupported or still-inspecting URL must not appear download-ready. Handle missing metadata gracefully. For multiple pasted links, create separate inspections, show their status, then allow enqueueing. Accept only valid HTTP(S) source URLs; reject local-file and executable URL schemes. URLs and titles are data, never executable commands.

For a carousel or multi-video post, show selectable item thumbnails, item type, original order and Select All. All selectable items for the current mode are selected by default. In Audio mode, images remain visible but disabled with “No audio”; silent videos receive the same explanation. A mixed post must not discard images in Video mode. Label its action with the selected item count and make clear that photo files will be saved too; disable resolution controls for image-only selections.

Queue rows show title, output choice, destination, stage, progress when known, and Cancel/Retry/Show in Finder. Completed jobs can be cleared from history without deleting files. Deleting exported files is a distinct action.

### Honest progress

Display stages: Inspecting, Waiting, Downloading, Merging, Converting, Checking, Saving, Completed, Failed, Cancelled, Interrupted and Partially completed. Internal stages can be more detailed.

Network progress and conversion progress are separate. Do not leave the row at “100%” while conversion is still running. Use indeterminate progress when the source provides no total. Collection jobs show both item count and current-item stage; bytes alone do not represent total work.

### Settings

General: default folder, default output mode, maximum resolution, optional completion notification.

Media: Compatible/Original default, retain originals, Audio format, optional Fast/Best conversion preference. Avoid bitrate sliders and format IDs.

Tools: discovered paths, versions, capability status, Browse for custom tools, Recheck, Install Missing Tools and explicit Update Tools in the direct build.

Authentication: None by default; opt-in supported browser/profile or user-selected cookies file; Forget/Clear Session.

Advanced: privacy-safe diagnostic export, reset local history, optional source metadata sidecar. Raw logs are collapsed and bounded, not the main product UI.

## 4. Engine dependencies and Homebrew

### Required tools by capability

- yt-dlp: ordinary video extraction and downloads.
- ffmpeg: stream merging, transcoding and audio extraction.
- ffprobe: stream inspection and output validation; installed with the ffmpeg formula.
- Deno and yt-dlp EJS components: current full YouTube extraction support.
- gallery-dl: Instagram image and collection extraction. Keep it behind an adapter; do not require the user to understand which extractor handled a post.

As checked on 6 October 2026, Homebrew's yt-dlp formula already depends on Deno and includes yt-dlp-ejs. Do not assume older or custom installations contain them. Probe capabilities and report missing support. See the [formula](https://github.com/Homebrew/homebrew-core/blob/main/Formula/y/yt-dlp.rb) and [EJS guide](https://github.com/yt-dlp/yt-dlp/wiki/EJS).

### Discovery

A Finder-launched app does not reliably inherit an interactive shell's PATH.

Search, in order: explicit user overrides; the selected/configured Homebrew prefix; architecture-appropriate /opt/homebrew/bin and /usr/local/bin; approved inherited PATH directories. Allow a custom brew location. Prefer native-architecture tools; report a tool that needs unavailable Rosetta or has broken dynamic-library dependencies.

Use absolute executable URLs. Check executable status, launch with a short timeout and capture version/capability output asynchronously. Resolve symlinks for identity/ownership checks but retain stable Homebrew bin/opt paths for future upgrades; never persist a versioned Cellar path as the sole location.

Set a deliberate child-process PATH including selected tool directories and standard system directories. Probe FFmpeg encoders/filters and yt-dlp runtime readiness, not merely whether a file exists. Detect ffprobe separately even though it normally ships with FFmpeg.

Homebrew's default prefixes are /opt/homebrew on Apple Silicon and /usr/local on Intel. Current support favors macOS 15+; older OS compatibility is not just a SwiftUI deployment-target question. [Homebrew installation guidance](https://docs.brew.sh/Installation).

### Install and update behavior — direct build

1. Show exactly which formulae are missing, what they enable and that Homebrew may install their dependencies.
2. After an explicit Install action, invoke the discovered brew executable with an argument array for missing formulae, e.g. install yt-dlp ffmpeg gallery-dl. ffprobe is not a separate formula.
3. Serialize package mutations. Show live bounded output, cancel/error state and then rerun discovery.
4. An Update action targets the relevant Homebrew-owned formulae only; never upgrade the entire installation. Do not use yt-dlp -U on a Homebrew-managed tool.
5. Do not replace valid user installations or install alternate copies silently. Custom paths are not assumed to be Homebrew-owned.
6. Freeze each active job's ToolchainSnapshot. Defer tool mutations until engine processes are idle; re-resolve paths before subsequent jobs.

If Homebrew itself is missing, provide a native explanation and Open Homebrew Website. Offer a user-initiated official bootstrap flow only if it can properly handle prerequisite and authorization interaction, using the user's Terminal rather than a privileged app helper. Do not silently install Homebrew, run arbitrary curl-to-shell scripts or collect an administrator password inside the app. Installing formulae through existing Homebrew is required; automatic Homebrew bootstrap is not required for v1.

## 5. Extraction and Instagram

Implement versioned adapters that normalize upstream output into the same model. Keep site conditionals out of SwiftUI views.

### Video adapter

Use yt-dlp for YouTube, X, TikTok and supported website/news pages. Inspect structured JSON, not human-readable console text. Scope a single URL carefully; use no-playlist semantics unless a deliberate collection selection is supported.

A plain MP4/HLS/DASH URL can be attempted by the same adapter, with output validation. Unsupported web pages should report “No downloadable media found on this page.” Do not automatically launch a hidden browser or scan an entire site.

### Instagram adapter

Use gallery-dl for discovery of photo posts and collections; use yt-dlp for video extraction where appropriate, including Reels. Routing follows normalized item types and proven extractor behavior, rather than assuming all /p/ URLs are images or all /reel/ links have one particular response shape.

- A post is a collection of image/video children in source order.
- Preserve stable post identity and item index for deduplication.
- Fetch image originals when available. Save original JPEG/PNG/WebP/other supported image bytes; do not transcode images into video or relabel their extension. Image normalization to JPEG is an optional later feature.
- Run video children through the same Compatible/Original media policy.
- On fallback between extractors, merge by stable identity without duplicate assets.
- Redetect expired signed media URLs on retry. Do not persist a direct CDN URL as a durable source of truth.
- A post with N known items is complete only after each selected item is saved and validated. If one fails, expose partial completion and retry just that item.

Use documented gallery-dl JSON/print hooks and controlled configuration. Its metadata is not yt-dlp's schema. Pin parser fixtures to tested engine versions and record those versions. If an engine returns incomplete metadata, don't invent carousel membership or mark completeness as verified. [gallery-dl repository](https://github.com/mikf/gallery-dl), [CLI options](https://github.com/mikf/gallery-dl/blob/master/docs/options.md).

### Configuration isolation

By default ignore ambient yt-dlp/gallery-dl user config. A user's config may contain paths, postprocessors or execution hooks inappropriate for an app. Generate explicit, private app configuration and own all options affecting output.

Do not enable arbitrary plugins, --exec hooks, or remote component fetching by default. For the direct build, Homebrew installs/updates the dependency stack; the app does not download executable extractor plugins during an ordinary job.

## 6. Source selection versus output compatibility

This is the central product behavior: **source quality selection and final-file encoding are separate decisions.**

### Video acquisition

- Highest available: download the best available source according to the metadata and engine ranking, including AV1/VP9/HEVC and separately delivered audio.
- A selected resolution is a maximum output resolution, not a request to upscale.
- Normally prefer the best source at or below that cap. If no appropriate lower source exists but a higher source does, explain/plan a downscale rather than silently violating the cap.
- Choose a single intended audio track, initially the source/default language. Prefer the original audio over dubbed variants when reliably identified; ambiguous cases can expose a small language picker later.
- Do not treat an MP4 container as proof of H.264/AAC.
- Do not filter YouTube acquisition to avc1 solely to satisfy final compatibility; this can lose 1440p/4K.
- Resolution labels must account for portrait video, rotation and actual width/height. Avoid labeling a 1080×1920 Short as 1920p. Use canonical ladder values for normal aspect ratios and actual pixel dimensions when ambiguous.
- Expired metadata/format IDs trigger reinspection, not forced use of a stale format.
- Original mode retains the highest suitable source codecs in a valid container; merging separate streams is still allowed.

For video/audio selection use yt-dlp's structured formats and generate tested selectors or explicit format IDs. A baseline best-source selector is bv*+ba/b, but final policy must be validated against combined streams, silent videos, audio language and caps. Do not paste one format string into every case. [yt-dlp documentation](https://github.com/yt-dlp/yt-dlp).

### Compatible video invariant

A successfully completed Compatible video job must export:

- MP4 container; H.264 video; AAC-LC audio if the input contains audio.
- SDR, 8-bit, 4:2:0; suitable H.264 profile/level for actual resolution and frame rate.
- Correct aspect ratio/orientation and even encoding dimensions without visible stretching.
- Frame rate/cadence preserved where appropriate; editorial-safe constant frame rate for VFR sources after an explicit, tested cadence choice.
- Compatible audio sample rate, normally 48 kHz; preserve supported 44.1 kHz/48 kHz AAC when it avoids needless re-encoding. Stereo is the default for newly encoded audio.
- Fast-start MP4 layout and no misleading source-codec/HDR tags.
- Source duration and A/V synchronization within defined test tolerance.

A silent source produces silent H.264 video with “Source has no audio,” not synthesized silence. A failed conversion must not be reported as completed merely because the source download succeeded.

H.264/AAC is a broadly compatible delivery/editing format, not a lossless editing intermediate. Offer ProRes later if needed. Do not claim H.264 transcoding preserves the source perfectly or that 8K/high-frame-rate H.264 works in every editor.

### Conversion planner

Probe actual downloaded streams before deciding:

1. Already compliant video and audio: remux/copy where necessary; avoid another lossy encode.
2. Compliant H.264, incompatible audio: copy video, encode audio.
3. Incompatible video, compliant audio: encode video, copy audio.
4. Both incompatible: encode both.
5. No audio stream: encode/copy video only.
6. HDR or inappropriate color/pixel format: run the color conversion path before H.264 encoding.

Never use only --remux-video mp4 or a file extension to satisfy the invariant. Container conversion does not change incompatible codecs. Never rely on a generic recode flag that skips a file because it already has the desired extension.

### Encoding strategy

- Fast default: FFmpeg h264_videotoolbox when capability tests confirm a supported output on this machine.
- High-quality software fallback: libx264 when available, starting at CRF 18 / preset medium. These are initial engineering defaults to validate, not universal quality equivalences.
- Probe both encoders. Intel and Apple Silicon have different capabilities; an arbitrary installed FFmpeg may lack libx264 or a useful filter.
- If VideoToolbox fails for a supported reason, offer/attempt one software fallback while retaining the source. Never silently downscale or reduce frame rate to make a hardware encoder work.
- Hardware bitrate/quality controls are not libx264 CRF. Calibrate a small internal quality ladder using resolution, cadence and test clips. Keep those details out of the main UI.
- Source audio that needs conversion uses AAC-LC, generally 256 kb/s stereo and 48 kHz. Do not normalize loudness or increase channel count by default.
- Copy chapters and safe metadata where supported; clear contradictory color/HDR metadata. Do not embed a credential-bearing source URL.
- Read FFmpeg -progress output for conversion; use known duration to compute stage progress with indeterminate fallback.

The exact filter graph and rate-control parameters belong in isolated plans with integration tests. See [FFmpeg usage](https://ffmpeg.org/ffmpeg.html), [encoder options](https://ffmpeg.org/ffmpeg-codecs.html) and [VideoToolbox implementation](https://github.com/FFmpeg/FFmpeg/blob/master/libavcodec/videotoolboxenc.c).

### HDR handling

Prefer a comparable SDR source when it has the same resolution/cadence and avoids unnecessary color loss. Do not impose this preference at the cost of silently reducing the selected resolution. For a higher-quality HDR source, perform real HDR→SDR tone mapping to BT.709; changing color tags alone is wrong.

Treat PQ and HLG separately based on probed metadata. Linearization, tone mapping, gamut conversion and output tagging must be tested. Detect missing zscale/tonemap or an alternative validated implementation. If the installed tools cannot make a valid compatible result, explain the missing capability and keep the source for retry.

Dolby Vision and poorly tagged sources require explicit support or a clear unsupported-conversion error; do not apply a generic HDR filter blindly. [FFmpeg filter source/documentation](https://github.com/FFmpeg/FFmpeg/blob/master/doc/filters.texi).

### Audio Only

Download the best audio stream independently; do not fetch a 4K video to extract its sound unless the source only offers a combined stream.

Default output is .m4a with AAC-LC. Copy compatible AAC when possible. Convert Opus/other codecs only when required. MP3 and PCM WAV can be secondary options, with correct extensions and containers. Explain “This post has no audio” for images and silent clips; fail/skip those selected children explicitly instead of making empty audio files.

## 7. Pipeline, queue and files

One item moves through:

queued → inspecting (or cached inspection) → acquiring → probing → planning → merging/converting → validating → saving → completed

Failures retain the failed stage and recovery action. Collection jobs are parent records with independent child outcomes.

### Workspace and finalization

- Each job has a unique private staging directory, manifest and stable item IDs.
- Downloads and conversions write to staging. Never encode directly over a completed output file.
- Preserve raw downloads until final validation and finalization succeed.
- Generate safe filenames such as title [source-id].mp4; collection names use ordered suffixes 01, 02, etc. Sanitize separators, control characters, reserved names and path traversal.
- Never overwrite unrelated files. Resolve collisions with deterministic suffixes or a clear replacement choice.
- Validate output codec/container, stream presence, dimensions, duration, size and decode usability. Probe success alone is insufficient for truncated or HTML payloads.
- For images validate type and decodability with ImageIO, not just extension.
- Finalization may cross volumes: copy to a uniquely named temporary file in the destination, verify the copy, then rename within that destination. Do not assume an atomic move from app staging to an external disk.
- Only add final exported files to the completed manifest after successful destination write. Keep successful carousel children visible if other items fail.
- Destination permissions, unavailable external drives and disk-full errors get distinct recovery actions.
- Original mode retains source codecs; nonstandard formats can be valid without passing the Compatible codec invariant.
- Retaining originals is an explicit setting. Failed conversion retains source temporarily and offers Retry Conversion; provide cleanup controls.

### Scheduling and recovery

Snapshot preferences and destination when enqueueing; later settings changes cannot mutate waiting jobs.

Persist a versioned Codable JSON job database with atomic writes in Application Support. Keep it simple before considering SwiftData. Store source URLs needed for retry locally, never send them as telemetry; redact sensitive query data in diagnostics. Do not persist browser cookie contents in job records or UserDefaults.

On relaunch, incomplete running jobs become Interrupted. Resume downloads only when partial data and the current extractor support it; otherwise restart acquisition. An interrupted transcode restarts from the retained source. Do not promise resumable encoding.

Cancel interrupts the complete process tree, closes readers and stops publication of outputs. A bounded escalation handles unresponsive children. Quit with active jobs presents Cancel and Quit / Keep App Open. Closing a window must not accidentally terminate a job; do not leave extraction processes running after actual Quit.

Retry only transient failures with a small budget and backoff. Authentication, DRM, permission, disk-full, unsupported format and hard rate-limit failures require an appropriate action. Avoid nested unlimited retries in the app plus extractor.

## 8. Authentication and errors

Public URLs are attempted without browser access. Authentication is opt-in per user choice and can be selected per relevant job.

Direct build options: supported browser/profile through engine cookie import, or a user-selected Netscape-format cookies file. Probe real support for the selected engine/browser; don't promise Safari cookie access without proving its permission path. Prefer Chrome/Firefox support first and graceful Safari limitations.

Never request passwords inside the app. Use the system's authorization prompts where an engine legitimately needs existing Keychain access. Do not ask users to disable macOS security, grant Full Disk Access on first launch or expose raw cookies in logs. User-selected cookie files stay protected; any generated session file is private, temporary and deleted when no longer needed.

Map errors into stable app types: invalid URL; unsupported source; login required; expired session; rate limited; unavailable/private/removed; DRM protected; tools missing/outdated; network failure; insufficient storage; destination unavailable; conversion unavailable/failed; output validation failed.

Show a plain explanation and a relevant action: Retry, Reconnect Session, Update Tools, Choose Folder or Retry Conversion. Keep raw stderr behind details. Redact cookies, authorization headers, signed URLs and private identifiers before exporting diagnostics. Give permission/Keychain errors their own explanation rather than mislabeling them as a generic site failure.

## 9. Architecture

Use a small Swift package for testable core logic and an Xcode macOS application target. Swift 6 concurrency checking; @MainActor for UI state, actors/async sequences for process orchestration and queue work. Avoid a monolithic DownloadManager combining views, installation, extraction and encoding.

Suggested repository shape:

    App/
      DownloaderApp.swift
      Views/
        MainWindow.swift
        IntakeView.swift
        MediaPreviewView.swift
        CollectionPickerView.swift
        QueueView.swift
        SettingsView.swift
      AppModel.swift
      Platform/
        DestinationAccess.swift
        FinderIntegration.swift
    Packages/DownloaderCore/
      Sources/DownloaderCore/
        Models/
        ProcessRunner.swift
        ToolchainResolver.swift
        HomebrewManager.swift
        Extractors/
          YtDlpAdapter.swift
          InstagramAdapter.swift
          GalleryDlAdapter.swift
        MediaProbe.swift
        OutputPlanner.swift
        Transcoder.swift
        OutputValidator.swift
        QueueCoordinator.swift
        JobStore.swift
        Diagnostics.swift
      Tests/DownloaderCoreTests/
        Fixtures/
    docs/
      SPEC.md
      ENGINE_COMPATIBILITY.md
      DISTRIBUTION.md
    scripts/
      test.sh
      release-direct.sh
    LICENSE
    THIRD_PARTY_NOTICES.md

Use protocols for ProcessRunning, ToolchainResolving, MediaExtracting, MediaProbing, Transcoding and JobPersisting. Prefer simple value types over a dependency-injection framework.

Important models:

- ToolchainSnapshot: absolute paths, versions, capabilities, ownership and architecture.
- MediaCollection: original URL, canonical identity, title/site and ordered items.
- MediaItem: stable ID/index, image/video/audio type, preview metadata and available variants.
- OutputPreferences: mode, compatible/original, resolution cap, audio format, retention and destination reference.
- DownloadPlan: extractor, source choice, required tools, staging paths and authentication reference.
- ConversionPlan: stream-copy/encode decisions, resize, color/cadence policy and output invariant.
- JobRecord: version, immutable preferences, child records, stage, bounded progress and recovery state.
- OutputManifest: actual final URLs and validated properties; never guesses paths from titles.

### ProcessRunner requirements

Launch absolute executables with argument arrays; no shell interpolation of URL/title/paths. Terminate options with -- where supported. ffmpeg paths are passed as dedicated arguments.

Drain stdout and stderr concurrently to prevent pipe deadlocks. Handle arbitrary chunk boundaries, UTF-8 splits, bounded buffering, termination races, timeouts and cancellation. Never block the main actor with waitUntilExit.

Parse machine-readable yt-dlp metadata/progress/final-path hooks, FFmpeg key/value progress and gallery-dl's own supported outputs. Do not parse localized normal console text as the core protocol. Engine-generated filenames/paths must remain within the job workspace and be checked before use.

Foundation.Process is the first implementation choice. Prove complete child-process cancellation early; if reliable process-group creation requires a small Darwin posix_spawn bridge, isolate that native implementation behind ProcessRunning. Do not use a shell wrapper as an untested cancellation shortcut.

Use private generated configs and explicit engine options so unrelated user settings cannot execute scripts or alter output paths. Limit logs and metadata; handle hostile/oversized input without retaining unlimited data.

## 10. Lightweight and native requirements

The direct app bundle contains the Swift app and its own assets; it does not duplicate existing Homebrew engines. System-installed tool size is a separate dependency cost, not zero.

Initial performance targets to measure on an Apple Silicon Mac:

- Direct app compressed download under 25 MB, absent a justified dependency.
- Idle main-process memory under 100 MB after launch, no running job.
- No polling loop or continuously active engine while idle.
- UI input remains responsive during metadata, download and conversion.
- One full-resolution encode at a time; system-native hardware encoding when valid.
- No loading entire video files into Swift memory.
- Bound thumbnail cache, history and diagnostic logs.
- Record app-only and child-process memory/CPU separately; never claim a low app RSS represents the full pipeline.

These are engineering targets, not acceptance numbers already measured. The Store bundle may be larger because it must carry its reviewed runtime. macOS 14 support is a later measured stretch goal; do not compromise launch testing to add it.

## 11. Distribution and licensing

### Direct GitHub edition — required first

Free public source and releases, with Homebrew reuse/install/update controls. MIT for original Swift code is the recommended starting point. Include attribution if any Downer MIT code is eventually reused; reference-only use does not require cloning its architecture or branding.

Do not describe every dependency as MIT. gallery-dl is GPL-licensed; yt-dlp's source and precompiled artifacts can have different licenses; FFmpeg's build options affect redistribution. Audit exact components, versions and flags, especially before bundling them. External processes do not automatically settle whether a particular distribution has fulfilled its license obligations. [yt-dlp licensing](https://github.com/yt-dlp/yt-dlp#license), [gallery-dl license](https://github.com/mikf/gallery-dl/blob/master/LICENSE), [FFmpeg legal guidance](https://ffmpeg.org/legal.html).

### Paid Mac App Store edition — goal and gate

The commercial plan is free GitHub distribution and a paid Store download, with no feature paywall or mandatory account in the direct edition. Charging for an open-source app is the owner's desired model; publishing remains contingent on review and dependency rights.

Plan a separate Store configuration/provider sharing the same UI and core models. It would use reviewed, bundled and signed runtimes, container staging and user-selected destination access. Disable Homebrew installation, external updater/plugin fetching and direct-build app updates there. Do not require the Store buyer to install Homebrew.

Apple requires Mac Store apps to be sandboxed, self-contained and updated through the Store; its media-download rules also require authorization from third-party sources. Therefore the exact unrestricted Homebrew-backed product cannot simply be submitted unchanged. An open-source license or user “I own this” checkbox does not provide platform authorization. [App Review Guidelines §§2.4.5, 2.5.2, 5.2.3](https://developer.apple.com/app-store/review/guidelines/).

Before investing in full Store packaging, prototype a sandboxed build that can run its bundled extractor/JS/FFmpeg stack and save correctly. Then assess component licensing and seek review guidance with the intended source support clearly disclosed. Treat Store technical feasibility, licensing and media-source approval as separate gates. Do not conceal capabilities or enable them after review.

If identical functionality cannot be approved, report that outcome to the owner. Keep the full free GitHub app and obtain an owner decision before offering a transparently limited Store edition. Do not silently remove required sources to force an approval.

Embedded command-line tools must obey sandbox inheritance. Keep intermediate files in the app container; don't assume a folder permission acquired by the UI automatically becomes a child process's file access. Prove export from container staging under the app's security-scoped destination access. [Apple sandbox guidance](https://developer.apple.com/documentation/security/protecting-user-data-with-app-sandbox), [file access guidance](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox).

### Signing policy supplied by the owner

For Developer ID distribution:

1. Run security find-identity -v -p codesigning before release signing.
2. Use the organization's **Developer ID Application** certificate (passed via `SIGNING_IDENTITY` to `scripts/release-direct.sh`) when available and appropriate.
3. Use an Apple Development identity only when development signing is specifically required. Mac App Store distribution uses its appropriate distribution identities/profiles rather than Developer ID.
4. Enable the appropriate hardened-runtime configuration; sign nested artifacts intentionally before signing the containing app. Do not use blanket --deep signing as a release strategy.
5. For public direct distribution, notarize and staple the artifact when App Store Connect credentials are available. Otherwise clearly report notarization as outstanding.
6. Verify the signed app and distributed artifact, provide a checksum and retain reproducible build/release notes.

The guide itself does not inspect the owner's current identities or credentials; that check belongs to the actual release task.

## 12. Validation and acceptance

Automated CI must not depend on commercial sites remaining reachable. Use captured sanitized metadata fixtures plus locally generated media, and keep opt-in live tests separate. Never commit credentials, browser databases or signed CDN links.

### Meaningful automated coverage

- Tool discovery: both prefixes, custom paths, missing tools, Homebrew-owned versus custom installs, broken symlinks, architecture mismatch and absent JS support.
- Metadata adapters: YouTube separate streams, combined media, silent video, variable fields, Instagram photo-only/mixed posts, stable ordering and partial extraction.
- Planner: highest AV1/VP9 acquisition followed by H.264; capped resolution; H.264+AAC copy path; H.264+Opus audio-only conversion; audio-only acquisition; missing audio; HDR and VFR handling.
- Process runner: concurrent pipe drainage, split JSON/UTF-8 chunks, flood of stderr, hanging child, cancellation, process-tree cleanup and nonzero exit.
- Files: malicious titles/paths, duplicate filenames, disk-full/destination-loss simulation, validation failure and cross-volume finalization.
- Jobs: settings snapshots, persistence migration, restart after acquisition/transcode and per-child retry without duplicate files.
- Media integration: generated source clips through real ffmpeg/ffprobe, codec and duration checks, decodability and synchronization.

### Manual release corpus — owner-authorized media

YouTube: public video, Short, 1080p/4K source using non-H.264 video, video requiring separate audio merge, audio-only and an access-restricted failure.

Web/news: at least two extractor-supported page URLs, a direct media URL, a supported non-DRM adaptive stream and an unsupported/DRM failure.

Social: X video and multi-video post, TikTok video, Instagram single photo, single video, Reel, photo carousel, mixed carousel and a permission/login failure. Stories are outside v1.

Output: SDR H.264/AAC fast path, AV1/VP9 conversion, HDR→SDR comparison, portrait rotation, VFR, silent video, AAC/Opus audio cases, 1080p cap with no upscaling.

Desktop: Finder launch without shell PATH; spaces/non-ASCII in folder paths; Apple Silicon; Intel when hardware and tools are available; minimum macOS 15 and current shipping macOS; external volume removal; cancel during merge/encode; Quit; relaunch; update tools between jobs.

Editing: import Compatible outputs into QuickTime and the owner's actual editor, initially Final Cut Pro and/or DaVinci Resolve. Check playback, scrubbing, orientation, duration, color and sync. Do not label these apps tested until they have actually been exercised.

Suggested duration tolerance: within the larger of one nominal video frame or 100 ms for simple fixtures; tighter A/V sync checks on known audio/video markers. Explain exceptions for timestamps, trims or discontinuous streams instead of weakening every test.

### Release acceptance

- Every required source category has a recorded successful live case or a clearly disclosed current blocker; no unsupported category marketed as working.
- A high-resolution non-H.264 YouTube input produces the requested compatible H.264/AAC output without silent resolution loss.
- A compliant input is not unnecessarily re-encoded.
- Mixed Instagram carousel saves all selected items in order with correct media types.
- Audio Only avoids unnecessary video download when separate audio exists.
- Failed conversion leaves a recoverable source, not a bogus successful export.
- Cancellation and actual Quit leave no owned engine process running.
- Permissions, missing tools and authentication failures have native, actionable explanations.
- Release build, signing and notarization status are honestly reported.

## 13. Implementation sequence for the agent

1. **Foundation and risk spikes.** Create the native project/core package, deterministic tool resolver, ProcessRunner and tests. Prove best-source YouTube acquisition plus AV1/VP9→H.264/AAC. Prove Instagram mixed-item inspection with gallery-dl. Prove cancellation of yt-dlp's FFmpeg children. Record unsupported capabilities before UI polish.
2. **Small usable vertical slice.** Main window, single-video inspect/download, immutable job settings, destination, probe/planner/transcode/validate/finalize, Audio Only and stage progress.
3. **Queue and all required sites.** Persistent queue, batch intake, X/TikTok/news validation, Instagram ordered selection and images/videos, partial outcomes and retry.
4. **Hard cases.** Opt-in cookies, HDR/VFR/portrait, missing encoder recovery, disk/destination errors, conversion-only retries, relaunch and Quit semantics.
5. **Direct release.** Accessibility and UX pass, minimum/current-OS tests, performance measurement, dependency notices, CI, signed/notarized GitHub artifact.
6. **Store feasibility and packaging.** Early small sandbox spike may run alongside foundation work, but do not make the direct app wait for review approval. Complete licensing/runtime/source-authorization gates before treating the paid Store app as shippable.

Keep a short ENGINE_COMPATIBILITY.md recording tested engine versions, fixture dates and live-case results. Tools move independently of app releases.

## 14. References and evidence boundary

This is a proposed implementation contract, not a tested application or a guarantee of Store approval. Technical and policy sources were checked on 6 October 2026; the implementing agent should recheck changing tool interfaces and submission rules when it builds.

- [Downer](https://github.com/dsameendra/Downer): native interaction, tool discovery and queue reference. MIT. Do not inherit its branding or ad-hoc release policy.
- [yt-dlp](https://github.com/yt-dlp/yt-dlp): metadata, acquisition, selection and structured process output.
- [yt-dlp EJS](https://github.com/yt-dlp/yt-dlp/wiki/EJS): YouTube JavaScript support.
- [Homebrew yt-dlp formula](https://github.com/Homebrew/homebrew-core/blob/main/Formula/y/yt-dlp.rb): current packaged runtime dependencies.
- [Homebrew installation](https://docs.brew.sh/Installation): prefixes, prerequisites and platform support.
- [gallery-dl](https://github.com/mikf/gallery-dl): image/collection engine.
- [FFmpeg](https://ffmpeg.org/ffmpeg.html) and [ffprobe](https://ffmpeg.org/ffprobe.html): processing and inspection.
- [Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/): Store constraints and media authorization.
