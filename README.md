# Grab It

A macOS 15+ SwiftUI app built from the specification in [docs/SPEC.md](docs/SPEC.md). The app is named **Grab It**, with the `GrabIt` Xcode target and bundle identifier `us.flymedia.GrabIt`. Original code is MIT; no Downer code, branding or project was copied.

This is a working **direct-edition development build**, not an accepted v1 release. It inspects media, snapshots output settings, queues selected items, acquires the best suitable source, probes it, plans copy/encode operations, validates and saves to your chosen folder. Video exports use H.264/AAC MP4; Audio Only uses AAC M4A (default) or MP3. Original mode preserves codecs in Matroska. Instagram images keep their original bytes and validated image type. Collection children retain independent outcomes and retry without re-saving completed children.

Paste a link into the single-line field and choose **Grab It** (or press Return) to immediately add a job and start downloading. During active work, **Queue It** adds downloads in FIFO order. Queue cards display newest first; downloads run oldest first. Waiting items fetch titles, thumbnails, media lengths, and size estimates in the background (up to two metadata lookups at a time), independently of the active download. Metadata failures leave the item queued and are retried when its download begins. Download-time inspection refreshes source URLs and the automatically selected media list. The secondary **Inspect** button optionally previews media and lets you select collection items first. Inspection and queue cards include secondary **View Online** buttons that open the original page in your browser, plus estimated download sizes; completed jobs show actual saved bytes. Estimates use source sizes or bitrate/duration when available, with rough five-minute media and 5 MB photo budgets otherwise. Conversion and retained originals can require additional temporary storage.

## Build and run

Open `GrabIt.xcodeproj` in Xcode 16+ with Swift 6, or run:

```sh
scripts/build.sh Debug
open ".build/xcode/Build/Products/Debug/Grab It.app"
scripts/test.sh
```

After building, `scripts/test-app-ui.sh` checks inspection dismissal and detached selection bindings offline. Pass the derived-data path and configuration when using a custom build folder, for example `scripts/test-app-ui.sh .build/tweak-xcode Release`. Add `--ui` as the third argument to open a fixture window for checking buttons and queue display without starting downloads or restoring queue history.

Inspection and queue cards show media thumbnails and bundled vector platform icons. Completed cards can generate previews from saved files if a source thumbnail expires. New downloads record their completion date and total processing time across attempts, excluding time waiting in the queue. The Video/Audio selector uses Liquid Glass on macOS 26+ and a matching material-based animated selector on macOS 15.

General settings include Light, Dark, and System color modes; System is the default and changes save immediately. Square thumbnails accommodate horizontal and vertical media. Cards show video/audio length (combined length for albums), clearly labeled completion timestamps, and carousel labels for multi-item Instagram posts. Saved counts appear only for multi-item downloads. Export filenames strip reserved characters, invisible direction controls, and device names while preserving normal Unicode titles and emoji, and only append item-index suffixes (`-01`, `-02`, …) for multi-item downloads.

The checked-in Xcode project is ready to use; XcodeGen is only needed to regenerate it from `project.yml`. Builds deliberately disable automatic signing. Tests need current Homebrew yt-dlp, FFmpeg/ffprobe, Deno and gallery-dl; the installed gallery-dl extractor is exercised offline with synthetic Instagram metadata. Automated tests use generated local media and a loopback HTTP server, never commercial sites. Restricted execution environments must permit that local socket and Xcode/compiler caches.

Existing development installs retain their settings and queue history. Grab It uses `Application Support/Grab It` for new installs and continues using an existing legacy support folder to preserve retained-source paths.

## Tools and privacy

Use Tools settings to recheck absolute paths, choose custom tools or an existing Homebrew prefix. The direct build offers explicit installation of missing relevant formulae and targeted updates. Homebrew may install/update their required dependencies. Nothing installs Homebrew itself. Package mutations wait for idle engines. yt-dlp EJS and Deno must be verified for YouTube; custom standalone runtime readiness still needs a dedicated capability implementation.

Only public media is supported. The app has no browser-session or cookie-import controls and rejects legacy authenticated job settings before launching engines or reading files. Source URLs stay local in versioned queue records. Native HTTP requests use no cookie or credential storage. The app ignores ambient extractor configs and disables executable plugin/remote-component discovery. Its bundle contains no Homebrew engines.

Instagram slide/tracking links resolve to the complete post: ordered original photos and compatible videos. When gallery-dl's public endpoint declines extraction, an adapter validates the public structured post response captured by yt-dlp, including every child's identity and type. Unavailable videos are never substituted with poster images. ABC News article links resolve their declared featured video; ordinary web pages use their primary extractor entry rather than collecting unrelated page media.

Quit asks to cancel active work; closing a window keeps jobs running. Cancellation terminates the owned process group with bounded escalation. Failed conversion retains the source; retry reuses it. Finished history can be cleared without deleting exports. Staging cleanup is a separate action.

## Evidence and release gates

Read [ENGINE_COMPATIBILITY.md](docs/ENGINE_COMPATIBILITY.md) for actual versions/cases, [IMPLEMENTATION_STATUS.md](docs/IMPLEMENTATION_STATUS.md) for incomplete acceptance gates, [DISTRIBUTION.md](docs/DISTRIBUTION.md) for signing and Store constraints, and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for exact observed runtime licenses.

Authorized live testing is opt-in:

```sh
MD_LIVE_URL='https://your-authorized-post' scripts/test.sh --filter authorizedLivePipeline
```

Keep that URL out of source control and CI. Set `MD_LIVE_DIRECTORY` to a private folder only when retaining source/output evidence for investigation. Do not publish account data, credentials or signed CDN links. The live harness does not import browser cookies.

For an owner-authorized corpus (one URL per line), run both actual queue modes:

```sh
scripts/test-public-samples.sh video /tmp/private-video-evidence REAL_LINK_SAMPLES.txt
scripts/test-public-samples.sh audio /tmp/private-audio-evidence REAL_LINK_SAMPLES.txt
```

The supplied sample file is ignored by source control. These opt-in tests retain source files, exports and private JSON receipts outside the repository. They verify complete item counts, ordered children, decoded H.264/AAC or audio-only AAC output, image validation, destination checksums and runner shutdown. Photo-only albums correctly have no Audio Only selection. Default CI uses local fixtures only.

`scripts/release-direct.sh` verifies the owner's Developer ID fingerprint, builds a universal app, signs with hardened runtime, verifies and creates a ZIP/checksum. `NOTARY_PROFILE` may name an existing authorized notarytool keychain profile for notarization/stapling. Absence of that profile leaves notarization outstanding. A signed development artifact is not evidence that all site and release acceptance tests passed.
