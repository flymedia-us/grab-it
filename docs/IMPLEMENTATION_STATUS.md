# Staged implementation status — 6 October 2026

## Stage 1: foundation and risk spikes

Implemented: independent Swift 6 core package; small Darwin `posix_spawn` bridge behind `ProcessRunning`; absolute argument-array launches; process groups; concurrent bounded stdout/stderr drainage; arbitrary chunk framing; timeout/cancellation/escalation; deterministic Homebrew/custom discovery; stable paths/ownership; encoder/filter/EJS probes; versioned JSON adapters and typed source/output plans.

Evidence: real local yt-dlp separately downloads best VP9 video plus Opus audio and merges them, followed by H.264/AAC conversion, complete decode and destination save. AV1 is separately tested with real FFmpeg. No source-quality filter restricts acquisition to H.264. Gallery schema fixtures preserve ordered images/video and refuse incomplete membership. Parent/child cancellation and runner-wide shutdown leave no tested owned processes. No login shell is used. Actual Finder-style GUI launch shows absolute Homebrew paths, EJS verified and a successful hardware H.264 probe.

An additional real local yt-dlp/FFmpeg merge test proves both task cancellation and runner-wide shutdown during a rate-limited merge; both owned PIDs disappear.

Evidence now also includes the owner's public mixed Instagram album and 1080p VP9 YouTube Short. Open: live 4K AV1/VP9 YouTube acquisition; the provided corpus tops out at 1080p.

## Stages 2–3: usable slice and queue

Implemented: SwiftUI window/Settings; URL paste/Return/text drop and up to 20 pending batch inspections; Video/Audio Only; metadata-derived caps; Compatible/Original; destination folder panel/defaults; selectable ordered children; image type validation; one active item pipeline; stage-scoped machine progress with structured source-merge hooks; immutable settings; tool snapshot per job; private staging; checksum-verified destination copy, fsync and exclusive same-volume rename; actual-output manifests and staging receipts; bounded persistent queue; partial results; retry failed children; interrupted recovery; retained-source conversion retry; Finder reveal; history clearing without export deletion; separate staging cleanup.

Evidence: mixed local collection saves photos 1/3 when child 2's destination write fails, exposes partial completion, and retry converts the retained source without duplicate photos. Collision and unavailable-folder tests pass. Own URLs/CDN metadata are never fixtures. The owner-supplied real-link corpus exercises the actual queue, complete decode validation and checksum-verified saving in both modes; see `ENGINE_COMPATIBILITY.md` for results. Native UI inspection of a slide-specific mixed album showed both children and saved both to the selected folder.

Separate batch inspection failure rows provide retry/dismiss/settings actions. Advanced Settings exports an allowlisted, privacy-tested diagnostic JSON report without media identifiers or free-form engine text. Raw queue errors are collapsed behind details.

Preview downloads are limited to two requests, 4 MB input and 160-pixel decoding, with a bounded 64-entry/4 MB cache. A real local HTTP test verifies downsampling and oversized-response rejection.

Public Instagram fallback now combines authoritative public product metadata with yt-dlp child formats, verifying every child identity/type before exposing the whole album. ABC News article inspection selects its declared featured video; generic web metadata uses one primary entry. Image transfer uses native ephemeral HTTP with explicit cancellation. Long titles preserve ordered filename suffixes.

Open: a second news-site acceptance case, live X multi-video posts, performance tuning/measurement and optional completion notifications. Successful supplied links establish item-level support, not every URL on each platform.

## Stage 4: hard cases

Implemented/tested locally: full-stream bounded packet timing for VFR and raw AAC; explicit nominal-rate CFR conversion; decoded flash/tone synchronization; portrait short-edge caps with no stretching/upscaling; silent video; H.264/Opus video-copy/audio-encode; H.264/AAC copy plan; HDR/PQ/HLG capability gates and actual zscale/tonemap plan; Dolby Vision rejection; preserved source on validation/conversion failure; future database version rejection; shutdown/quit implementation.

The owner's latest public-only instruction supersedes the specification's opt-in authentication requirement. Browser/cookie-import implementation and controls were removed. Passive legacy references still decode for history but are rejected before file access or engine launch. No browser cookies, imported sessions or Keychain access were used for live media tests.

Open: installed FFmpeg lacks zscale, so real HDR→SDR cannot be accepted here; HDR color comparison, rotation metadata corpus, missing hardware encoder failure injection, external-drive removal, OS-enforced full disk/permission errors. Generic yt-dlp failures expose redacted diagnostics with retry/tools actions; complete stable fine-grained error taxonomy remains work.

## Stage 5: direct release

The universal local artifact is explicitly Developer ID signed and signature-verified; see release evidence in `ENGINE_COMPATIBILITY.md`. Local fixture CI is checked in, not claimed to have run on GitHub. Own code has MIT; exact observed external-tool licenses are separate. No external engines are bundled. No public repository/release has been published. Notarization requires an authorized notarytool profile; none was supplied.

Open: minimum-OS and Intel runtime checks, remaining expanded release corpus, editor compatibility beyond recorded tests, full accessibility/keyboard pass, repeated performance measurements, notarization/stapling and public publication. Not v1 accepted.

## Stage 6: Store feasibility

Separate sandbox, bundled-runtime, licensing and source-authorization gates are documented in `DISTRIBUTION.md`. No sandboxed stack spike has been completed and no Store target is offered. The direct build's full source scope has not been silently narrowed to gain Store approval.

## Recovery boundary

Per-child destination receipts and persisted manifests reduce duplicate work after interruption. A crash between the final destination rename and the receipt write still needs a fault-injection reconciliation design before promising exactly-once publication. Full-stream validation intentionally decodes media and demuxes packet timings; app-only memory is not total pipeline cost. HDR and unknown protected/unsupported sources fail explicitly instead of producing a misleading compatible file.
