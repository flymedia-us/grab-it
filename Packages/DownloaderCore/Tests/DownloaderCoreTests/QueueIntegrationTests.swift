import Foundation
import Testing
@testable import DownloaderCore
private struct FixedResolver: ToolchainResolving {
    let snapshot: ToolchainSnapshot
    func resolve(_ c: ToolchainConfiguration) async -> ToolchainSnapshot { snapshot }
}
private struct FixedExtractor: MediaExtracting {
    let collection: MediaCollection
    func inspect(_ u: URL, tools: ToolchainSnapshot, authentication: AuthReference) async throws -> MediaCollection { collection }
}
private actor GalleryFixtureRunner: ProcessRunning {
    let real: ProcessRunner, image: URL, video: URL
    var downloads = 0
    init(real: ProcessRunner, image: URL, video: URL) { self.real = real; self.image = image; self.video = video }
    func run(_ r: ProcessRequest, output: ProcessOutput?) async throws -> ProcessResult {
        if r.executable.lastPathComponent == "gallery-dl" {
            let index = Int(r.arguments[r.arguments.firstIndex(of: "--range")! + 1])!
            let source = index == 2 ? video : image
            try FileManager.default.copyItem(at: source, to: r.directory!.appendingPathComponent("source.\(source.pathExtension)")); downloads += 1
            return ProcessResult(status: 0, stdout: Data(), stderr: Data(), truncated: false)
        }
        return try await real.run(r, output: output)
    }
    func cancelAll() async { await real.cancelAll() }
}
private actor FailOnceFinalizer: FileFinalizing {
    let real = FileFinalizer(); var attempts = 0
    func save(_ source: URL, to destination: URL, filename: String) async throws -> URL {
        attempts += 1
        if attempts == 2 { throw AppFailure.storage }
        return try await real.save(source, to: destination, filename: filename)
    }
}
private final class QueueTracker: @unchecked Sendable {
    let lock = NSLock(); private var current: QueueUpdate?
    func accept(_ update: QueueUpdate) { lock.withLock { current = update } }
    var update: QueueUpdate? { lock.withLock { current } }
}
@Suite struct QueueIntegrationTests {
    @Test func partialCarouselRetriesOnlyFailedChild() async throws {
        let real = ProcessRunner(); var tools = await ToolchainResolver(runner: real).resolve(.init())
        guard let ff = tools.tools[.ffmpeg]?.path else { Issue.record("Required Homebrew media tools are missing from the acceptance-test machine."); return }
        tools.tools[.galleryDl] = ToolInfo(name: .galleryDl, path: URL(fileURLWithPath: "/fixture/gallery-dl"), resolvedPath: URL(fileURLWithPath: "/fixture/gallery-dl"), version: "fixture", homebrewOwned: false, architecture: "fixture")
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let image = root.appendingPathComponent("image.png"), video = root.appendingPathComponent("video.mp4"), dest = root.appendingPathComponent("destination")
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
        _ = try await real.run(.init(ff, ["-v", "error", "-f", "lavfi", "-i", "color=c=blue:s=128x128", "-frames:v", "1", image.path]), output: nil).checked()
        _ = try await real.run(.init(ff, ["-v", "error", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=30:duration=1", "-f", "lavfi", "-i", "sine=duration=1:sample_rate=48000", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", video.path]), output: nil).checked()
        let collection = try GalleryDlAdapter.normalize(Data(contentsOf: fixture("instagram-mixed", "json")), source: URL(string: "https://instagram.com/p/fixture/")!)
        let runner = GalleryFixtureRunner(real: real, image: image, video: video), tracker = QueueTracker()
        let queue = QueueCoordinator(runner: runner, resolver: FixedResolver(snapshot: tools), extractor: FixedExtractor(collection: collection), store: JobStore(file: root.appendingPathComponent("jobs.json")), finalizer: FailOnceFinalizer(), stagingRoot: root.appendingPathComponent("staging"), changed: { tracker.accept($0) })
        let job = JobRecord(collection: collection, preferences: .init(destination: dest), selected: Set(collection.items.map(\.id)))
        try await queue.enqueue(job)
        for _ in 0..<1000 { if tracker.update?.jobs.first?.stage == .partial && tracker.update?.active == nil { break }; try await Task.sleep(for: .milliseconds(20)) }
        #expect(tracker.update?.jobs.first?.stage == .partial)
        #expect(tracker.update?.jobs.first?.children.map(\.stage) == [.completed, .failed, .completed])
        #expect(try FileManager.default.contentsOfDirectory(atPath: dest.path).count == 2)
        await queue.retry(job.id)
        for _ in 0..<1000 { if tracker.update?.jobs.first?.stage == .completed && tracker.update?.active == nil { break }; try await Task.sleep(for: .milliseconds(20)) }
        #expect(tracker.update?.jobs.first?.stage == .completed)
        #expect(await runner.downloads == 3) // Retry conversion from retained source; successful photos are untouched.
        #expect(try FileManager.default.contentsOfDirectory(atPath: dest.path).count == 3)
        #expect(tracker.update?.jobs.first?.children.allSatisfy { $0.manifest != nil } == true)
        await queue.shutdown(); #expect(real.activeCount == 0)
    }
}
