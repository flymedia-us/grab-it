import Foundation

public enum AppIdentity {
    public static let name = "Grab It"
    public static let target = "GrabIt"
    public static let bundleIdentifier = "us.flymedia.GrabIt"

    // Compatibility identifiers only; existing queues contain absolute staging paths.
    private static let legacyTarget = "MediaDownloaderDev"
    private static let legacyBundleIdentifier = "us.flymedia.MediaDownloaderDev"

    public static func supportDirectory(in root: URL) -> URL {
        let legacy = root.appendingPathComponent(legacyTarget, isDirectory: true)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: legacy.path, isDirectory: &isDirectory), isDirectory.boolValue {
            return legacy
        }
        return root.appendingPathComponent(name, isDirectory: true)
    }

    public static func importLegacySettings(into defaults: UserDefaults, legacySettings: [String: Any]? = nil) {
        let migrationKey = "didImportLegacySettings"
        guard !defaults.bool(forKey: migrationKey) else { return }
        let legacy = legacySettings ?? defaults.persistentDomain(forName: legacyBundleIdentifier) ?? [:]
        let keys = ["destination", "mode", "preset", "retainOriginals", "resolutionCap", "brewPrefix"]
            + ToolName.allCases.map { "tool.\($0.rawValue)" }
        for key in keys where defaults.object(forKey: key) == nil {
            if let value = legacy[key] { defaults.set(value, forKey: key) }
        }
        defaults.set(true, forKey: migrationKey)
    }
}
