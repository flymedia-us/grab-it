import Foundation

public enum StorageEstimate {
    /// Source download bytes, before conversion. Prefer extractor sizes, then
    /// bitrate × duration; use a rough per-item budget when metadata is absent.
    public static func bytes(for item: MediaItem, preferences: OutputPreferences) -> Int64 {
        if item.kind == .image { return 5_000_000 }
        let choice = try? SourcePlanner.choose(item, preferences: preferences)
        let selected = choice?.selector.components(separatedBy: "+").compactMap { id in item.variants.first { $0.id == id } } ?? []
        let duration = item.duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        if !selected.isEmpty {
            let sizes = selected.compactMap { variant -> Int64? in
                if let bytes = variant.estimatedBytes, bytes > 0 { return min(bytes, 1_000_000_000_000_000) }
                guard let duration, let bitrate = variant.bitrate, bitrate.isFinite, bitrate > 0 else { return nil }
                return boundedBytes(bitrate * 1_000 / 8 * duration)
            }
            if sizes.count == selected.count { return sizes.reduce(0, +) }
        }
        // A five-minute budget keeps an estimate visible for sources that omit
        // duration. This is deliberately labeled approximate in the UI.
        let seconds = duration ?? 300
        let kbps: Double
        if preferences.mode == .audio || item.kind == .audio { kbps = 192 }
        else {
            switch choice?.expectedResolution ?? preferences.resolutionCap ?? 1080 {
            case ...480: kbps = 1_500
            case ...720: kbps = 3_000
            case ...1080: kbps = 6_000
            case ...1440: kbps = 12_000
            default: kbps = 25_000
            }
        }
        return boundedBytes(kbps * 1_000 / 8 * seconds)
    }
    private static func boundedBytes(_ value: Double) -> Int64 {
        // Bound malformed metadata and leave headroom for a 100-item collection.
        Int64(min(max(value, 1), 1_000_000_000_000_000))
    }
    public static func formatted(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
