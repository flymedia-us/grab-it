# Privacy Policy — Grab It

> Note: When Grab It launches on the Mac App Store (or iOS), a hosted canonical privacy policy will be published at `https://apps.flymedia.us/grab-it/privacy/` and linked from App Store Connect. Until then, this document summarizes Grab It's privacy practices for users and contributors.

## Summary

Grab It is a local, public-media downloader for macOS.

- **No accounts or logins:** Grab It never asks you to sign in and has no cloud backend or subscription service.
- **No browser cookies or sessions:** Grab It does not read browser cookie databases, import cookie files, or access Keychain credentials. It downloads public media only.
- **No analytics or tracking:** Grab It contains no telemetry, crash-reporting SDKs, advertising SDKs, or usage tracking.
- **Direct network requests only:** Grab It contacts only the public media URLs you submit (and their media/thumbnail hosts), using ephemeral `URLSession` configurations with cookie storage, credential storage, and disk caching disabled. External tools (`yt-dlp`, `gallery-dl`) are launched with ambient configs, plugin directories, and remote components disabled.
- **Local storage only:** Preferences are stored locally in macOS `UserDefaults`. Queue history stays on your Mac in `~/Library/Application Support/Grab It/jobs.json` (or the legacy support folder for upgraded development installs) with `0600` file permissions and can be cleared anytime from **Queue → Clear Finished** or **Settings → Advanced**.
- **Privacy-safe diagnostics:** **Settings → Advanced → Export Diagnostics** generates an allowlisted JSON file containing only numeric tool versions, capability flags (`ejsVerified`, hardware/software H.264, HDR filter availability), and aggregate queue stage counts. Media links, titles, file paths, and engine logs are never included.
