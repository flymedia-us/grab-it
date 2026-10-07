# Engine compatibility and actual evidence

Test date: **6 October 2026**. Build/test host: Apple Silicon (arm64), macOS **27.0 (26A428)**, Xcode **27.0 (27A266a)**, Swift **6.4**, app deployment target **macOS 15.0**. The deployment target is not a claim that macOS 15 or Intel runtime testing occurred.

## Observed tools

All GUI-discovered tool locations use stable `/opt/homebrew/bin` or `opt` paths. No shell was launched for app discovery or media work.

- Homebrew **7.0.7**.
- yt-dlp **2026.08.19**, Homebrew revision **2026.8.19_2**.
- yt-dlp-ejs **0.8.0**, imported from the selected Homebrew runtime in an isolated Python capability probe.
- Deno **2.9.7**, aarch64-apple-darwin.
- FFmpeg/ffprobe **9.0.2**, Apple Clang build; libx264, libvpx-vp9, libsvtav1, AAC and Opus available. A real h264_videotoolbox encode probe succeeded.
- gallery-dl **1.32.15**. Originally missing; the owner authorized `brew install gallery-dl`. Homebrew installed cryptography/libyaml and updated the formula's required OpenSSL, Python, libpng and yt-dlp dependencies. No unrelated `brew upgrade` was issued.

**HDR capability limitation:** this FFmpeg exposes `tonemap` but not `zscale`. Compatible HDR conversion is blocked and source data retained. Do not label HDR conversion tested from merely testing the planner/filter capability gate.

## Local automated evidence

`scripts/test.sh` runs deterministic fixtures and generated media. Live tests are disabled without explicit `MD_LIVE_URL` or `MD_SAMPLE_FILE`; neither is a passed live case in CI. Latest full fixture results are recorded in `.build/test-public.log` (ignored by source control): **29 local tests passed; two opt-in live tests skipped**. Tests cover:

- Discovery order for both default prefixes, explicit overrides and a configured prefix; Finder-style discovery with empty inherited directories; broken symlinks; stable versus resolved Cellar identity and ownership; missing tools/JS support; real versions/encoder/filter probes. Native GUI independently showed all six absolute paths, EJS verified and hardware H.264 probe passed after Finder-style launch.
- Engine-ranked highest AV1 source selection with separate audio in a sanitized YouTube-schema fixture; caps/portrait/silent/audio policies. **Real local yt-dlp** downloads a generated higher-resolution VP9 stream plus separate Opus audio through loopback HTTP, merges with its FFmpeg child, converts to H.264/AAC and finalizes. The lower H.264 source is not selected merely for codec compatibility. A real local multi-video-post fixture also verifies that the selected child is acquired alone, even when child format IDs repeat. This is acquisition evidence, not a live YouTube case.
- Real FFmpeg AV1 and VP9 sources plus separate audio → decoded H.264/AAC MP4 at unchanged dimensions. Timing tolerance remains max(one nominal frame, 100 ms) on the usable presentation timeline. H.264/AAC plans copy both streams. H.264/Opus copies video and encodes audio. Silent portrait output stays silent and respects an aspect-preserving cap/no-upscaling rule. VFR fixture becomes CFR at an explicit nominal source cadence. A decoded flash/tone marker confirms sync within 100 ms, beyond merely comparing container durations.
- Gallery schema fixture plus an **installed gallery-dl 1.32.15 offline extractor test** with synthetic Instagram REST post metadata. The real built-in extractor emits three children, normalized to ordered image/video/image. Missing membership/order is not invented. No accounts, media ownership details, signed URLs or cookie data are fixtures.
- Concurrent pipe flooding, byte-split UTF-8/JSON progress, structured postprocessor stage changes, nonzero exit, timeout, oversized output, ignored-TERM child escalation, parent/child cancellation and runner-wide shutdown. A real FFmpeg child is killed/reaped by shutdown. A separate local acquisition test cancels an **actual yt-dlp-owned FFmpeg merge**, once through task cancellation and once through runner-wide shutdown. Test-only exec wrappers record both engine PIDs and rate-limit real FFmpeg inputs; both PIDs disappear and no owned runner process remains. This is a generated local fixture, not a live-site case.
- Workspace containment/symlink escape rejection; malicious names; collision-safe exclusive rename; spaces/non-ASCII destinations; copy checksums; absent destination; invalid HTML payload; versioned queue recovery/future-version rejection; legacy session-reference rejection without reading/modifying cookie files; argument injection/redaction. Long Unicode captions retain stable post identity and ordered item suffixes within filename byte limits.
- Mixed image/video queue with simulated disk-full on item 2: items 1/3 remain saved, parent is partial, retry uses the retained video source and produces one additional file without duplicate photos. Actual output manifests include final URLs/checksums/properties. A real full disk and external-volume removal were not exercised.
- Diagnostic export uses an allowlist of numeric tool versions, capability booleans and aggregate queue stage counts. A privacy test injects sensitive markers into every omitted field, including titles, paths, URLs, sessions, diagnostics and tool output, and verifies none reach the JSON report. Batch inspection failures now retain separate retry/dismiss rows; raw error details are collapsed.
- Thumbnail acquisition has two request slots, a 4 MB input limit, 160-pixel ImageIO downsampling and a 64-entry/4 MB memory cache. Its ephemeral session has no cookies, credentials or disk cache. Local HTTP tests verify a 1920×1080 image becomes a 160-pixel preview and oversized/non-HTTP inputs are rejected. This does not replace whole-app performance measurement.
- Synthetic public Instagram product/engine schemas verify mixed child identity, order, image originals, declared count and rejection of unavailable video posters; structured gallery errors reject partial lists. Canonicalization removes Instagram slide/tracking parameters, YouTube offsets/playlist context and social sharing parameters while preserving essential resource query parameters. A synthetic ABC News page verifies the declared featured video is selected instead of related media.
- Engine-ranked audio selection preserves original language and codec-quality order, including unknown-codec X HLS audio. Raw ADTS AAC uses a bounded full sequential packet timeline rather than bitrate-estimated duration or inaccurate random-seek timestamps. A generated variable-complexity AAC case validates its duration and M4A export; discontinuous packet timelines are rejected. Global duration tolerance is unchanged.
- Native original-image transfer is byte/checksum verified through loopback HTTP. Cancellation of a stalled image response completes within two seconds and leaves no staging image; cookie/credential storage is disabled.

## Actual native desktop cases

The Developer ID-signed universal app was launched and operated through its native interface. A generated local VP9/Opus clip was inspected, added to the queue and exported to a folder selected with NSOpenPanel. Queue displayed **Completed, 1 of 1 saved**. Independent ffprobe found **H.264/AAC, 320×180, 2.000 seconds** in the actual destination file. Test history was cleared and the default folder restored to Downloads.

During an intentionally slow local HTTP inspection, actual Quit showed **Keep App Open / Cancel and Quit**. Before confirmation there was one app and one owned engine process; after confirmation both recorded PIDs were gone. The local HTTP test server was separate from app ownership and was then stopped. Window-close lifecycle is implemented but not yet a full manual acceptance case.

A validated authorized portrait export was opened in QuickTime Player. It showed correct portrait orientation, active playback with advancing elapsed time (00:21 then 00:27), an audible-track selector and 01:48 duration; pause was confirmed. Frame-accurate seeking, listening/subjective color judgment, Final Cut Pro and DaVinci Resolve were **not** verified. Do not market editor compatibility beyond this evidence.

App-only Debug idle RSS after launch was **99,424 KiB (~97.1 MiB)** in one process snapshot; no owned engines were running then. This is one measurement, not a performance acceptance pass, and it does not include child-process memory during jobs. Release/active/thumbnail memory and CPU still need measurement. No idle polling task or continuously active engine is designed into the queue.

The updated public-only native interface inspected an owner-supplied mixed Instagram link with `img_index=2`, displayed ordered **Image / Video** children, disabled its photo in Audio Only, and saved both children in Video mode to a folder chosen with NSOpenPanel: **Completed, 2 of 2 saved**. The rebuilt Developer ID-signed app independently inspected the supplied YouTube Short and exported Audio Only: **Completed, 1 of 1 saved**, independently probed **AAC-LC, 48 kHz, 93.309396 seconds, no video stream**. Test history was cleared without deleting exports; Video and Downloads defaults were restored. Quit exited the recorded signed-app PID; there were no active engines before Quit.

## Authorized public live cases

The owner supplied **eight authorized public URLs** in `REAL_LINK_SAMPLES.txt` and explicitly excluded browser/cookie access. That local file is ignored by source control; no supplied account identity, post IDs, URLs or media are embedded in code, fixtures or documentation. Private evidence is retained outside the repository at `/tmp/md-public-samples-20261006`.

**Final Video corpus: 8/8 jobs completed, 17/17 selected files saved and validated** (`video-verified/results.json`, `jobs.json` and `video-verified.log`; 117.219 seconds). This uses the actual persistent QueueCoordinator, reinspection, acquisition, probing, conversion planning, full decode validation, destination finalization and checksum verification. Retained sources were independently probed:

- Sample 1, Instagram mixed album: one original **1080×1350 JPEG**, then **720×900 VP9/AAC → H.264/AAC MP4**, 52.567 seconds. Both children saved in original order despite a slide-specific input URL.
- Sample 2, Instagram Reel: **1080×1920 VP9/AAC → H.264/AAC MP4**, 87.233 seconds.
- Sample 3, Instagram photo album: **nine original 1080×1350 JPEGs**, with ordered `01`–`09` filename suffixes and matching source/export bytes. No video posters or missing members were substituted.
- Sample 4, ordinary YouTube video: engine-ranked **1920×1080, 60 fps H.264 + separate Opus → H.264/AAC MP4**, 270.805 seconds. Compliant video is copied; audio is encoded.
- Sample 5, YouTube Short: **1080×1920 VP9 + separate Opus → H.264/AAC MP4**, 93.309 seconds. Acquisition is not restricted to H.264 or inferior HLS audio.
- Sample 6, ABC News article: its declared featured video only, **1280×720 H.264/AAC → H.264/AAC MP4**, 166.967 seconds. Related page media and images are not selected. An optional upstream F4M request returned HTTP 400; usable HLS acquisition and complete validation succeeded.
- Sample 7, X video post with sharing parameters: **1920×1080 H.264/AAC → H.264/AAC MP4**, 41.935 seconds. HLS audio with missing codec metadata is correctly acquired and validated as audible media.
- Sample 8, TikTok video: **1080×1920 HEVC/AAC → H.264/AAC MP4**, 71.509 seconds.

**Audio Only corpus: 7/7 eligible jobs completed, seven validated AAC M4A files** (`audio-final/results.json`, `jobs.json`, `audio-final.log`; 56.708 seconds). All eight links were inspected; the nine-photo album correctly returned **No audio**, and the mixed album exported only its video child's audio. Every export has AAC and no video stream. The suite asserts no owned runner process remains after shutdown.

gallery-dl's installed public Instagram endpoint declined these posts with a structured login-redirect error. The new fallback uses documented yt-dlp JSON/page capture and the authoritative public `if_not_gated_logged_out` product schema, checking parent/child identities, explicit media types and complete ordered membership. It neither authenticates nor bypasses a logged-in gate. Earlier tests using an old gallery GraphQL option did not prove a separate API mode: that option is ineffective in the installed version. The former mixed-album blocker is now resolved through the public adapter.

Failures observed and addressed during this corpus: unsupported new ABC article domain; Instagram photo/mixed metadata omitted from ordinary video normalization; X audio codec absent from metadata; long captions clipping ordered filename suffixes; engine-ranked audio incorrectly overridden by unknown preference values; raw AAC duration estimated inaccurately from bitrate/random seeks. Duration validation tolerance was not loosened. One replay saw an Instagram network timeout and another saw a mid-download YouTube HTTP 403. The subsequent complete Video rerun passed; bounded same-format retry is independently verified with a real local HTTP 403 fixture. Nonzero exits, unavailable fragments and missing children cannot be marked complete. Public services can still rate-limit or restrict other requests.

Reproduce only with owner-authorized links: `scripts/test-public-samples.sh video /absolute/private/video-folder` and then the same command with `audio` and a separate evidence folder. An optional third argument selects another authorized link file. Default automated CI never runs these sites. The final modes above were explicit; an earlier replay directory misleadingly named `audio` actually recorded Video mode and is **not** audio evidence.

An earlier separately authorized Instagram single-video test also passed **1080×1920 H.264/AAC** with 6,497 preserved video packets and presentation endpoint 108.460 → 108.461833 seconds. Initial sandbox DNS failures were environment failures, not site-support results. Remaining live release corpus includes 4K AV1/VP9, a second news site and X multi-video posts; the supplied videos reach 1080p. No unprovided media was substituted.

## Direct artifact evidence

Product: **Grab It**; release target: **GrabIt**; bundle identifier: `us.flymedia.GrabIt`. Universal **x86_64 + arm64**, minimum binary OS **15.0**. No external engines are bundled. Renamed public-only ZIP (`build/direct/Grab It.zip`) is approximately **1.2 MB**, app bundle approximately **4.3 MB**.

`security find-identity -v -p codesigning` verified **Developer ID Application: Fly Media LLC (BJZSH247Q9)**, fingerprint **120D2200993750D65F7CC0BC117EDE47DEA94AEC**. The initial sandboxed identity check hid the keychain identities; the authorized host check found the correct identity. Explicit signing uses hardened runtime and secure timestamp. `codesign --verify --deep --strict` passed and designated requirements were satisfied. The renamed Grab It artifact was rebuilt and Developer ID signature-verified after the naming change. Final ZIP checksum is in `build/direct/SHA256SUMS`.

**Notarization/stapling outstanding:** no authorized notarytool keychain profile was supplied. No public GitHub artifact was uploaded. The signed build is for review; full v1 acceptance and App Store feasibility are not claimed. See `IMPLEMENTATION_STATUS.md` and `DISTRIBUTION.md` for the remaining gates.
