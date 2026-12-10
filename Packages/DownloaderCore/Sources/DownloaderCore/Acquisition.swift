import Foundation
public struct DownloadPlan: Sendable {
    public let item: MediaItem
    public let source: SourceChoice?
    public let staging: URL
    public let authentication: AuthReference
}
public struct Acquisition: Sendable {
    public let runner: any ProcessRunning
    public init(runner: any ProcessRunning) { self.runner = runner }
    public func download(collection: MediaCollection, plan: DownloadPlan, tools: ToolchainSnapshot, output: ProcessOutput? = nil) async throws -> URL {
        try PublicAccess.require(plan.authentication)
        if plan.item.kind == .image && collection.engine != .galleryDl {
            let file = plan.staging.appendingPathComponent("source.image")
            try await PublicHTTPClient().downloadImage(plan.item.sourceURL, to: file, progress: output)
            return try Workspace.contained(file, in: plan.staging)
        }
        if collection.engine == .galleryDl {
            let config = plan.staging.appendingPathComponent("gallery-config.json")
            var rawOptions: [String: Any] = ["ignoreconfig": true, "ignoreerrors": false, "plugin_dirs": [String](), "remote_components": [String](), "format": "bestvideo*+bestaudio/best", "retries": 2, "fragment_retries": 2, "skip_unavailable_fragments": false, "cachedir": false]
            if let ff = tools.tools[.ffmpeg] { rawOptions["ffmpeg_location"] = ff.path.deletingLastPathComponent().path }
            if let deno = tools.tools[.deno] { rawOptions["js_runtimes"] = ["deno": ["path": deno.path.path]] }
            let json: [String: Any] = ["extractor": ["instagram": ["videos": true, "previews": false, "audio": false], ], "downloader": ["ytdl": ["raw-options": rawOptions, "module": "yt_dlp"]]]
            try JSONSerialization.data(withJSONObject: json).write(to: config, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: config.path)
            _ = try await runner.run(.init(try tools.require(.galleryDl), ["--config-ignore", "--config", config.path, "--no-input", "--no-postprocessors", "--no-colors", "--cache-file", ":memory:", "--retries", "2", "--directory", plan.staging.path, "--filename", "source.{extension}", "--range", String(plan.item.index), "--", collection.sourceURL.absoluteString], environment: tools.environment, directory: plan.staging), output: output).checked()
            let files = try FileManager.default.contentsOfDirectory(at: plan.staging, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix("source.") && !$0.lastPathComponent.hasSuffix(".part") }
            guard files.count == 1 else { throw AppFailure.validation("Gallery download did not produce exactly one selected media file.") }
            return try Workspace.contained(files[0], in: plan.staging)
        }
        let selection = collection.items.count > 1 ? ["--playlist-items", String(plan.item.index)] : []
        let acquireURL = collection.items.count > 1 ? collection.sourceURL : plan.item.sourceURL
        let request = ProcessRequest(try tools.require(.ytDlp), EngineOptions.yt(tools, .none) + selection + ["--no-simulate", "--newline", "--progress", "--progress-delta", "0.3", "--progress-template", "download:MD_PROGRESS %(progress)j", "--progress-template", "postprocess:MD_POSTPROCESS %(progress)j", "--print", "after_move:MD_FILE %(filepath)j", "--merge-output-format", "mkv", "-f", plan.source?.selector ?? "bv*+ba/b", "-o", plan.staging.appendingPathComponent("source.%(ext)s").path, "--", acquireURL.absoluteString], environment: tools.environment, directory: plan.staging)
        var result = try await runner.run(request, output: output)
        if result.status != 0 {
            // One bounded fresh extraction/download attempt, using exactly the same
            // format choice and staging. No stderr parsing or lower-quality fallback.
            try Task.checkCancellation()
            output?(.stdout, Data("\nMD_RETRY {}\n".utf8))
            try await Task.sleep(for: .seconds(1))
            result = try await runner.run(request, output: output)
        }
        _ = try YtDlpAdapter.checked(result)
        let lines = result.text.split(separator: "\n").filter { $0.hasPrefix("MD_FILE ") }
        guard lines.count == 1, let line = lines.first, let path = try JSONSerialization.jsonObject(with: Data(line.dropFirst(8).utf8), options: .fragmentsAllowed) as? String else { throw AppFailure.validation("Download did not provide a machine-readable final path.") }
        return try Workspace.contained(URL(fileURLWithPath: path), in: plan.staging)
    }
}
/// Frames complete lines as bytes before UTF-8 decoding, preserving split multibyte characters.
public final class MachineProgressParser: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = Data()
    private let duration: Double?
    private let receive: @Sendable (Double?) -> Void
    private let stage: (@Sendable (JobStage) -> Void)?
    public init(duration: Double? = nil, stage: (@Sendable (JobStage) -> Void)? = nil, receive: @escaping @Sendable (Double?) -> Void) { self.duration = duration; self.stage = stage; self.receive = receive }
    public func accept(_ channel: ProcessChannel, _ data: Data) {
        guard channel == .stdout else { return }
        lock.withLock {
            pending.append(data)
            if pending.count > 256 * 1024 { pending.removeAll(); return }
            while let end = pending.firstIndex(of: 10) {
                let bytes = pending.prefix(upTo: end); let line = String(decoding: bytes, as: UTF8.self)
                pending.removeSubrange(...end)
                if line.hasPrefix("MD_PROGRESS "), let j = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(12).utf8)) as? [String: Any] {
                    if let done = j["downloaded_bytes"] as? Double, let total = (j["total_bytes"] as? Double) ?? (j["total_bytes_estimate"] as? Double), total > 0 { receive(min(1, max(0, done/total))) }
                    else { receive(nil) }
                } else if line == "MD_RETRY {}" {
                    stage?(.downloading); receive(nil)
                } else if line.hasPrefix("MD_POSTPROCESS "), let j = try? JSONSerialization.jsonObject(with: Data(line.dropFirst(15).utf8)) as? [String: Any], j["status"] as? String == "started" {
                    stage?(.merging)
                } else if line.hasPrefix("out_time_us="), let time = Double(line.dropFirst(12)), let duration, duration > 0 { receive(min(1, max(0, time / 1_000_000 / duration))) }
            }
        }
    }
}
