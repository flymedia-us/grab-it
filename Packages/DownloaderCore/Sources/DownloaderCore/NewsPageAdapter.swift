import Foundation

/// Select the article's declared featured video, before delegating media extraction.
public struct NewsPageAdapter: MediaExtracting {
    public let runner: any ProcessRunning
    public let pages: any PublicPageFetching
    public init(runner: any ProcessRunning, pages: any PublicPageFetching = PublicHTTPClient()) { self.runner = runner; self.pages = pages }
    public static func supports(_ url: URL) -> Bool { ["abcnews.com", "abcnews.go.com", "www.abcnews.com"].contains(url.host?.lowercased() ?? "") && url.path.hasSuffix("/story") }
    public func inspect(_ url: URL, tools: ToolchainSnapshot, authentication: AuthReference = .none) async throws -> MediaCollection {
        try PublicAccess.require(authentication)
        let url = try SourceURL.validated(url.absoluteString)
        let main = try Self.featuredVideo(try await pages.page(url))
        let video = try await YtDlpAdapter(runner: runner).inspect(main, tools: tools, authentication: .none)
        guard video.items.count == 1 else { throw AppFailure.validation("The featured news video did not resolve to one media item.") }
        return .init(sourceURL: url, id: video.id, title: video.title, site: "ABC News", items: video.items, completenessVerified: true)
    }
    public static func featuredVideo(_ html: Data) throws -> URL {
        let text = String(decoding: html, as: UTF8.self)
        let pattern = "window\\s*\\[\\s*['\"]__abcnews__['\"]\\s*\\]\\s*=\\s*"
        let regex = try NSRegularExpression(pattern: pattern)
        guard let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range, in: text) else { throw AppFailure.unsupported("This news page does not expose a supported public featured video.") }
        let bytes = Data(text[range.upperBound...].utf8)
        var end: Int?, depth = 0, quoted = false, escaped = false
        for (index, byte) in bytes.enumerated() {
            if quoted { if escaped { escaped = false } else if byte == 92 { escaped = true } else if byte == 34 { quoted = false }; continue }
            if byte == 34 { quoted = true }
            else if byte == 123 || byte == 91 { depth += 1 }
            else if byte == 125 || byte == 93 { depth -= 1; if depth == 0 { end = index + 1; break } }
        }
        guard let end, let root = try JSONSerialization.jsonObject(with: bytes.prefix(end)) as? [String: Any],
              let page = root["page"] as? [String: Any], let content = page["content"] as? [String: Any],
              let container = content["story"] as? [String: Any] else { throw AppFailure.validation("News-page metadata is incomplete.") }
        let story = container["story"] as? [String: Any] ?? (container["everscroll"] as? [[String: Any]])?.first ?? container
        guard let featured = story["featuredVideo"] as? [String: Any],
              let id = (featured["id"] as? String) ?? (featured["id"] as? NSNumber)?.stringValue,
              id.range(of: "^[0-9]{1,20}$", options: .regularExpression) != nil else { throw AppFailure.unsupported("No public main video is declared for this article.") }
        return URL(string: "https://abcnews.go.com/video/embed?id=\(id)")!
    }
}
