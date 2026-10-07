import Foundation
public enum ToolName: String, Codable, CaseIterable, Sendable { case brew, ytDlp = "yt-dlp", ffmpeg, ffprobe, deno, galleryDl = "gallery-dl" }
public struct ToolInfo: Codable, Sendable {
    public let name: ToolName
    public let path: URL
    public let resolvedPath: URL
    public let version: String
    public let homebrewOwned: Bool
    public let architecture: String
    public var homebrewPrefix: URL? = nil
}
public struct ToolchainSnapshot: Codable, Sendable {
    public var tools: [ToolName: ToolInfo] = [:]
    public var issues: [String] = []
    public var encoders: Set<String> = []
    public var filters: Set<String> = []
    public var videoToolboxVerified = false
    public var ejsVerified = false
    public init() {}
    public func require(_ name: ToolName) throws -> URL { guard let tool = tools[name] else { throw AppFailure.missingTool(name.rawValue) }; return tool.path }
    public var environment: [String: String] {
        let dirs = Set(tools.values.map { $0.path.deletingLastPathComponent().path }).sorted()
        return ["PATH": (dirs + ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":"), "HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_NO_ANALYTICS": "1"]
    }
    public var missingFormulae: [String] {
        var result = [String]()
        if tools[.ytDlp] == nil { result.append("yt-dlp") }
        if tools[.ffmpeg] == nil || tools[.ffprobe] == nil { result.append("ffmpeg") }
        if tools[.galleryDl] == nil { result.append("gallery-dl") }
        if tools[.deno] == nil { result.append("deno") }
        return result
    }
}
public struct ToolchainConfiguration: Sendable {
    public var overrides: [ToolName: URL]
    public var brewPrefix: URL?
    public var inheritedDirectories: [URL]
    public var architecture: String
    public init(overrides: [ToolName: URL] = [:], brewPrefix: URL? = nil, inheritedDirectories: [URL] = [], architecture: String = {
        #if arch(arm64)
        "arm64"
        #else
        "x86_64"
        #endif
    }()) { self.overrides = overrides; self.brewPrefix = brewPrefix; self.inheritedDirectories = inheritedDirectories; self.architecture = architecture }
}
public protocol ToolchainResolving: Sendable { func resolve(_ configuration: ToolchainConfiguration) async -> ToolchainSnapshot }
public struct ToolchainResolver: ToolchainResolving {
    public let runner: any ProcessRunning
    public init(runner: any ProcessRunning) { self.runner = runner }
    public static func candidates(_ name: ToolName, _ c: ToolchainConfiguration) -> [URL] {
        let prefixes = c.architecture == "arm64" ? ["/opt/homebrew/bin", "/usr/local/bin"] : ["/usr/local/bin", "/opt/homebrew/bin"]
        var dirs = c.brewPrefix.map { [$0.appendingPathComponent("bin")] } ?? []
        dirs += prefixes.map { URL(fileURLWithPath: $0) }
        dirs += c.inheritedDirectories.filter { $0.path.hasPrefix("/") && !$0.path.contains("/Cellar/") && $0.path != "/" }
        return (c.overrides[name].map { [$0] } ?? []) + dirs.map { $0.appendingPathComponent(name.rawValue) }
    }
    public func resolve(_ c: ToolchainConfiguration = .init()) async -> ToolchainSnapshot {
        var snapshot = ToolchainSnapshot()
        let fm = FileManager.default
        for name in ToolName.allCases {
            if let override = c.overrides[name], !fm.isExecutableFile(atPath: override.path) { snapshot.issues.append("Selected \(name.rawValue) is missing or not executable. Checking other approved locations.") }
            for candidate in Self.candidates(name, c) where fm.isExecutableFile(atPath: candidate.path) {
                var path = candidate
                do {
                    let result = try await runner.run(.init(path, [name == .ffmpeg || name == .ffprobe ? "-version" : "--version"], timeout: 10), output: nil).checked()
                    let resolved = path.resolvingSymlinksInPath()
                    let formula = name == .ffprobe ? "ffmpeg" : name.rawValue
                    let prefixes = [c.brewPrefix?.path, snapshot.tools[.brew]?.path.deletingLastPathComponent().deletingLastPathComponent().path, "/opt/homebrew", "/usr/local"].compactMap { $0 }
                    let managedPrefix = prefixes.first { resolved.path.hasPrefix($0 + "/Cellar/" + formula + "/") }
                    let owned = managedPrefix != nil
                    if candidate.path.contains("/Cellar/"), let managedPrefix {
                        let stable = URL(fileURLWithPath: managedPrefix).appendingPathComponent("opt/\(formula)/bin/\(name.rawValue)")
                        if fm.isExecutableFile(atPath: stable.path), stable.resolvingSymlinksInPath() == resolved { path = stable }
                    }
                    let archResult = try? await runner.run(.init(URL(fileURLWithPath: "/usr/bin/file"), ["-b", resolved.path], timeout: 5), output: nil)
                    let arch = archResult?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
                    if arch.contains("Mach-O") && !arch.contains(c.architecture) { snapshot.issues.append("\(name.rawValue) uses a different architecture; launch was successful, but native tools are preferred.") }
                    snapshot.tools[name] = ToolInfo(name: name, path: path, resolvedPath: resolved, version: String(result.text.split(separator: "\n").first ?? "unknown"), homebrewOwned: owned, architecture: arch, homebrewPrefix: managedPrefix.map { URL(fileURLWithPath: $0) })
                    break
                } catch { snapshot.issues.append("\(path.path): \(error.localizedDescription)") }
            }
        }
        if let ff = snapshot.tools[.ffmpeg]?.path {
            if let r = try? await runner.run(.init(ff, ["-hide_banner", "-encoders"], environment: snapshot.environment, timeout: 10), output: nil) {
                for line in r.text.split(separator: "\n") { let cols = line.split(whereSeparator: \.isWhitespace); if cols.count > 1 { snapshot.encoders.insert(String(cols[1])) } }
            }
            if let r = try? await runner.run(.init(ff, ["-hide_banner", "-filters"], environment: snapshot.environment, timeout: 10), output: nil) {
                for line in r.text.split(separator: "\n") { let cols = line.split(whereSeparator: \.isWhitespace); if cols.count > 1 { snapshot.filters.insert(String(cols[1])) } }
            }
            if snapshot.encoders.contains("h264_videotoolbox") {
                let r = try? await runner.run(.init(ff, ["-v", "error", "-f", "lavfi", "-i", "color=s=128x128:d=0.1", "-c:v", "h264_videotoolbox", "-pix_fmt", "yuv420p", "-f", "null", "-"], environment: snapshot.environment, timeout: 15), output: nil)
                snapshot.videoToolboxVerified = r?.status == 0
            }
        }
        if let yt = snapshot.tools[.ytDlp], yt.homebrewOwned {
            let prefix = yt.homebrewPrefix ?? yt.path.deletingLastPathComponent().deletingLastPathComponent()
            let python = prefix.appendingPathComponent("opt/yt-dlp/libexec/bin/python")
            if let r = try? await runner.run(.init(python, ["-I", "-c", "import yt_dlp_ejs; print('ejs-ready')"], timeout: 10), output: nil) { snapshot.ejsVerified = r.status == 0 && r.text.trimmingCharacters(in: .whitespacesAndNewlines) == "ejs-ready" }
        }
        if !snapshot.ejsVerified || snapshot.tools[.deno] == nil { snapshot.issues.append("YouTube JavaScript support unverified. Select a current Homebrew yt-dlp with EJS and Deno, then Recheck.") }
        return snapshot
    }
}
public actor HomebrewManager {
    private let runner: any ProcessRunning
    private var mutating = false
    public init(runner: any ProcessRunning) { self.runner = runner }
    public func mutate(snapshot: ToolchainSnapshot, update: Bool, engineIdle: Bool, output: ProcessOutput? = nil) async throws {
        guard !mutating, engineIdle else { throw AppFailure.process("Wait for inspections and queued jobs to finish before changing tools.") }
        let brewPath = try snapshot.require(.brew)
        let selectedPrefix = brewPath.deletingLastPathComponent().deletingLastPathComponent()
        let formulas = update ? Array(Set(snapshot.tools.values.filter { $0.homebrewOwned && $0.homebrewPrefix == selectedPrefix }.map { $0.name == .ffprobe ? "ffmpeg" : $0.name.rawValue }.filter { $0 != "brew" })).sorted() : snapshot.missingFormulae
        guard !formulas.isEmpty else { return }
        mutating = true; defer { mutating = false }
        _ = try await runner.run(.init(brewPath, [update ? "upgrade" : "install"] + formulas, environment: snapshot.environment, timeout: 3600, outputLimit: 4 * 1024 * 1024), output: output).checked()
    }
}
