import Foundation

public enum SourcePlatform: String, Sendable, CaseIterable {
    case youtube, tiktok, instagram, x, vimeo, facebook, twitch, reddit, web
    public var name: String {
        switch self {
        case .youtube: "YouTube"
        case .tiktok: "TikTok"
        case .instagram: "Instagram"
        case .x: "X"
        case .vimeo: "Vimeo"
        case .facebook: "Facebook"
        case .twitch: "Twitch"
        case .reddit: "Reddit"
        case .web: "Web"
        }
    }
    public static func identify(_ url: URL, site: String? = nil) -> SourcePlatform {
        let host = url.host?.lowercased() ?? ""
        let domains: [(SourcePlatform, [String])] = [
            (.youtube, ["youtube.com", "youtu.be", "youtube-nocookie.com"]),
            (.tiktok, ["tiktok.com"]), (.instagram, ["instagram.com"]),
            (.x, ["x.com", "twitter.com", "t.co"]), (.vimeo, ["vimeo.com"]),
            (.facebook, ["facebook.com", "fb.watch"]), (.twitch, ["twitch.tv"]),
            (.reddit, ["reddit.com", "redd.it"])
        ]
        if let match = domains.first(where: { _, domains in domains.contains { host == $0 || host.hasSuffix("." + $0) } }) { return match.0 }
        // Extractor names identify platforms reached through a shortened link.
        let key = site?.lowercased().split(separator: ":").first.map(String.init) ?? ""
        if key == "twitter" { return .x }
        return allCases.first { $0 != .web && $0.rawValue == key } ?? .web
    }
}
