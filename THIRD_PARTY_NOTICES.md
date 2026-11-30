# Third-Party Notices

## Original code

Original Swift source code and the small C process-group bridge (`Packages/DownloaderCore/Sources/ProcessBridge`) are copyright © 2026 Fly Media LLC and licensed under the [GNU General Public License v3](LICENSE) or later. Fly Media LLC retains sole copyright for dual distribution on the Mac App Store (and potentially iOS). Apple frameworks and the Swift runtime are provided by macOS and the Xcode toolchain under Apple's and the Swift project's terms.

No third-party Swift packages or external media runtimes are bundled in the open-source GitHub edition.

## Bundled assets

- **Platform icons (`App/Assets.xcassets/platform-*.imageset`):** The YouTube, TikTok, Instagram, X, Vimeo, Facebook, Twitch, and Reddit SVG marks are from [Simple Icons 13.21.0](https://github.com/simple-icons/simple-icons/tree/13.21.0/icons), dedicated to the public domain under [CC0 1.0](docs/licenses/simple-icons-CC0.txt). They are used solely to identify source platforms. All brand names and trademarks belong to their respective owners; no affiliation or endorsement is implied.

## External tools used by the GitHub edition (not bundled)

The open-source GitHub edition invokes user-installed Homebrew tools on the host Mac rather than redistributing them inside the app bundle. Observed local tool versions (most recently verified 30 November 2026 on macOS / Apple Silicon):

- **yt-dlp** (tested with `2026.08.19` and `2026.10.26`): source-package metadata declares **Unlicense** (standalone precompiled upstream binaries can include additional third-party components under GPLv3+ and other licenses; see [yt-dlp license](https://github.com/yt-dlp/yt-dlp#license) and [THIRD_PARTY_LICENSES.txt](https://github.com/yt-dlp/yt-dlp/blob/master/THIRD_PARTY_LICENSES.txt)).
- **yt-dlp-ejs** (`0.8.0`): package `License-Expression` is **Unlicense AND MIT AND ISC**.
- **gallery-dl** (tested with `1.32.15` and `1.32.20`): **GPL-2.0-only** ([upstream LICENSE](https://github.com/mikf/gallery-dl/blob/master/LICENSE)).
- **FFmpeg & ffprobe** (`9.0.2`, Homebrew build): the default Homebrew build reports **GPL version 3 or later** (built with `--enable-gpl --enable-version3 --enable-libx264 --enable-libmp3lame`, etc.). FFmpeg license obligations depend on compile flags and linked libraries — see [FFmpeg legal guidance](https://ffmpeg.org/legal.html).
- **Deno** (tested with `2.9.7` and `2.9.8`): **MIT** ([upstream LICENSE](https://github.com/denoland/deno/blob/main/LICENSE.md)); embedded components (including V8) carry their own notices.
- **Homebrew** (tested with `7.0.7` and `7.0.14`): **BSD-2-Clause** ([upstream LICENSE](https://github.com/Homebrew/brew/blob/master/LICENSE.txt)).

## Note for future bundled / App Store editions

Transitive libraries installed by Homebrew (Python, OpenSSL, codec libraries, etc.) are **not** bundled in the GitHub release and have **not** yet been cleared for redistribution. Before shipping any self-contained Mac App Store or iOS edition, every bundled binary and library must undergo a complete license inventory, linkage audit, and legal review — see [`docs/DISTRIBUTION.md`](docs/DISTRIBUTION.md).
