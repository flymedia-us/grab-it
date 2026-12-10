import Foundation

public enum AppFailure: Error, LocalizedError, Sendable, Equatable {
    case invalidURL, unsupported(String), missingTool(String), outdatedTool(String), process(String), timedOut, oversized, validation(String), destination(String), conversion(String), storage
    public var errorDescription: String? {
        switch self {
        case .invalidURL: "Enter a valid HTTP or HTTPS media link."
        case .unsupported(let s), .outdatedTool(let s), .process(let s), .validation(let s), .destination(let s), .conversion(let s): s
        case .missingTool(let s): "Install or select \(s) in Tools settings."
        case .timedOut: "The tool took too long. Retry or check your connection."
        case .oversized: "The engine returned more metadata than the safe limit."
        case .storage: "Not enough storage. Free space and retry."
        }
    }
}
public enum SourceURL {
    public static func validated(_ text: String) throws -> URL {
        guard let u = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), let host = u.host, !host.isEmpty, u.user == nil, u.password == nil else { throw AppFailure.invalidURL }
        let h = host.lowercased()
        if h == "youtube.com" || h.hasSuffix(".youtube.com") {
            if u.path == "/playlist" { throw AppFailure.unsupported("Playlist selection is not supported yet. Paste a single video link.") }
        }
        if h == "instagram.com" || h.hasSuffix(".instagram.com") {
            guard ["p", "reel", "reels", "tv"].contains(u.pathComponents.dropFirst().first ?? "") else { throw AppFailure.unsupported("Use an Instagram post or Reel link. Stories and profiles are not supported.") }
        }
        guard var components = URLComponents(url: u, resolvingAgainstBaseURL: false) else { throw AppFailure.invalidURL }
        components.fragment = nil
        let isX = h == "x.com" || h.hasSuffix(".x.com") || h == "twitter.com" || h.hasSuffix(".twitter.com")
        let isTikTok = h == "tiktok.com" || h.hasSuffix(".tiktok.com")
        if instagram(u) || (isX && u.path.contains("/status/")) || (isTikTok && (u.path.contains("/video/") || u.path.contains("/photo/"))) {
            components.query = nil
        } else {
            let tracking: Set<String> = ["fbclid", "gclid", "dclid", "msclkid", "igsh", "igshid"]
            components.queryItems = components.queryItems?.filter { item in
                let key = item.name.lowercased()
                if key.hasPrefix("utm_") || tracking.contains(key) { return false }
                if h == "youtu.be" || h == "youtube.com" || h.hasSuffix(".youtube.com") {
                    return !["si", "feature", "t", "start", "end", "list", "index"].contains(key)
                }
                return true
            }
            if components.queryItems?.isEmpty == true { components.query = nil }
        }
        guard let normalized = components.url else { throw AppFailure.invalidURL }
        return normalized
    }
    public static func instagram(_ u: URL) -> Bool { let h = u.host?.lowercased() ?? ""; return h == "instagram.com" || h.hasSuffix(".instagram.com") }

    public enum LinkProfile: Sendable, Equatable {
        case videoCapable
        case instagramPost
        case photoOnly
    }

    public static func linkProfile(for url: URL) -> LinkProfile {
        let host = url.host?.lowercased() ?? ""
        let firstPath = url.pathComponents.dropFirst().first?.lowercased() ?? ""
        if instagram(url) && firstPath == "p" {
            return .instagramPost
        }
        if (host == "tiktok.com" || host.hasSuffix(".tiktok.com")) && url.path.lowercased().contains("/photo/") {
            return .photoOnly
        }
        return .videoCapable
    }
}
public enum OutputMode: String, Codable, Sendable, CaseIterable { case video = "Video", audio = "Audio Only" }
public enum OutputPreset: String, Codable, Sendable, CaseIterable { case compatible = "Compatible for editing", original = "Original quality" }
public enum AudioFormat: String, Codable, Sendable, CaseIterable {
    case m4a = "M4A"
    case mp3 = "MP3"
    public var displayName: String {
        switch self {
        case .m4a: "M4A (AAC)"
        case .mp3: "MP3"
        }
    }
}
public enum AuthReference: Codable, Sendable, Equatable { case none, browser(String), cookies(URL) }
public struct OutputPreferences: Codable, Sendable, Equatable {
    public let mode: OutputMode
    public let preset: OutputPreset
    public let audioFormat: AudioFormat
    public let resolutionCap: Int?
    public let destination: URL
    public let retainOriginals: Bool
    public let authentication: AuthReference

    public init(
        mode: OutputMode = .video,
        preset: OutputPreset = .compatible,
        audioFormat: AudioFormat = .m4a,
        resolutionCap: Int? = nil,
        destination: URL,
        retainOriginals: Bool = false,
        authentication: AuthReference = .none
    ) {
        self.mode = mode
        self.preset = preset
        self.audioFormat = audioFormat
        self.resolutionCap = resolutionCap
        self.destination = destination
        self.retainOriginals = retainOriginals
        self.authentication = authentication
    }

    private enum CodingKeys: String, CodingKey {
        case mode, preset, audioFormat, resolutionCap, destination, retainOriginals, authentication
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        mode = try c.decode(OutputMode.self, forKey: .mode)
        preset = try c.decode(OutputPreset.self, forKey: .preset)
        audioFormat = try c.decodeIfPresent(AudioFormat.self, forKey: .audioFormat) ?? .m4a
        resolutionCap = try c.decodeIfPresent(Int.self, forKey: .resolutionCap)
        destination = try c.decode(URL.self, forKey: .destination)
        retainOriginals = try c.decode(Bool.self, forKey: .retainOriginals)
        authentication = try c.decode(AuthReference.self, forKey: .authentication)
    }
}
public enum MediaKind: String, Codable, Sendable { case image, video, audio, unknown = "media" }
public struct MediaVariant: Codable, Sendable, Equatable {
    public let id: String
    public let width: Int?, height: Int?
    public let videoCodec: String?, audioCodec: String?
    public let fps: Double?, bitrate: Double?, language: String?, preference: Double?
    public let estimatedBytes: Int64?
    public var hasVideo: Bool { videoCodec != "none" && (videoCodec != nil || width != nil || height != nil) }
    public var hasAudio: Bool { audioCodec != "none" && (audioCodec != nil || videoCodec == "none") }
    public var resolution: Int { min(width ?? 0, height ?? 0) }
    public init(id: String, width: Int? = nil, height: Int? = nil, videoCodec: String? = nil, audioCodec: String? = nil, fps: Double? = nil, bitrate: Double? = nil, language: String? = nil, preference: Double? = nil, estimatedBytes: Int64? = nil) { self.id = id; self.width = width; self.height = height; self.videoCodec = videoCodec; self.audioCodec = audioCodec; self.fps = fps; self.bitrate = bitrate; self.language = language; self.preference = preference; self.estimatedBytes = estimatedBytes }
}
public struct MediaItem: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let index: Int
    public let kind: MediaKind
    public let title: String
    public let sourceURL: URL
    public let thumbnail: URL?
    public let duration: Double?
    public let variants: [MediaVariant]
    public let hasAudio: Bool?
    public init(id: String, index: Int, kind: MediaKind, title: String, sourceURL: URL, thumbnail: URL? = nil, duration: Double? = nil, variants: [MediaVariant] = [], hasAudio: Bool? = nil) { self.id = id; self.index = index; self.kind = kind; self.title = title; self.sourceURL = sourceURL; self.thumbnail = thumbnail; self.duration = duration; self.variants = variants; self.hasAudio = hasAudio }
}
public enum ExtractionEngine: String, Codable, Sendable { case ytDlp, galleryDl }
public struct MediaCollection: Codable, Sendable, Equatable {
    public let engine: ExtractionEngine
    public let sourceURL: URL
    public let id: String
    public let title: String
    public let site: String
    public let items: [MediaItem]
    public let completenessVerified: Bool
    public init(sourceURL: URL, id: String, title: String, site: String, items: [MediaItem], completenessVerified: Bool, engine: ExtractionEngine = .ytDlp) { self.engine = engine; self.sourceURL = sourceURL; self.id = id; self.title = title; self.site = site; self.items = items; self.completenessVerified = completenessVerified }
}
public enum JobStage: String, Codable, Sendable { case waiting = "Waiting", inspecting = "Inspecting", downloading = "Downloading", merging = "Merging", converting = "Converting", checking = "Checking", saving = "Saving", completed = "Completed", failed = "Failed", cancelled = "Cancelled", interrupted = "Interrupted", partial = "Partially completed" }
public enum MetadataState: String, Codable, Sendable { case loading, ready, unavailable }
public struct OutputManifest: Codable, Sendable {
    public let url: URL
    public let size: Int64
    public let sha256: String
    public let properties: ProbeResult?
    public let imageType: String?
}
public struct ChildRecord: Codable, Sendable, Identifiable {
    public let id: String
    public let index: Int
    public var stage: JobStage = .waiting
    public var output: URL?
    public var manifest: OutputManifest?
    public var retainedSource: URL?
    public var estimatedBytes: Int64?
    public var duration: TimeInterval?
    public var error: String?
    public init(id: String, index: Int) { self.id = id; self.index = index }
}
public struct JobRecord: Codable, Sendable, Identifiable {
    public let id: UUID
    public let sourceURL: URL
    public var title: String
    public var site: String?
    public var thumbnail: URL?
    public var mediaKind: MediaKind?
    public var collectionItemCount: Int?
    public var metadataState: MetadataState?
    public var startedAt: Date?
    public var completedAt: Date?
    public var elapsedSeconds: TimeInterval?
    public let preferences: OutputPreferences
    public var children: [ChildRecord]
    public var stage: JobStage = .waiting
    public var error: String?
    // Optional so existing queue history decodes without a migration.
    public var selectionPending: Bool?
    public let created: Date
    public init(collection: MediaCollection, preferences: OutputPreferences, selected: Set<String>) { id = UUID(); sourceURL = collection.sourceURL; title = collection.title; self.preferences = preferences; children = collection.items.filter { selected.contains($0.id) }.map { item in
        var child = ChildRecord(id: item.id, index: item.index)
        child.estimatedBytes = StorageEstimate.bytes(for: item, preferences: preferences)
        child.duration = item.duration
        return child
    }; created = Date()
        let preview = collection.items.first { selected.contains($0.id) }
        site = collection.site; thumbnail = preview?.thumbnail; mediaKind = preview?.kind; collectionItemCount = collection.items.count; metadataState = .ready
    }
    public init(sourceURL: URL, preferences: OutputPreferences) {
        id = UUID(); self.sourceURL = sourceURL; title = sourceURL.host ?? "Media"
        self.preferences = preferences; children = []; selectionPending = true; created = Date()
    }
    public var estimatedBytes: Int64? {
        guard !children.isEmpty, children.allSatisfy({ $0.estimatedBytes != nil }) else { return nil }
        return children.reduce(0) { $0 + ($1.estimatedBytes ?? 0) }
    }
    public var savedBytes: Int64 { children.reduce(0) { $0 + ($1.manifest?.size ?? 0) } }
    public var previewKind: MediaKind {
        preferences.mode == .audio ? .audio : mediaKind ?? (children.first?.manifest?.imageType != nil ? .image : .video)
    }
    public var isAlbum: Bool { (collectionItemCount ?? children.count) > 1 }
    public var contentType: String {
        if isAlbum {
            return SourcePlatform.identify(sourceURL, site: site) == .instagram ? "Carousel" : "Album"
        }
        switch previewKind { case .image: return "Photo"; case .audio: return "Audio Only"; default: return "Video" }
    }
    public var mediaDuration: TimeInterval? {
        let durations = children.compactMap { child in
            let value = child.manifest?.properties?.effectiveDuration ?? child.duration
            return value.flatMap { $0.isFinite && $0 > 0 && $0 < 1_000_000_000 ? $0 : nil }
        }
        let total = durations.reduce(0, +)
        return durations.isEmpty || !total.isFinite || total >= 1_000_000_000 ? nil : total
    }
    public var isTerminal: Bool {
        [.completed, .failed, .cancelled, .partial, .interrupted].contains(stage)
    }
    public var hasRetainedSources: Bool {
        children.contains { $0.retainedSource != nil }
    }
    public var activeChildOrdinal: Int? {
        children.firstIndex { [.downloading, .merging, .converting, .checking, .saving].contains($0.stage) }.map { $0 + 1 }
    }
}
