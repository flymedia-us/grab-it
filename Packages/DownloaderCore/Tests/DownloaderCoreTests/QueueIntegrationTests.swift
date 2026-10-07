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
private actor GatedExtractor: MediaExtracting {
    var calls: [URL] = []
    private var gate: CheckedContinuation<Void, Never>?
    func inspect(_ url: URL, tools: ToolchainSnapshot, authentication: AuthReference) async throws -> MediaCollection {
        calls.append(url)
        if calls.count == 1 { await withCheckedContinuation { gate = $0 } }
        throw AppFailure.unsupported("Fixture inspection failure")
    }
    func release() { gate?.resume(); gate = nil }
}
@Suite struct QueueIntegrationTests {
    @Test func directSubmissionsWaitInFIFOOrderAndCanRetryInspection() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let extractor = GatedExtractor(), tracker = QueueTracker(), runner = ProcessRunner()
        let queue = QueueCoordinator(runner: runner, resolver: FixedResolver(snapshot: .init()), extractor: extractor, store: JobStore(file: root.appendingPathComponent("jobs.json")), stagingRoot: root.appendingPathComponent("staging"), changed: { tracker.accept($0) })
        let urls = (1...3).map { URL(string: "https://example.invalid/\($0)")! }
        let jobs = urls.map { JobRecord(sourceURL: $0, preferences: prefs(1080)) }
        try await queue.enqueue(jobs[0])
        for _ in 0..<100 where await extractor.calls.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        try await queue.enqueue(jobs[1]); try await queue.enqueue(jobs[2])
        #expect(await extractor.calls == [urls[0]])
        #expect(tracker.update?.jobs.map(\.stage) == [.inspecting, .waiting, .waiting])
        #expect(tracker.update?.jobs.map(\.id) == jobs.map(\.id))
        #expect(tracker.update?.jobs.first?.startedAt != nil)
        #expect(tracker.update?.jobs.dropFirst().allSatisfy { $0.startedAt == nil } == true)
        #expect(tracker.update?.jobs.allSatisfy { $0.preferences.resolutionCap == 1080 } == true)
        await extractor.release()
        for _ in 0..<200 {
            if tracker.update?.jobs.allSatisfy({ $0.stage == .failed }) == true && tracker.update?.active == nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await extractor.calls == urls)
        #expect(tracker.update?.jobs.allSatisfy { $0.stage == .failed && $0.selectionPending == true } == true)
        await queue.retry(jobs[0].id)
        for _ in 0..<200 {
            if await extractor.calls.count == 4 && tracker.update?.active == nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await extractor.calls == urls + [urls[0]])
        await queue.shutdown()
    }

    @Test func directSubmissionAutomaticallySelectsAndSavesImages() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let image = root.appendingPathComponent("fixture.png"), dest = root.appendingPathComponent("exports")
        let bytes = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+afo0AAAAASUVORK5CYII="))
        try bytes.write(to: image); try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        #expect(try OutputValidator.image(image) == "png")
        let url = URL(string: "https://instagram.com/p/fixture/")!
        let thumbnail = URL(string: "https://example.invalid/preview.png")!
        let items = [1, 3].map { MediaItem(id: "photo-\($0)", index: $0, kind: .image, title: "Photo", sourceURL: url, thumbnail: thumbnail, hasAudio: false) }
        let collection = MediaCollection(sourceURL: url, id: "post", title: "Photos", site: "Fixture", items: items, completenessVerified: true, engine: .galleryDl)
        var tools = ToolchainSnapshot()
        tools.tools[.galleryDl] = ToolInfo(name: .galleryDl, path: URL(fileURLWithPath: "/fixture/gallery-dl"), resolvedPath: URL(fileURLWithPath: "/fixture/gallery-dl"), version: "fixture", homebrewOwned: false, architecture: "fixture")
        let runner = GalleryFixtureRunner(real: ProcessRunner(), image: image, video: image), tracker = QueueTracker()
        let queue = QueueCoordinator(runner: runner, resolver: FixedResolver(snapshot: tools), extractor: FixedExtractor(collection: collection), store: JobStore(file: root.appendingPathComponent("jobs.json")), stagingRoot: root.appendingPathComponent("staging"), changed: { tracker.accept($0) })
        try await queue.enqueue(JobRecord(sourceURL: url, preferences: .init(destination: dest)))
        for _ in 0..<200 {
            if tracker.update?.jobs.first?.stage == .completed && tracker.update?.active == nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let result = try #require(tracker.update?.jobs.first)
        #expect(result.stage == .completed)
        #expect(result.title == "Photos")
        #expect(result.thumbnail == thumbnail)
        #expect(result.site == "Fixture")
        #expect(result.previewKind == .image)
        #expect(result.elapsedSeconds ?? 0 > 0)
        #expect(try #require(result.completedAt) >= #require(result.startedAt))
        #expect(result.selectionPending == false)
        #expect(result.children.map(\.id) == ["photo-1", "photo-3"])
        #expect(result.estimatedBytes == 10_000_000)
        #expect(result.savedBytes == Int64(bytes.count * 2))
        #expect(await runner.downloads == 2)
        let restored = try #require(try await JobStore(file: root.appendingPathComponent("jobs.json")).load().first)
        #expect(restored.thumbnail == thumbnail)
        #expect(restored.completedAt == result.completedAt)
        #expect(restored.elapsedSeconds == result.elapsedSeconds)
        await queue.shutdown()

        let audioTracker = QueueTracker()
        let audioQueue = QueueCoordinator(runner: runner, resolver: FixedResolver(snapshot: tools), extractor: FixedExtractor(collection: collection), store: JobStore(file: root.appendingPathComponent("audio-jobs.json")), stagingRoot: root.appendingPathComponent("audio-staging"), changed: { audioTracker.accept($0) })
        try await audioQueue.enqueue(JobRecord(sourceURL: url, preferences: .init(mode: .audio, destination: dest)))
        for _ in 0..<200 {
            if audioTracker.update?.jobs.first?.stage == .failed && audioTracker.update?.active == nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(audioTracker.update?.jobs.first?.stage == .failed)
        #expect(audioTracker.update?.jobs.first?.error?.contains("Choose Video") == true)
        #expect(await runner.downloads == 2)
        await audioQueue.shutdown()
    }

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
