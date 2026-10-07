import Foundation
import Testing
@testable import DownloaderCore

@Suite struct AppIdentityTests {
    @Test func preservesExistingQueueAndRetainedSourcePaths() throws {
        let root = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        #expect(AppIdentity.supportDirectory(in: root).lastPathComponent == "Grab It")
        let legacy = root.appendingPathComponent("MediaDownloaderDev", isDirectory: true)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        let queue = legacy.appendingPathComponent("jobs.json")
        try Data("existing queue".utf8).write(to: queue)
        #expect(AppIdentity.supportDirectory(in: root) == legacy)
        #expect(try Data(contentsOf: queue) == Data("existing queue".utf8))
    }

    @Test func importsOnlySupportedSettingsOnceWithoutOverwritingNewPreferences() throws {
        let suite = "us.flymedia.GrabIt.tests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("video", forKey: "mode")
        let legacy: [String: Any] = ["mode": "audio", "preset": "original", "resolutionCap": 1080,
                                      "tool.ffmpeg": "/custom/ffmpeg", "browser": "legacy-private-setting"]
        AppIdentity.importLegacySettings(into: defaults, legacySettings: legacy)
        #expect(defaults.string(forKey: "mode") == "video")
        #expect(defaults.string(forKey: "preset") == "original")
        #expect(defaults.integer(forKey: "resolutionCap") == 1080)
        #expect(defaults.string(forKey: "tool.ffmpeg") == "/custom/ffmpeg")
        #expect(defaults.object(forKey: "browser") == nil)
        defaults.removeObject(forKey: "resolutionCap")
        AppIdentity.importLegacySettings(into: defaults, legacySettings: legacy)
        #expect(defaults.object(forKey: "resolutionCap") == nil)
    }
}
