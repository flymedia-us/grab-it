# Security Policy

## Supported versions

Security fixes are provided for the latest published Grab It release.

| Version | Supported |
| --- | --- |
| Latest published release (`0.2.x` / `1.x`) | Yes |
| Earlier versions | No |

## Security boundaries

Grab It launches external media tools (`yt-dlp`, `ffmpeg`, `ffprobe`, `gallery-dl`, `deno`) via absolute executable paths and argument arrays (`posix_spawn`) with no shell interpolation, ignores ambient extractor configs, disables remote components and executable plugin discovery, validates workspace path containment against symlink escapes, and enforces public-only access without reading browser cookies or credentials.

Security reports involving command/argument injection, path traversal or symlink escape, URL validation bypasses, unsafe process/file handling, or credential/privacy leaks in diagnostics are especially important.

## Reporting a vulnerability

Please do not disclose security vulnerabilities in a public GitHub issue.

Use **Security → Report a vulnerability** on this repository to open a private report visible only to the reporter and maintainers. Please include:

- A description of the issue and its potential impact
- Reproduction steps or a proof of concept (using synthetic/non-sensitive inputs where possible)
- The affected Grab It version, macOS version, and relevant external tool versions
- Any suggested mitigation

You can expect an initial acknowledgment within seven days. Confirmed issues will be evaluated, fixed, and coordinated with a release when appropriate.

Ordinary bugs and feature requests belong in GitHub Issues — see [`CONTRIBUTING.md`](CONTRIBUTING.md).
