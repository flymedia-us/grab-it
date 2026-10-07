# Dependency licensing record

Original Swift and the small original C process-group bridge: MIT, copyright 2026 Fly Media LLC. The Apple frameworks and Swift runtime come from the platform/toolchain, under Apple's and the Swift project's applicable terms. No third-party source package or external media runtime is redistributed in the direct app bundle. Reference-only use of Downer did not reuse its code or branding.

The bundled YouTube, TikTok, Instagram, X, Vimeo, Facebook, Twitch and Reddit SVG marks come from [Simple Icons 13.21.0](https://github.com/simple-icons/simple-icons/tree/13.21.0/icons), dedicated under [CC0 1.0](docs/licenses/simple-icons-CC0.txt). They identify the source platform. Brand names and trademarks belong to their respective owners; no affiliation or endorsement is implied.

Observed external runtime stack on 6 October 2026:

- **yt-dlp 2026.08.19**, Homebrew revision `_2`: installed source-package metadata declares **Unlicense**. This is not a claim about every upstream precompiled executable: upstream standalone distributions incorporate components with their own notices and some artifacts are GPLv3+. See the [upstream license section](https://github.com/yt-dlp/yt-dlp#license) and [third-party licenses](https://github.com/yt-dlp/yt-dlp/blob/master/THIRD_PARTY_LICENSES.txt).
- **yt-dlp-ejs 0.8.0**: installed package `License-Expression` is **Unlicense AND MIT AND ISC**. The installed package and its component notice files govern; it must not be described as simply MIT.
- **gallery-dl 1.32.15**: installed metadata declares **GPL-2.0-only**. [Exact upstream license](https://github.com/mikf/gallery-dl/blob/v1.32.15/LICENSE).
- **FFmpeg and ffprobe 9.0.2**: this specific Homebrew build's `ffmpeg -L` reports **GPL version 3 or later**. It includes `--enable-gpl --enable-version3 --enable-libx264 --enable-libx265 --enable-libsvtav1 --enable-libvpx --enable-libopus --enable-openssl`, among other flags. FFmpeg is not universally GPL or universally LGPL: build options and linked libraries determine the obligations. [FFmpeg legal guidance](https://ffmpeg.org/legal.html).
- **Deno 2.9.7**: [MIT](https://github.com/denoland/deno/blob/v2.9.7/LICENSE.md); its V8 and other embedded components have separate notices. Any future bundled runtime requires the complete [Deno third-party notice audit](https://github.com/denoland/deno/blob/main/third_party/README.md).
- **Homebrew 7.0.7**: [BSD-2-Clause](https://github.com/Homebrew/brew/blob/master/LICENSE.txt). Homebrew is an external package manager, not bundled app code.

Version and build evidence is recorded in `docs/ENGINE_COMPATIBILITY.md`. Python and the cryptography, OpenSSL, codec, image and other Homebrew transitive libraries remain in the external installations. Their exact full dependency graph has **not** been cleared for redistribution. Before any bundled/Store build, inventory every binary and shared library, collect exact license texts, record linkage/build flags, supply corresponding source or other required materials, assess GPL compatibility with the intended distribution terms, and obtain a licensing decision. External-process invocation alone does not settle distribution obligations.

The direct ZIP was intentionally built without yt-dlp, gallery-dl, FFmpeg, Deno, Python or their data/licenses inside the bundle. Do not reuse this notice file as a declaration that a future bundled edition is licensed for shipment.
