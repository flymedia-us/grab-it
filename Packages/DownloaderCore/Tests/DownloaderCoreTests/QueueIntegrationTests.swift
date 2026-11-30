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
    private var starts: [UUID] = []
    func accept(_ update: QueueUpdate) { lock.withLock {
        if let id = update.active, current?.active != id { starts.append(id) }
        current = update
    } }
    var update: QueueUpdate? { lock.withLock { current } }
    var startedJobs: [UUID] { lock.withLock { starts } }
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
private actor PreviewExtractor: MediaExtracting {
    private let holdAll: Bool
    private var released: Set<String> = []
    var calls: [URL] = [], cancelled: Set<String> = []
    var running = 0, peak = 0
    init(holdAll: Bool = false) { self.holdAll = holdAll }
    func release(_ path: String) { released.insert(path) }
    func inspect(_ url: URL, tools: ToolchainSnapshot, authentication: AuthReference) async throws -> MediaCollection {
        calls.append(url); running += 1; peak = max(peak, running)
        defer { running -= 1 }
        do {
            while (holdAll || url.path == "/1") && !released.contains(url.path) {
                try await Task.sleep(for: .milliseconds(10))
            }
            try await Task.sleep(for: .milliseconds(20))
        } catch is CancellationError { cancelled.insert(url.path); throw CancellationError() }
        if url.path == "/1" { throw AppFailure.unsupported("Fixture active job finished") }
        let item = MediaItem(id: url.lastPathComponent, index: 1, kind: .video, title: "Preview", sourceURL: url,
                             thumbnail: URL(string: "https://example.invalid/preview.png"), duration: 95,
                             variants: [.init(id: "1080", width: 1920, height: 1080, videoCodec: "h264", audioCodec: "aac", estimatedBytes: 1_000_000)], hasAudio: true)
        return MediaCollection(sourceURL: url, id: item.id, title: "Title \(item.id) · lookup \(calls.filter { $0 == url }.count)", site: "Preview fixture", items: [item], completenessVerified: true)
    }
}
@Suite struct QueueIntegrationTests {
    @Test func waitingMetadataIsConcurrentPersistedAndRefreshedBeforeFIFOExecution() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let extractor = PreviewExtractor(), tracker = QueueTracker(), runner = ProcessRunner()
        let store = JobStore(file: root.appendingPathComponent("jobs.json"))
        let queue = QueueCoordinator(runner: runner, resolver: FixedResolver(snapshot: .init()), extractor: extractor, store: store, stagingRoot: root.appendingPathComponent("staging"), changed: { tracker.accept($0) })
        let jobs = (1...5).map { JobRecord(sourceURL: URL(string: "https://example.invalid/\($0)")!, preferences: prefs(1080)) }
        for job in jobs { try await queue.enqueue(job) }
        for _ in 0..<200 {
            if tracker.update?.jobs.dropFirst().allSatisfy({ $0.metadataState == .ready }) == true { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        let waiting = try #require(tracker.update?.jobs.dropFirst())
        #expect(waiting.count == 4)
        #expect(waiting.allSatisfy { $0.stage == .waiting && $0.startedAt == nil && $0.metadataState == .ready })
        #expect(waiting.allSatisfy { $0.thumbnail != nil && $0.mediaDuration == 95 && $0.estimatedBytes == 1_000_000 })
        #expect(waiting.allSatisfy { $0.selectionPending == true && $0.children.allSatisfy { $0.stage == .waiting && $0.output == nil } })
        #expect(tracker.update?.active == jobs[0].id)
        #expect(await extractor.peak <= 3) // One active inspection and at most two background lookups.
        #expect(runner.activeCount == 0)
        let stored = try await store.load()
        #expect(stored.dropFirst().allSatisfy { $0.metadataState == .ready && $0.mediaDuration == 95 })
        await extractor.release("/1")
        for _ in 0..<200 {
            if tracker.update?.active == nil && tracker.update?.jobs.allSatisfy({ $0.stage == .failed }) == true { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(tracker.startedJobs == jobs.map(\.id))
        #expect(tracker.update?.jobs.dropFirst().allSatisfy { $0.title.hasSuffix("lookup 2") } == true)
        await queue.shutdown()
    }

    @Test func cancelledLookupsFreeSlotsAndShutdownStopsAllMetadataWork() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let extractor = PreviewExtractor(holdAll: true), tracker = QueueTracker()
        let queue = QueueCoordinator(runner: ProcessRunner(), resolver: FixedResolver(snapshot: .init()), extractor: extractor, store: JobStore(file: root.appendingPathComponent("jobs.json")), stagingRoot: root.appendingPathComponent("staging"), changed: { tracker.accept($0) })
        let jobs = (1...4).map { JobRecord(sourceURL: URL(string: "https://example.invalid/\($0)")!, preferences: prefs()) }
        for job in jobs { try await queue.enqueue(job) }
        for _ in 0..<200 where await extractor.running < 3 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(Set(await extractor.calls.map(\.path)) == Set(["/1", "/2", "/3"]))
        await queue.cancel(jobs[1].id)
        for _ in 0..<200 where await extractor.calls.count < 4 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await extractor.cancelled.contains("/2"))
        #expect(await extractor.calls.contains(jobs[3].sourceURL))
        #expect(tracker.update?.jobs[1].stage == .cancelled)
        #expect(tracker.update?.jobs[1].metadataState == nil)
        #expect(tracker.update?.jobs[1].children.isEmpty == true)
        await queue.shutdown()
        #expect(await extractor.running == 0)
        #expect(await extractor.peak <= 3)
        #expect(tracker.update?.active == nil)
        #expect(tracker.update?.jobs.allSatisfy { $0.metadataState != .loading } == true)
    }

    @Test func restoringQueueRestartsInterruptedMetadataLookup() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let extractor = PreviewExtractor(), tracker = QueueTracker(), store = JobStore(file: root.appendingPathComponent("jobs.json"))
        var jobs = (1...2).map { JobRecord(sourceURL: URL(string: "https://example.invalid/\($0)")!, preferences: prefs()) }
        jobs[1].metadataState = .loading
        try await store.save(jobs)
        let queue = QueueCoordinator(runner: ProcessRunner(), resolver: FixedResolver(snapshot: .init()), extractor: extractor, store: store, stagingRoot: root.appendingPathComponent("staging"), changed: { tracker.accept($0) })
        try await queue.restore()
        for _ in 0..<200 {
            if tracker.update?.jobs.last?.metadataState == .ready { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(tracker.update?.jobs.last?.metadataState == .ready)
        #expect(tracker.update?.jobs.last?.stage == .waiting)
        #expect(tracker.update?.jobs.last?.startedAt == nil)
        await queue.shutdown()
    }

    @Test func directSubmissionsWaitInFIFOOrderAndCanRetryInspection() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let extractor = GatedExtractor(), tracker = QueueTracker(), runner = ProcessRunner()
        let queue = QueueCoordinator(runner: runner, resolver: FixedResolver(snapshot: .init()), extractor: extractor, store: JobStore(file: root.appendingPathComponent("jobs.json")), stagingRoot: root.appendingPathComponent("staging"), changed: { tracker.accept($0) })
        let urls = (1...3).map { URL(string: "https://example.invalid/\($0)")! }
        let jobs = urls.map { JobRecord(sourceURL: $0, preferences: prefs(1080)) }
        try await queue.enqueue(jobs[0])
        for _ in 0..<100 where await extractor.calls.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        try await queue.enqueue(jobs[1]); try await queue.enqueue(jobs[2])
        for _ in 0..<200 {
            if tracker.update?.jobs.dropFirst().allSatisfy({ $0.metadataState == .unavailable }) == true { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await extractor.calls.first == urls[0])
        #expect(Set(await extractor.calls.dropFirst()) == Set(urls.dropFirst()))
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
        let calls = await extractor.calls
        #expect(calls.suffix(2) == urls.suffix(2))
        #expect(tracker.startedJobs == jobs.map(\.id))
        #expect(tracker.update?.jobs.allSatisfy { $0.stage == .failed && $0.selectionPending == true } == true)
        await queue.retry(jobs[0].id)
        for _ in 0..<200 {
            if await extractor.calls.count == calls.count + 1 && tracker.update?.active == nil { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await extractor.calls.last == urls[0])
        #expect(await extractor.calls.count == calls.count + 1)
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

    @Test func clearFinishedAndRemoveAreSafeWhileActiveJobRuns() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let extractor = PreviewExtractor(holdAll: true), tracker = QueueTracker()
        let store = JobStore(file: root.appendingPathComponent("jobs.json"))
        var completed = JobRecord(sourceURL: URL(string: "https://example.invalid/done")!, preferences: prefs())
        completed.stage = .completed
        var failed = JobRecord(sourceURL: URL(string: "https://example.invalid/failed")!, preferences: prefs())
        failed.stage = .failed
        try await store.save([completed, failed])

        let queue = QueueCoordinator(runner: ProcessRunner(), resolver: FixedResolver(snapshot: .init()), extractor: extractor, store: store, stagingRoot: root.appendingPathComponent("staging"), changed: { tracker.accept($0) })
        try await queue.restore()
        let running = JobRecord(sourceURL: URL(string: "https://example.invalid/1")!, preferences: prefs())
        try await queue.enqueue(running)
        for _ in 0..<200 where tracker.update?.active != running.id { try await Task.sleep(for: .milliseconds(10)) }

        // Remove individual finished job before the active job, then clear remaining finished jobs while active job is running.
        await queue.remove(completed.id)
        #expect(tracker.update?.jobs.map(\.id) == [failed.id, running.id])
        await queue.clearFinished()
        #expect(tracker.update?.jobs.map(\.id) == [running.id])
        #expect(tracker.update?.active == running.id)

        // Release active job and verify it completes its transition cleanly without index-out-of-bounds.
        await extractor.release("/1")
        for _ in 0..<200 where tracker.update?.active != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(tracker.update?.jobs.map(\.id) == [running.id])
        #expect(tracker.update?.jobs.first?.stage == .failed)
        await queue.shutdown()
    }
}
