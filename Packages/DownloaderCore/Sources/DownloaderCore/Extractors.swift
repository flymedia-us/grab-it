import Foundation
public protocol MediaExtracting: Sendable { func inspect(_ url: URL, tools: ToolchainSnapshot, authentication: AuthReference) async throws -> MediaCollection }
public enum EngineOptions {
    public static func yt(_ tools: ToolchainSnapshot, _ auth: AuthReference) -> [String] {
        var options = ["--ignore-config", "--no-plugin-dirs", "--no-remote-components", "--no-playlist", "--no-cache-dir", "--no-update", "--color", "never", "--socket-timeout", "20", "--retries", "2", "--fragment-retries", "2", "--abort-on-unavailable-fragments", "--extractor-retries", "1", "--no-js-runtimes"]
        if let deno = tools.tools[.deno] { options += ["--js-runtimes", "deno:\(deno.path.path)"] }
        if let ff = tools.tools[.ffmpeg] { options += ["--ffmpeg-location", ff.path.deletingLastPathComponent().path] }
        return options
    }
}
public struct YtDlpAdapter: MediaExtracting {
    public let runner: any ProcessRunning
    public init(runner: any ProcessRunning) { self.runner = runner }
    public func inspect(_ url: URL, tools: ToolchainSnapshot, authentication: AuthReference = .none) async throws -> MediaCollection {
        let url = try SourceURL.validated(url.absoluteString)
        try PublicAccess.require(authentication)
        if (url.host?.contains("youtube.com") == true || url.host == "youtu.be") && (!tools.ejsVerified || tools.tools[.deno] == nil) { throw AppFailure.missingTool("current yt-dlp EJS + Deno for YouTube") }
        let r = try YtDlpAdapter.checked(try await runner.run(.init(try tools.require(.ytDlp), EngineOptions.yt(tools, .none) + ["--dump-single-json", "--skip-download", "--", url.absoluteString], environment: tools.environment, timeout: 120), output: nil))
        return try Self.normalize(r.stdout, source: url)
    }
    public static func suggestsToolUpdate(_ text: String) -> Bool {
        let lower = text.lowercased()
        let markers = [
            "[youtube] [jsc] error solving",
            "n challenge solving failed",
            "sig challenge solving failed",
            "challenge solver script distribution",
            "installed yt-dlp may be outdated"
        ]
        return markers.contains { lower.contains($0) }
    }
    public static func checked(_ result: ProcessResult) throws -> ProcessResult {
        guard result.status == 0 else {
            let details = Diagnostics.redact(String(decoding: result.stderr.suffix(4096), as: UTF8.self))
            if suggestsToolUpdate(details) {
                throw AppFailure.outdatedTool("YouTube's playback challenge failed — your installed yt-dlp may be outdated. Update tools in Settings → Tools, then retry.\n\n\(details)")
            }
            throw AppFailure.process(details)
        }
        guard !result.truncated else { throw AppFailure.oversized }
        return result
    }
    public static func normalize(_ data: Data, source: URL) throws -> MediaCollection {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw AppFailure.validation("Invalid video metadata.") }
        if root["is_live"] as? Bool == true { throw AppFailure.unsupported("Ongoing live streams are not supported.") }
        if root["has_drm"] as? Bool == true { throw AppFailure.unsupported("DRM protected media cannot be downloaded.") }
        var entries = (root["entries"] as? [[String: Any]]) ?? [root]
        if entries.count > 1 && !SourceURL.instagram(source) && !["x.com", "twitter.com", "www.twitter.com", "www.x.com"].contains(source.host?.lowercased() ?? "") {
            entries = Array(entries.prefix(1))
        }
        guard !entries.isEmpty, entries.count <= 100 else { throw AppFailure.unsupported("No downloadable media found on this page, or collection exceeds the 100 item limit.") }
        let postID = root["id"] as? String ?? source.lastPathComponent
        var items: [MediaItem] = []
        for (offset, entry) in entries.enumerated() {
            if entry["is_live"] as? Bool == true || entry["has_drm"] as? Bool == true { throw AppFailure.unsupported("This collection contains live or DRM protected media.") }
            let formats = entry["formats"] as? [[String: Any]] ?? [entry]
            let variants = formats.compactMap { f -> MediaVariant? in
                guard let id = f["format_id"] as? String, !(f["has_drm"] as? Bool ?? false) else { return nil }
                return MediaVariant(id: id, width: f["width"] as? Int, height: f["height"] as? Int, videoCodec: f["vcodec"] as? String, audioCodec: f["acodec"] as? String, fps: (f["fps"] as? NSNumber)?.doubleValue, bitrate: (f["tbr"] as? NSNumber)?.doubleValue, language: f["language"] as? String, preference: (f["language_preference"] as? NSNumber)?.doubleValue, estimatedBytes: (f["filesize"] as? NSNumber)?.int64Value ?? (f["filesize_approx"] as? NSNumber)?.int64Value)
            }
            let id = entry["id"] as? String ?? "\(postID)-\(offset + 1)"
            let itemURL = (entry["webpage_url"] as? String).flatMap(URL.init(string:)) ?? source
            items.append(MediaItem(id: id, index: offset + 1, kind: variants.contains(where: \.hasVideo) ? .video : variants.contains(where: \.hasAudio) && variants.allSatisfy { $0.videoCodec == "none" } ? .audio : .unknown, title: entry["title"] as? String ?? "Media", sourceURL: itemURL, thumbnail: (entry["thumbnail"] as? String).flatMap(URL.init(string:)), duration: (entry["duration"] as? NSNumber)?.doubleValue, variants: variants, hasAudio: variants.contains(where: \.hasAudio) ? true : variants.allSatisfy { $0.audioCodec != nil } ? false : nil))
        }
        guard Set(items.map(\.id)).count == items.count else { throw AppFailure.validation("Extractor returned duplicate item identities.") }
        return MediaCollection(sourceURL: source, id: postID, title: root["title"] as? String ?? items.first!.title, site: root["extractor_key"] as? String ?? source.host ?? "Web", items: items, completenessVerified: !SourceURL.instagram(source) || root["entries"] == nil)
    }
}
/// Parser contract: gallery-dl DataJob messages [2, metadata] and [3, URL, metadata].
public struct GalleryDlAdapter: MediaExtracting {
    public let runner: any ProcessRunning
    public init(runner: any ProcessRunning) { self.runner = runner }
    public func inspect(_ url: URL, tools: ToolchainSnapshot, authentication: AuthReference = .none) async throws -> MediaCollection {
        let url = try SourceURL.validated(url.absoluteString)
        try PublicAccess.require(authentication)
        let r = try await runner.run(.init(try tools.require(.galleryDl), ["--config-ignore", "--no-input", "--no-colors", "--no-postprocessors", "--cache-file", ":memory:", "-o", "extractor.instagram.videos=true", "--retries", "2", "--dump-json", "--", url.absoluteString], environment: tools.environment, timeout: 120), output: nil).checked()
        return try Self.normalize(r.stdout, source: url)
    }
    public static func normalize(_ data: Data, source: URL) throws -> MediaCollection {
        guard let messages = try JSONSerialization.jsonObject(with: data) as? [[Any]] else { throw AppFailure.validation("Invalid gallery metadata.") }
        var post: [String: Any] = [:], items: [MediaItem] = [], seen: Set<String> = []
        var declared: Int?
        for message in messages {
            guard let code = message.first as? Int else { continue }
            if code == -1 { throw AppFailure.unsupported("Instagram's public gallery endpoint declined extraction. No partial media list will be accepted.") }
            if code == 2, message.count >= 2, let meta = message.last as? [String: Any] { post = meta; declared = meta["count"] as? Int }
            if code == 6 { throw AppFailure.unsupported("Instagram returned unresolved children. Update tools; completeness cannot be verified.") }
            guard code == 3, message.count >= 3, let raw = message[1] as? String, let meta = message[2] as? [String: Any] else { continue }
            let url: URL
            if raw.hasPrefix("ytdl:"), let parsed = URL(string: raw) { url = parsed } else { url = try SourceURL.validated(raw) }
            let postID = String(describing: meta["post_id"] ?? post["post_id"] ?? meta["shortcode"] ?? source.lastPathComponent)
            guard let index = meta["num"] as? Int, index > 0 else { throw AppFailure.validation("Instagram item order is missing; refusing to guess.") }
            let ext = (meta["extension"] as? String ?? url.pathExtension).lowercased()
            let kind: MediaKind
            if ["jpg", "jpeg", "png", "webp", "heic", "avif", "gif"].contains(ext) { kind = .image }
            else if ["mp4", "webm", "mov", "mkv"].contains(ext) { kind = .video }
            else { throw AppFailure.unsupported("Instagram returned an unsupported media type: \(ext).") }
            let id = "\(postID):\(index)"
            guard seen.insert(id).inserted else { continue }
            if let count = meta["count"] as? Int { declared = max(declared ?? 0, count) }
            items.append(MediaItem(id: id, index: index, kind: kind, title: post["description"] as? String ?? "Instagram post", sourceURL: url, thumbnail: kind == .image ? url : nil, hasAudio: kind == .image ? false : nil))
        }
        items.sort { $0.index < $1.index }
        guard !items.isEmpty else { throw AppFailure.unsupported("Instagram did not return a public media list.") }
        let verified = declared == items.count && items.map(\.index) == Array(1...items.count)
        return MediaCollection(sourceURL: source, id: items[0].id.components(separatedBy: ":")[0], title: post["description"] as? String ?? "Instagram post", site: "Instagram", items: items, completenessVerified: verified, engine: .galleryDl)
    }
}
public struct InstagramAdapter: MediaExtracting {
    public let gallery: GalleryDlAdapter
    public let video: YtDlpAdapter
    public init(runner: any ProcessRunning) { gallery = GalleryDlAdapter(runner: runner); video = YtDlpAdapter(runner: runner) }
    public func inspect(_ url: URL, tools: ToolchainSnapshot, authentication: AuthReference) async throws -> MediaCollection {
        try PublicAccess.require(authentication)
        do {
            let collection = try await gallery.inspect(url, tools: tools, authentication: authentication)
            guard collection.completenessVerified else { throw AppFailure.validation("Public gallery album membership is incomplete.") }
            return collection
        }
        catch is CancellationError { throw CancellationError() }
        catch {
            let galleryError = error
            do {
                return try await InstagramPublicAdapter(runner: video.runner).inspect(url, tools: tools, authentication: .none)
            } catch is CancellationError { throw CancellationError() }
            catch { throw AppFailure.unsupported("Instagram did not expose complete public media. Retry later or update tools. " + Diagnostics.redact(galleryError.localizedDescription) + " " + Diagnostics.redact(error.localizedDescription)) }
        }
    }
}
public struct ExtractorRouter: MediaExtracting {
    public let runner: any ProcessRunning
    public init(runner: any ProcessRunning) { self.runner = runner }
    public func inspect(_ url: URL, tools: ToolchainSnapshot, authentication: AuthReference) async throws -> MediaCollection {
        let url = try SourceURL.validated(url.absoluteString)
        try PublicAccess.require(authentication)
        if SourceURL.instagram(url) { return try await InstagramAdapter(runner: runner).inspect(url, tools: tools, authentication: authentication) }
        if NewsPageAdapter.supports(url) { return try await NewsPageAdapter(runner: runner).inspect(url, tools: tools, authentication: .none) }
        return try await YtDlpAdapter(runner: runner).inspect(url, tools: tools, authentication: authentication)
    }
}
