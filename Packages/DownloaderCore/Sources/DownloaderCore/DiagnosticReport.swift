import Foundation

extension Diagnostics {
    /// Export an allowlist, never a redacted copy of the database or engine logs.
    /// Omit URLs, identities, titles, local paths, authentication and free-form text.
    public static func report(tools: ToolchainSnapshot, jobs: [JobRecord]) throws -> Data {
        struct Tool: Encodable {
            let name: String
            let available: Bool
            let version: String?
            let homebrewOwned: Bool
        }
        struct Report: Encodable {
            let schemaVersion = 1
            let applicationTarget = AppIdentity.target
            let applicationName = AppIdentity.name
            let tools: [Tool]
            let ejsVerified: Bool
            let hardwareH264Verified: Bool
            let softwareH264Available: Bool
            let hdrFiltersAvailable: Bool
            let jobCountsByStage: [String: Int]
            let childCountsByStage: [String: Int]
        }
        let patterns: [ToolName: String] = [
            .brew: "^Homebrew ([0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3})(?:\\s|$)",
            .ytDlp: "^([0-9]{4}\\.[0-9]{2}\\.[0-9]{2})$",
            .ffmpeg: "^ffmpeg version n?([0-9]{1,3}(?:\\.[0-9]{1,3}){1,2})(?:\\s|$)",
            .ffprobe: "^ffprobe version n?([0-9]{1,3}(?:\\.[0-9]{1,3}){1,2})(?:\\s|$)",
            .deno: "^deno ([0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3})(?:\\s|$)",
            .galleryDl: "^(?:gallery-dl )?([0-9]{1,3}\\.[0-9]{1,3}\\.[0-9]{1,3})$"
        ]
        let versions = ToolName.allCases.map { name in
            let tool = tools.tools[name]
            var version: String?
            if let text = tool?.version, let pattern = patterns[name],
               let regex = try? NSRegularExpression(pattern: pattern),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               let range = Range(match.range(at: 1), in: text) { version = String(text[range]) }
            return Tool(name: name.rawValue, available: tool != nil, version: version, homebrewOwned: tool?.homebrewOwned ?? false)
        }
        let report = Report(tools: versions, ejsVerified: tools.ejsVerified,
                            hardwareH264Verified: tools.videoToolboxVerified,
                            softwareH264Available: tools.encoders.contains("libx264"),
                            hdrFiltersAvailable: tools.filters.isSuperset(of: ["zscale", "tonemap"]),
                            jobCountsByStage: Dictionary(grouping: jobs, by: { $0.stage.rawValue }).mapValues(\.count),
                            childCountsByStage: Dictionary(grouping: jobs.flatMap(\.children), by: { $0.stage.rawValue }).mapValues(\.count))
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(report)
    }
}
