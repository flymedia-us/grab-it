import Foundation

/// Versioned public GraphQL product schema + documented yt-dlp JSON/page outputs.
/// Images require an explicit media_type=1; an unavailable video is never saved as its poster.
public struct InstagramPublicAdapter: MediaExtracting {
    public let runner: any ProcessRunning
    public init(runner: any ProcessRunning) { self.runner = runner }
    public func inspect(_ url: URL, tools: ToolchainSnapshot, authentication: AuthReference = .none) async throws -> MediaCollection {
        let url = try SourceURL.validated(url.absoluteString)
        try PublicAccess.require(authentication)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("md-public-inspect-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let result = try await runner.run(.init(try tools.require(.ytDlp), EngineOptions.yt(tools, .none) + ["--ignore-no-formats-error", "--write-pages", "--dump-single-json", "--skip-download", "--", url.absoluteString], environment: tools.environment, directory: directory, timeout: 120), output: nil).checked()
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey]).filter { $0.pathExtension == "dump" }
        guard files.count <= 16 else { throw AppFailure.oversized }
        var products: [Data] = [], total = 0
        for file in files {
            let file = try Workspace.contained(file, in: directory)
            let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            total += size
            guard size <= 8 * 1024 * 1024, total <= 16 * 1024 * 1024 else { throw AppFailure.oversized }
            let bytes = try Data(contentsOf: file)
            guard let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let data = root["data"] as? [String: Any], let media = data["xig_polaris_media"] as? [String: Any],
                  let product = media["if_not_gated_logged_out"] as? [String: Any] else { continue }
            products.append(try JSONSerialization.data(withJSONObject: product))
        }
        guard products.count == 1 else { throw AppFailure.validation("Instagram did not provide one complete public post response. No photos or video posters will be guessed.") }
        return try Self.normalize(product: products[0], engineMetadata: result.stdout, source: url)
    }
    public static func normalize(product: Data, engineMetadata: Data, source: URL) throws -> MediaCollection {
        let source = try SourceURL.validated(source.absoluteString)
        guard let post = try JSONSerialization.jsonObject(with: product) as? [String: Any],
              let root = try JSONSerialization.jsonObject(with: engineMetadata) as? [String: Any],
              let code = post["code"] as? String, code == source.lastPathComponent,
              let postID = identity(post["pk"]), root["id"] as? String == code else { throw AppFailure.validation("Public post identity does not match the requested Instagram link.") }
        let type = post["media_type"] as? Int
        let children: [[String: Any]]
        if type == 8 {
            guard let media = post["carousel_media"] as? [[String: Any]], !media.isEmpty, media.count <= 100,
                  post["carousel_media_count"] == nil || post["carousel_media_count"] as? Int == media.count else { throw AppFailure.validation("Instagram returned an incomplete public album.") }
            children = media
        } else if type == 1 || type == 2 { children = [post] }
        else { throw AppFailure.unsupported("Instagram returned an unsupported public media type.") }
        let entries = (root["entries"] as? [[String: Any]]) ?? [root]
        guard entries.count == children.count else { throw AppFailure.validation("Public post and engine disagree about album membership.") }
        let title = (post["caption"] as? [String: Any])?["text"] as? String ?? "Instagram post"
        var items: [MediaItem] = [], seen: Set<String> = []
        for (offset, child) in children.enumerated() {
            let entry = entries[offset]
            guard let childCode = child["code"] as? String, let pk = identity(child["pk"]), seen.insert(pk).inserted,
                  entry["id"] as? String == childCode else { throw AppFailure.validation("Instagram child identity/order is incomplete or changed.") }
            guard let images = (child["image_versions2"] as? [String: Any])?["candidates"] as? [[String: Any]], !images.isEmpty else { throw AppFailure.validation("Public Instagram image candidates are missing.") }
            // Known dimensions rank by area; otherwise preserve Instagram's original candidate order.
            let ranked = images.enumerated().sorted { a, b in
                let aa = (a.element["width"] as? Int ?? 0) * (a.element["height"] as? Int ?? 0)
                let ba = (b.element["width"] as? Int ?? 0) * (b.element["height"] as? Int ?? 0)
                return aa == ba ? a.offset < b.offset : aa > ba
            }
            guard let raw = ranked.first?.element["url"] as? String else { throw AppFailure.validation("Original public image URL is missing.") }
            let image = try SourceURL.validated(raw)
            let id = "\(postID):\(offset + 1)"
            if child["media_type"] as? Int == 1 {
                guard (child["video_versions"] as? [[String: Any]] ?? []).isEmpty else { throw AppFailure.validation("Conflicting Instagram image/video type.") }
                items.append(.init(id: id, index: offset + 1, kind: .image, title: title, sourceURL: image, thumbnail: image, hasAudio: false))
            } else if child["media_type"] as? Int == 2 {
                let single = try JSONSerialization.data(withJSONObject: entry)
                let video = try YtDlpAdapter.normalize(single, source: source).items[0]
                guard !video.variants.isEmpty else { throw AppFailure.validation("Public video formats are unavailable; refusing to save its poster as an image.") }
                items.append(.init(id: id, index: offset + 1, kind: .video, title: title, sourceURL: source, thumbnail: image, duration: (child["video_duration"] as? NSNumber)?.doubleValue ?? video.duration, variants: video.variants, hasAudio: (child["has_audio"] as? Bool) ?? video.hasAudio))
            } else { throw AppFailure.validation("Instagram returned an unknown album child type.") }
        }
        return .init(sourceURL: source, id: postID, title: title, site: "Instagram", items: items, completenessVerified: true)
    }
    private static func identity(_ value: Any?) -> String? {
        if let value = value as? String, !value.isEmpty { return value }
        if let value = value as? NSNumber { return value.stringValue }
        return nil
    }
}
