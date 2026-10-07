import Foundation
public struct QueueUpdate: Sendable { public let jobs: [JobRecord]; public let active: UUID?; public let progress: Double?; public let persistenceError: String? }
public actor QueueCoordinator {
    private let runner: any ProcessRunning
    private let resolver: any ToolchainResolving
    private let extractor: any MediaExtracting
    private let store: any JobPersisting
    private let finalizer: any FileFinalizing
    private let root: URL
    private let changed: @Sendable (QueueUpdate) -> Void
    private var jobs: [JobRecord] = []
    private var active: UUID?
    private var work: Task<Void, Never>?
    private var progress: Double?
    private var persistenceError: String?
    private var stopping = false
    private var configuration: ToolchainConfiguration
    public init(runner: any ProcessRunning, resolver: any ToolchainResolving, extractor: any MediaExtracting, store: any JobPersisting, finalizer: any FileFinalizing = FileFinalizer(), stagingRoot: URL, configuration: ToolchainConfiguration = .init(), changed: @escaping @Sendable (QueueUpdate) -> Void) {
        self.runner = runner; self.resolver = resolver; self.extractor = extractor; self.store = store; self.finalizer = finalizer; root = stagingRoot; self.configuration = configuration; self.changed = changed
    }
    public func restore() async throws { jobs = try await store.load(); await publish(); schedule() }
    public func configure(_ c: ToolchainConfiguration) { configuration = c }
    public func enqueue(_ job: JobRecord) async throws {
        guard jobs.count < 100, !job.children.isEmpty || job.selectionPending == true else { throw AppFailure.validation("Select media, or clear finished queue history (100 job limit).") }
        jobs.append(job)
        do { try await store.save(jobs) } catch { jobs.removeLast(); throw error }
        await publish(); schedule()
    }
    public func retry(_ id: UUID) async {
        guard let i = jobs.firstIndex(where: { $0.id == id }), active != id else { return }
        for c in jobs[i].children.indices where jobs[i].children[c].stage != .completed { jobs[i].children[c].stage = .waiting; jobs[i].children[c].error = nil }
        jobs[i].stage = .waiting; jobs[i].error = nil; await publish(); schedule()
    }
    public func clearFinished() async {
        guard active == nil else { return }
        jobs.removeAll { [.completed, .failed, .cancelled, .partial, .interrupted].contains($0.stage) && $0.id != active }
        await publish()
    }
    public func cleanup(_ id: UUID) throws {
        guard active != id else { throw AppFailure.process("Cancel the job before cleaning its staging files.") }
        let directory = root.appendingPathComponent(id.uuidString)
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
    }
    public func cancel(_ id: UUID) async {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        if active == id { work?.cancel() }
        else { jobs[i].stage = .cancelled; for c in jobs[i].children.indices where jobs[i].children[c].stage != .completed { jobs[i].children[c].stage = .cancelled }; await publish() }
    }
    public func shutdown() async {
        stopping = true; work?.cancel()
        await runner.cancelAll()
        await work?.value
        await publish()
    }
    private func schedule() {
        guard !stopping, work == nil, let job = jobs.first(where: { $0.stage == .waiting }) else { return }
        active = job.id
        work = Task { await self.execute(job.id); self.finished() }
    }
    private func finished() { active = nil; work = nil; progress = nil; changed(.init(jobs: jobs, active: nil, progress: nil, persistenceError: persistenceError)); schedule() }
    private func publish() async {
        do { try await store.save(jobs); persistenceError = nil } catch { persistenceError = "Queue could not be saved: \(error.localizedDescription)" }
        changed(.init(jobs: jobs, active: active, progress: progress, persistenceError: persistenceError))
    }
    private func stage(_ id: UUID, child: Int?, _ stage: JobStage) async {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        jobs[i].stage = stage; if let child { jobs[i].children[child].stage = stage }; progress = nil; await publish()
    }
    private func engineStage(_ id: UUID, child: Int, _ next: JobStage) async {
        guard active == id, let job = jobs.first(where: { $0.id == id }), [.downloading, .merging].contains(job.children[child].stage) else { return }
        await stage(id, child: child, next)
    }
    private func reportProgress(_ value: Double?, id: UUID, expectedStage: JobStage) { guard active == id, jobs.first(where: { $0.id == id })?.stage == expectedStage else { return }; progress = value; changed(.init(jobs: jobs, active: active, progress: value, persistenceError: persistenceError)) }
    private func execute(_ id: UUID) async {
        guard let jobIndex = jobs.firstIndex(where: { $0.id == id }) else { return }
        let attemptStarted = Date()
        jobs[jobIndex].startedAt = attemptStarted
        jobs[jobIndex].completedAt = nil
        var snapshot = jobs[jobIndex]
        do {
            try Task.checkCancellation()
            let tools = await resolver.resolve(configuration)
            try Task.checkCancellation()
            await stage(id, child: nil, .inspecting)
            let collection = try await extractor.inspect(snapshot.sourceURL, tools: tools, authentication: snapshot.preferences.authentication)
            guard collection.completenessVerified else { throw AppFailure.validation("Extractor could not verify the post's complete public item list. Retry later or update tools before downloading.") }
            if snapshot.selectionPending == true {
                let selected = Set(collection.items.filter { snapshot.preferences.mode == .video || ($0.kind != .image && $0.hasAudio != false) }.map(\.id))
                guard !selected.isEmpty else { throw AppFailure.unsupported("No media is available for this output mode. Choose Video to save photos or media without audio.") }
                jobs[jobIndex].children = JobRecord(collection: collection, preferences: snapshot.preferences, selected: selected).children
                jobs[jobIndex].selectionPending = false
            }
            jobs[jobIndex].title = collection.title
            jobs[jobIndex].site = collection.site
            jobs[jobIndex].collectionItemCount = collection.items.count
            if let preview = collection.items.first(where: { item in jobs[jobIndex].children.contains { $0.id == item.id } }) {
                jobs[jobIndex].thumbnail = preview.thumbnail
                jobs[jobIndex].mediaKind = preview.kind
            }
            for c in jobs[jobIndex].children.indices {
                if let item = collection.items.first(where: { $0.id == jobs[jobIndex].children[c].id }) {
                    jobs[jobIndex].children[c].estimatedBytes = StorageEstimate.bytes(for: item, preferences: snapshot.preferences)
                    jobs[jobIndex].children[c].duration = item.duration
                }
            }
            snapshot = jobs[jobIndex]
            await publish()
            for c in snapshot.children.indices where snapshot.children[c].stage != .completed {
                try Task.checkCancellation()
                do {
                    guard let item = collection.items.first(where: { $0.id == snapshot.children[c].id && $0.index == snapshot.children[c].index }) else { throw AppFailure.validation("This post's selected item identity changed. Inspect it again.") }
                    let workspace = try Workspace.create(root: root, job: id, item: item.id)
                    let receipt = workspace.appendingPathComponent("finalized.json")
                    if let data = try? Data(contentsOf: receipt), let manifest = try? JSONDecoder().decode(OutputManifest.self, from: data),
                       manifest.url.deletingLastPathComponent().resolvingSymlinksInPath() == snapshot.preferences.destination.resolvingSymlinksInPath(),
                       let hash = try? Workspace.hash(manifest.url), hash.map({ String(format: "%02x", $0) }).joined() == manifest.sha256 {
                        jobs[jobIndex].children[c].output = manifest.url; jobs[jobIndex].children[c].manifest = manifest; jobs[jobIndex].children[c].stage = .completed
                        await publish(); continue
                    }
                    let source: URL
                    if let retained = snapshot.children[c].retainedSource, FileManager.default.fileExists(atPath: retained.path) {
                        source = try Workspace.contained(retained, in: workspace)
                    } else {
                        await stage(id, child: c, .downloading)
                        let choice = item.kind == .image || collection.engine == .galleryDl ? nil : try SourcePlanner.choose(item, preferences: snapshot.preferences)
                        let parser = MachineProgressParser(stage: { stage in Task { await self.engineStage(id, child: c, stage) } }) { value in Task { await self.reportProgress(value, id: id, expectedStage: .downloading) } }
                        source = try await Acquisition(runner: runner).download(collection: collection, plan: .init(item: item, source: choice, staging: workspace, authentication: snapshot.preferences.authentication), tools: tools, output: { channel, data in parser.accept(channel, data) })
                        jobs[jobIndex].children[c].retainedSource = source; await publish()
                    }
                    try Task.checkCancellation()
                    let output: URL, ext: String, validated: ProbeResult?
                    await stage(id, child: c, .checking)
                    if item.kind == .image {
                        guard snapshot.preferences.mode == .video else { throw AppFailure.unsupported("Images have no audio.") }
                        ext = try OutputValidator.image(source); output = source; validated = nil
                    } else {
                        let probe = try await MediaProbe(runner: runner).probe(source, tools: tools)
                        if item.hasAudio == true && probe.audio == nil { throw AppFailure.validation("The acquired file is missing the source's audio. Source retained; retry acquisition.") }
                        let plan = try OutputPlanner.plan(probe, preferences: snapshot.preferences, tools: tools)
                        ext = plan.fileExtension; output = workspace.appendingPathComponent("export.\(ext)")
                        await stage(id, child: c, plan.requiresEncoding ? .converting : .merging)
                        let parser = MachineProgressParser(duration: probe.effectiveDuration) { value in Task { await self.reportProgress(value, id: id, expectedStage: plan.requiresEncoding ? .converting : .merging) } }
                        try await Transcoder(runner: runner).convert(source, output: output, plan: plan, tools: tools, progress: { channel, data in parser.accept(channel, data) })
                        await stage(id, child: c, .checking)
                        validated = try await OutputValidator(runner: runner).media(output, source: probe, plan: plan, preferences: snapshot.preferences, tools: tools)
                    }
                    try Task.checkCancellation()
                    await stage(id, child: c, .saving)
                    let filename = Workspace.outputFilename(title: collection.title, sourceID: collection.id, index: item.index, extension: ext)
                    let saved = try await finalizer.save(output, to: snapshot.preferences.destination, filename: filename)
                    let manifest = OutputManifest(url: saved, size: Int64(try saved.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0), sha256: try Workspace.hash(saved).map { String(format: "%02x", $0) }.joined(), properties: validated, imageType: item.kind == .image ? ext : nil)
                    try JSONEncoder().encode(manifest).write(to: receipt, options: .atomic)
                    jobs[jobIndex].children[c].manifest = manifest
                    jobs[jobIndex].children[c].output = saved
                    jobs[jobIndex].children[c].stage = .completed; jobs[jobIndex].children[c].error = nil
                    // Persist the actual destination path before deleting recoverable source data.
                    await publish()
                    if persistenceError == nil && !snapshot.preferences.retainOriginals { try? FileManager.default.removeItem(at: workspace); jobs[jobIndex].children[c].retainedSource = nil }
                    await publish()
                } catch is CancellationError { throw CancellationError() }
                catch {
                    jobs[jobIndex].children[c].stage = .failed; jobs[jobIndex].children[c].error = Diagnostics.redact(error.localizedDescription); await publish()
                }
            }
            let completed = jobs[jobIndex].children.filter { $0.stage == .completed }.count
            jobs[jobIndex].stage = completed == jobs[jobIndex].children.count ? .completed : completed > 0 ? .partial : .failed
        } catch is CancellationError {
            for c in jobs[jobIndex].children.indices where jobs[jobIndex].children[c].stage != .completed { jobs[jobIndex].children[c].stage = .cancelled }
            jobs[jobIndex].stage = jobs[jobIndex].children.contains { $0.stage == .completed } ? .partial : .cancelled
        } catch { jobs[jobIndex].stage = jobs[jobIndex].children.contains { $0.stage == .completed } ? .partial : .failed; jobs[jobIndex].error = Diagnostics.redact(error.localizedDescription) }
        jobs[jobIndex].elapsedSeconds = (jobs[jobIndex].elapsedSeconds ?? 0) + max(0, Date().timeIntervalSince(attemptStarted))
        if jobs[jobIndex].stage == .completed { jobs[jobIndex].completedAt = Date() }
        await publish()
    }
}
