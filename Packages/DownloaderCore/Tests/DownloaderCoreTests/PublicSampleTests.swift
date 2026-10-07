import Foundation
import Testing
@testable import DownloaderCore

private final class SampleState: @unchecked Sendable {
    private let lock = NSLock()
    private var jobs: [JobRecord] = []
    private var active: UUID?
    private var lastStage: JobStage?
    func accept(_ update: QueueUpdate) {
        lock.withLock {
            jobs = update.jobs; active = update.active
            if let job = jobs.last, lastStage != job.stage {
                print("Public sample stage: \(job.stage.rawValue), \(job.children.filter { $0.stage == .completed }.count)/\(job.children.count) saved")
                lastStage = job.stage
            }
        }
    }
    func finished(_ id: UUID) -> JobRecord? {
        lock.withLock {
            guard active != id, let job = jobs.first(where: { $0.id == id }), [.completed, .failed, .partial, .cancelled, .interrupted].contains(job.stage) else { return nil }
            return job
        }
    }
}
private struct SampleResult: Codable {
    let sample: Int
    let host: String
    let mode: OutputMode
    let expectedKinds: [MediaKind]
    let stage: String
    let expectedCount: Int
    let savedCount: Int
    let errors: [String]
    let outputs: [OutputManifest]
}
@Suite(.serialized) struct PublicSampleTests {
    /// Owner-supplied links only; never enabled in CI. Evidence and media stay outside source control.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MD_SAMPLE_FILE"] != nil)) func suppliedPublicLinks() async throws {
        let environment = ProcessInfo.processInfo.environment
        let file = try #require(environment["MD_SAMPLE_FILE"])
        let directory = try #require(environment["MD_SAMPLE_DIRECTORY"])
        let root = URL(fileURLWithPath: directory)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let lines = try String(contentsOfFile: file, encoding: .utf8).split(whereSeparator: \.isNewline).map(String.init)
        let runner = ProcessRunner(), resolver = ToolchainResolver(runner: runner), tools = await resolver.resolve(.init())
        let state = SampleState()
        let queue = QueueCoordinator(runner: runner, resolver: resolver, extractor: ExtractorRouter(runner: runner), store: JobStore(file: root.appendingPathComponent("jobs.json")), stagingRoot: root.appendingPathComponent("Staging"), changed: { state.accept($0) })
        let mode: OutputMode = environment["MD_SAMPLE_MODE"] == "audio" ? .audio : .video
        let indexes = environment["MD_SAMPLE_INDEXES"].map { Set($0.split(separator: ",").compactMap { Int($0) }) }
        var results: [SampleResult] = []
        for (offset, line) in lines.enumerated() where indexes == nil || indexes!.contains(offset + 1) {
            let index = offset + 1
            let url = try SourceURL.validated(line)
            print("Public sample \(index): \(url.host ?? "web"), \(mode.rawValue)")
            do {
                let collection = try await ExtractorRouter(runner: runner).inspect(url, tools: tools, authentication: .none)
                guard collection.completenessVerified else { throw AppFailure.validation("Public collection membership is unverified.") }
                let selected = collection.items.filter { mode == .video || ($0.kind != .image && $0.hasAudio != false) }
                if selected.isEmpty {
                    #expect(mode == .audio && collection.items.allSatisfy { $0.kind == .image || $0.hasAudio == false })
                    results.append(.init(sample: index, host: url.host ?? "web", mode: mode, expectedKinds: collection.items.map(\.kind), stage: "No audio", expectedCount: 0, savedCount: 0, errors: [], outputs: []))
                } else {
                    let destination = root.appendingPathComponent("Sample-\(index)")
                    try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                    let job = JobRecord(collection: collection, preferences: .init(mode: mode, destination: destination, retainOriginals: true), selected: Set(selected.map(\.id)))
                    try await queue.enqueue(job)
                    let deadline = Date().addingTimeInterval(1200)
                    while state.finished(job.id) == nil && Date() < deadline { try await Task.sleep(for: .milliseconds(200)) }
                    guard let finished = state.finished(job.id) else { await queue.cancel(job.id); throw AppFailure.timedOut }
                    let errors = [finished.error].compactMap { $0 } + finished.children.compactMap(\.error)
                    let manifests = finished.children.compactMap(\.manifest)
                    results.append(.init(sample: index, host: url.host ?? "web", mode: mode, expectedKinds: selected.map(\.kind), stage: finished.stage.rawValue, expectedCount: selected.count, savedCount: manifests.count, errors: errors, outputs: manifests))
                    if finished.stage != .completed { Issue.record("Public sample \(index) failed: \(errors.joined(separator: "; "))") }
                    #expect(manifests.count == selected.count)
                    #expect(finished.children.map(\.index) == selected.map(\.index))
                    for manifest in manifests {
                        #expect(try Workspace.hash(manifest.url).map { String(format: "%02x", $0) }.joined() == manifest.sha256)
                        if let properties = manifest.properties {
                            #expect(properties.audio?.codec == "aac" || properties.audio == nil)
                            #expect(mode == .audio ? properties.video == nil : properties.video?.codec == "h264")
                        } else { #expect(try OutputValidator.image(manifest.url) == manifest.imageType) }
                    }
                    print("Public sample \(index) result: \(finished.stage.rawValue), \(manifests.count)/\(selected.count) saved")
                }
            } catch {
                let message = Diagnostics.redact(error.localizedDescription)
                results.append(.init(sample: index, host: url.host ?? "web", mode: mode, expectedKinds: [], stage: "Inspection failed", expectedCount: 0, savedCount: 0, errors: [message], outputs: []))
                Issue.record("Public sample \(index): \(message)")
            }
            let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(results).write(to: root.appendingPathComponent("results.json"), options: .atomic)
        }
        await queue.shutdown(); #expect(runner.activeCount == 0)
    }
}
