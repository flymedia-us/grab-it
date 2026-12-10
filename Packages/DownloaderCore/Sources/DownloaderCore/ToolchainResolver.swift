import Foundation

public enum ToolName: String, Codable, CaseIterable, Sendable {
    case brew
    case ytDlp = "yt-dlp"
    case ffmpeg
    case ffprobe
    case deno
    case galleryDl = "gallery-dl"
}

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

    public func require(_ name: ToolName) throws -> URL {
        guard let tool = tools[name] else { throw AppFailure.missingTool(name.rawValue) }
        return tool.path
    }

    public var environment: [String: String] {
        let dirs = Set(tools.values.map { $0.path.deletingLastPathComponent().path }).sorted()
        return [
            "PATH": (dirs + ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin"]).joined(separator: ":"),
            "HOMEBREW_NO_AUTO_UPDATE": "1",
            "HOMEBREW_NO_ANALYTICS": "1",
            "NO_COLOR": "1"
        ]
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

    public init(
        overrides: [ToolName: URL] = [:],
        brewPrefix: URL? = nil,
        inheritedDirectories: [URL] = [],
        architecture: String = {
            #if arch(arm64)
            "arm64"
            #else
            "x86_64"
            #endif
        }()
    ) {
        self.overrides = overrides
        self.brewPrefix = brewPrefix
        self.inheritedDirectories = inheritedDirectories
        self.architecture = architecture
    }
}

public protocol ToolchainResolving: Sendable {
    func resolve(_ configuration: ToolchainConfiguration) async -> ToolchainSnapshot
}

public struct ToolchainResolver: ToolchainResolving {
    public let runner: any ProcessRunning
    public init(runner: any ProcessRunning) { self.runner = runner }

    public static func candidates(_ name: ToolName, _ c: ToolchainConfiguration) -> [URL] {
        let prefixes = c.architecture == "arm64"
            ? ["/opt/homebrew/bin", "/usr/local/bin"]
            : ["/usr/local/bin", "/opt/homebrew/bin"]
        var dirs = c.brewPrefix.map { [$0.appendingPathComponent("bin")] } ?? []
        dirs += prefixes.map { URL(fileURLWithPath: $0) }
        dirs += c.inheritedDirectories.filter {
            $0.path.hasPrefix("/") && !$0.path.contains("/Cellar/") && $0.path != "/"
        }
        return (c.overrides[name].map { [$0] } ?? []) + dirs.map { $0.appendingPathComponent(name.rawValue) }
    }

    private func probeTool(
        _ name: ToolName,
        configuration c: ToolchainConfiguration,
        discoveredBrewPrefix: String?
    ) async -> (info: ToolInfo?, issues: [String]) {
        let fm = FileManager.default
        var issues: [String] = []
        if let override = c.overrides[name], !fm.isExecutableFile(atPath: override.path) {
            issues.append("Selected \(name.rawValue) is missing or not executable. Checking other approved locations.")
        }
        for candidate in Self.candidates(name, c) where fm.isExecutableFile(atPath: candidate.path) {
            var path = candidate
            do {
                let versionFlag = (name == .ffmpeg || name == .ffprobe) ? "-version" : "--version"
                let result = try await runner.run(.init(path, [versionFlag], timeout: 10), output: nil).checked()
                let resolved = path.resolvingSymlinksInPath()
                let formula = name == .ffprobe ? "ffmpeg" : name.rawValue
                let prefixes = [c.brewPrefix?.path, discoveredBrewPrefix, "/opt/homebrew", "/usr/local"].compactMap { $0 }
                let managedPrefix = prefixes.first { resolved.path.hasPrefix($0 + "/Cellar/" + formula + "/") }
                let owned = managedPrefix != nil
                if candidate.path.contains("/Cellar/"), let managedPrefix {
                    let stable = URL(fileURLWithPath: managedPrefix).appendingPathComponent("opt/\(formula)/bin/\(name.rawValue)")
                    if fm.isExecutableFile(atPath: stable.path), stable.resolvingSymlinksInPath() == resolved {
                        path = stable
                    }
                }
                let archResult = try? await runner.run(
                    .init(URL(fileURLWithPath: "/usr/bin/file"), ["-b", resolved.path], timeout: 5),
                    output: nil
                )
                let arch = archResult?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
                if arch.contains("Mach-O") && !arch.contains(c.architecture) {
                    issues.append("\(name.rawValue) uses a different architecture; launch was successful, but native tools are preferred.")
                }
                let info = ToolInfo(
                    name: name,
                    path: path,
                    resolvedPath: resolved,
                    version: String(result.text.split(separator: "\n").first ?? "unknown"),
                    homebrewOwned: owned,
                    architecture: arch,
                    homebrewPrefix: managedPrefix.map { URL(fileURLWithPath: $0) }
                )
                return (info, issues)
            } catch {
                issues.append("\(path.path): \(error.localizedDescription)")
            }
        }
        return (nil, issues)
    }

    public func resolve(_ c: ToolchainConfiguration = .init()) async -> ToolchainSnapshot {
        var snapshot = ToolchainSnapshot()

        // Probe brew first so its prefix is available for Homebrew ownership checks.
        let brewProbe = await probeTool(.brew, configuration: c, discoveredBrewPrefix: nil)
        if let brewInfo = brewProbe.info {
            snapshot.tools[.brew] = brewInfo
        }
        snapshot.issues.append(contentsOf: brewProbe.issues)

        let discoveredBrewPrefix = snapshot.tools[.brew]?.path
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .path

        // Probe remaining tools concurrently and merge in deterministic ToolName order.
        let otherTools = ToolName.allCases.filter { $0 != .brew }
        var probed: [ToolName: (info: ToolInfo?, issues: [String])] = [:]
        await withTaskGroup(of: (ToolName, ToolInfo?, [String]).self) { group in
            for name in otherTools {
                group.addTask {
                    let result = await self.probeTool(name, configuration: c, discoveredBrewPrefix: discoveredBrewPrefix)
                    return (name, result.info, result.issues)
                }
            }
            for await (name, info, issues) in group {
                probed[name] = (info, issues)
            }
        }
        for name in otherTools {
            if let entry = probed[name] {
                if let info = entry.info { snapshot.tools[name] = info }
                snapshot.issues.append(contentsOf: entry.issues)
            }
        }

        // Run FFmpeg capability probes and yt-dlp EJS verification concurrently.
        let env = snapshot.environment
        let ffmpegPath = snapshot.tools[.ffmpeg]?.path
        let ytDlpInfo = snapshot.tools[.ytDlp]

        async let encodersAndVT: (Set<String>, Bool) = {
            guard let ff = ffmpegPath else { return ([], false) }
            var encoders: Set<String> = []
            if let r = try? await runner.run(.init(ff, ["-hide_banner", "-encoders"], environment: env, timeout: 10), output: nil) {
                for line in r.text.split(separator: "\n") {
                    let cols = line.split(whereSeparator: \.isWhitespace)
                    if cols.count > 1 { encoders.insert(String(cols[1])) }
                }
            }
            var vtVerified = false
            if encoders.contains("h264_videotoolbox") {
                let r = try? await runner.run(
                    .init(ff, ["-v", "error", "-f", "lavfi", "-i", "color=s=128x128:d=0.1", "-c:v", "h264_videotoolbox", "-pix_fmt", "yuv420p", "-f", "null", "-"], environment: env, timeout: 15),
                    output: nil
                )
                vtVerified = r?.status == 0
            }
            return (encoders, vtVerified)
        }()

        async let filtersSet: Set<String> = {
            guard let ff = ffmpegPath else { return [] }
            var filters: Set<String> = []
            if let r = try? await runner.run(.init(ff, ["-hide_banner", "-filters"], environment: env, timeout: 10), output: nil) {
                for line in r.text.split(separator: "\n") {
                    let cols = line.split(whereSeparator: \.isWhitespace)
                    if cols.count > 1 { filters.insert(String(cols[1])) }
                }
            }
            return filters
        }()

        async let ejsOK: Bool = {
            guard let yt = ytDlpInfo, yt.homebrewOwned else { return false }
            let prefix = yt.homebrewPrefix ?? yt.path.deletingLastPathComponent().deletingLastPathComponent()
            let python = prefix.appendingPathComponent("opt/yt-dlp/libexec/bin/python")
            if let r = try? await runner.run(.init(python, ["-I", "-c", "import yt_dlp_ejs; print('ejs-ready')"], timeout: 10), output: nil) {
                return r.status == 0 && r.text.trimmingCharacters(in: .whitespacesAndNewlines) == "ejs-ready"
            }
            return false
        }()

        let (encoders, vtVerified) = await encodersAndVT
        snapshot.encoders = encoders
        snapshot.videoToolboxVerified = vtVerified
        snapshot.filters = await filtersSet
        snapshot.ejsVerified = await ejsOK

        if !snapshot.ejsVerified || snapshot.tools[.deno] == nil {
            snapshot.issues.append("YouTube JavaScript support unverified. Select a current Homebrew yt-dlp with EJS and Deno, then Recheck.")
        }
        return snapshot
    }
}

public actor HomebrewManager {
    private let runner: any ProcessRunning
    private var mutating = false

    public init(runner: any ProcessRunning) { self.runner = runner }

    public static func mutationEnvironment(for snapshot: ToolchainSnapshot) -> [String: String] {
        var env = snapshot.environment
        env.removeValue(forKey: "HOMEBREW_NO_AUTO_UPDATE")
        env["HOMEBREW_API_AUTO_UPDATE_SECS"] = "0"
        env["HOMEBREW_NO_ENV_HINTS"] = "1"
        env["NONINTERACTIVE"] = "1"
        return env
    }

    public func mutate(snapshot: ToolchainSnapshot, update: Bool, engineIdle: Bool, output: ProcessOutput? = nil) async throws {
        guard !mutating, engineIdle else {
            throw AppFailure.process("Wait for inspections and queued jobs to finish before changing tools.")
        }
        let brewPath = try snapshot.require(.brew)
        let selectedPrefix = brewPath.deletingLastPathComponent().deletingLastPathComponent()
        let formulas: [String]
        if update {
            formulas = Array(
                Set(
                    snapshot.tools.values
                        .filter { $0.homebrewOwned && $0.homebrewPrefix == selectedPrefix }
                        .map { $0.name == .ffprobe ? "ffmpeg" : $0.name.rawValue }
                        .filter { $0 != "brew" }
                )
            ).sorted()
        } else {
            formulas = snapshot.missingFormulae
        }
        guard !formulas.isEmpty else { return }
        mutating = true
        defer { mutating = false }
        _ = try await runner.run(
            .init(brewPath, [update ? "upgrade" : "install"] + formulas, environment: Self.mutationEnvironment(for: snapshot), timeout: 3600, outputLimit: 4 * 1024 * 1024),
            output: output
        ).checked()
    }
}
