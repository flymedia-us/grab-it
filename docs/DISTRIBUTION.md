# Distribution gates

## Direct GitHub edition

Original app code is MIT. **Grab It** uses the `GrabIt` target and bundle identifier `us.flymedia.GrabIt`. The app is native SwiftUI with macOS 15 deployment target and arm64/x86_64 build architectures. External runtime availability on Intel is independent of the app binary's architecture.

Use `scripts/release-direct.sh`. It runs `security find-identity -v -p codesigning`, requires fingerprint `120D2200993750D65F7CC0BC117EDE47DEA94AEC` (Developer ID Application: Fly Media LLC, BJZSH247Q9), builds without automatic/ad-hoc signing and signs explicitly with hardened runtime and a secure timestamp. No blanket `--deep` signing. `--deep` is used only for verification. This bundle has no nested media runtimes; future additions must be signed from the inside out. Never substitute Apple Development for a Developer ID release.

Set `NOTARY_PROFILE` only to an owner-authorized existing notarytool keychain profile. The script submits the ZIP, staples/validates the app, assesses Gatekeeper and rebuilds the distributed ZIP when that profile is supplied. Otherwise it reports notarization outstanding. No credentials or guessed keychain profiles are checked into the project.

A local signed ZIP is produced for review. No GitHub repository, public release or upload has been created. Publication also needs the remaining acceptance cases in `IMPLEMENTATION_STATUS.md`. Do not market untested source categories as confirmed working.

## Paid App Store edition: goal, not shippable

There is no Store target or bundled runtime in this implementation. Three separate gates remain open:

1. **Sandbox/runtime feasibility:** build a separate provider/configuration; sign reviewed bundled extractor, JS, Python and FFmpeg runtimes with sandbox inheritance; use container staging and UI-held security-scoped folder access for app-owned copy/validation/finalization. Prove the engine's imports, certificates, temporary files and IPC under the sandbox. Homebrew discovery/installation/update code must be excluded from the Store binary, not merely hidden in its views. The current direct build is deliberately unsandboxed.
2. **Licensing:** inventory all bundled runtime components and linkage, and resolve GPL, source/notice and Store-distribution terms. The current external-tool notices are not clearance to redistribute the stack.
3. **Media-source authorization/review:** disclose the complete intended YouTube/web/X/TikTok/Instagram support and obtain the necessary authorization/review guidance. A user ownership checkbox is not platform authorization. Do not hide or remotely enable capabilities after review.

The applicable [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) include §§2.4.5, 2.5.2 and 5.2.3, rechecked during implementation on 6 October 2026. Technical execution, component rights and source approval are separate questions. This build does not prove any of them. The free full direct app should continue independently; if identical Store functionality cannot be approved, report it and obtain an owner decision before making a transparently limited Store edition.

## Release checklist still open

Notarization/stapling; macOS 15 runtime testing; Intel hardware/tool testing; remaining expanded release corpus (4K and a second news site); HDR visual comparison on a capable FFmpeg; external-volume removal and true cross-volume/disk-full tests; editor imports and scrubbing; final accessibility/performance pass; GitHub publication. The owner's eight supplied public links are tracked separately in the compatibility record. Check those records for completed evidence rather than assuming this checklist has passed.
