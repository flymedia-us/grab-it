import Foundation

public struct QueueUpdate: Sendable {
    public let jobs: [JobRecord]
    public let active: UUID?
    public let progress: Double?
    public let persistenceError: String?
}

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
    private var metadataWork: [UUID: Task<Void, Never>] = [:]
    private var progress: Double?
    private var persistenceError: String?
    private var stopping = false
    private var configuration: ToolchainConfiguration
    private var metadataTools: ToolchainSnapshot?

    public init(
        runner: any ProcessRunning,
        resolver: any ToolchainResolving,
        extractor: any MediaExtracting,
        store: any JobPersisting,
        finalizer: any FileFinalizing = FileFinalizer(),
        stagingRoot: URL,
        configuration: ToolchainConfiguration = .init(),
        changed: @escaping @Sendable (QueueUpdate) -> Void
    ) {
        self.runner = runner
        self.resolver = resolver
        self.extractor = extractor
        self.store = store
        self.finalizer = finalizer
        self.root = stagingRoot
        self.configuration = configuration
        self.changed = changed
    }

    public func restore() async throws {
        jobs = try await store.load()
        for i in jobs.indices where jobs[i].metadataState == .loading {
            jobs[i].metadataState = nil
        }
        await publish()
        schedule()
    }

    public func configure(_ c: ToolchainConfiguration, tools: ToolchainSnapshot? = nil) {
        configuration = c
        metadataTools = tools
    }

    public func enqueue(_ job: JobRecord) async throws {
        guard jobs.count < 100, !job.children.isEmpty || job.selectionPending == true else {
            throw AppFailure.validation("Select media, or clear finished queue history (100 job limit).")
        }
        jobs.append(job)
        do {
            try await store.save(jobs)
        } catch {
            jobs.removeLast()
            throw error
        }
        await publish()
        schedule()
    }

    public func retry(_ id: UUID) async {
        guard let i = jobIndex(for: id), active != id else { return }
        for c in jobs[i].children.indices where jobs[i].children[c].stage != .completed {
            jobs[i].children[c].stage = .waiting
            jobs[i].children[c].error = nil
        }
        jobs[i].stage = .waiting
        jobs[i].error = nil
        if jobs[i].metadataState == .unavailable {
            jobs[i].metadataState = nil
        }
        await publish()
        schedule()
    }

    public func clearFinished() async {
        let removedIDs = Set(jobs.filter { $0.isTerminal && $0.id != active }.map(\.id))
        guard !removedIDs.isEmpty else { return }
        for id in removedIDs {
            metadataWork[id]?.cancel()
            metadataWork[id] = nil
        }
        jobs.removeAll { removedIDs.contains($0.id) }
        await publish()
        scheduleMetadata()
    }

    public func remove(_ id: UUID) async {
        guard active != id else { return }
        guard jobIndex(for: id) != nil else { return }
        metadataWork[id]?.cancel()
        metadataWork[id] = nil
        jobs.removeAll { $0.id == id }
        await publish()
        scheduleMetadata()
    }

    public func cleanup(_ id: UUID) async throws {
        guard active != id else {
            throw AppFailure.process("Cancel the job before cleaning its staging files.")
        }
        let directory = root.appendingPathComponent(id.uuidString)
        if FileManager.default.fileExists(atPath: directory.path) {
            try FileManager.default.removeItem(at: directory)
        }
        if let i = jobIndex(for: id) {
            for c in jobs[i].children.indices {
                jobs[i].children[c].retainedSource = nil
            }
            await publish()
        }
    }

    public func cancel(_ id: UUID) async {
        guard let i = jobIndex(for: id) else { return }
        if active == id {
            work?.cancel()
        } else {
            metadataWork[id]?.cancel()
            if jobs[i].metadataState == .loading {
                jobs[i].metadataState = nil
            }
            jobs[i].stage = .cancelled
            for c in jobs[i].children.indices where jobs[i].children[c].stage != .completed {
                jobs[i].children[c].stage = .cancelled
            }
            await publish()
        }
    }

    public func shutdown() async {
        stopping = true
        work?.cancel()
        let lookups = Array(metadataWork.values)
        for task in lookups {
            task.cancel()
        }
        await runner.cancelAll()
        await work?.value
        for task in lookups {
            await task.value
        }
        await publish()
    }

    // MARK: - Scheduling & State Helpers

    private func jobIndex(for id: UUID) -> Int? {
        jobs.firstIndex { $0.id == id }
    }

    private func mutateJob(_ id: UUID, _ body: (inout JobRecord) -> Void) {
        guard let index = jobIndex(for: id) else { return }
        body(&jobs[index])
    }

    private func schedule() {
        guard !stopping else { return }
        if work == nil, let job = jobs.first(where: { $0.stage == .waiting }) {
            active = job.id
            metadataWork[job.id]?.cancel()
            work = Task {
                await self.execute(job.id)
                self.finished()
            }
        }
        scheduleMetadata()
    }

    private func scheduleMetadata() {
        guard !stopping else { return }
        for job in jobs where metadataWork.count < 2
            && job.stage == .waiting
            && job.id != active
            && job.metadataState == nil
            && metadataWork[job.id] == nil
        {
            metadataWork[job.id] = Task { await self.loadMetadata(job.id) }
        }
    }

    private func loadMetadata(_ id: UUID) async {
        defer {
            metadataWork[id] = nil
            scheduleMetadata()
        }
        guard let i = jobIndex(for: id), active != id, jobs[i].stage == .waiting else { return }
        let snapshot = jobs[i]
        jobs[i].metadataState = .loading
        await publish()
        do {
            try Task.checkCancellation()
            let tools: ToolchainSnapshot
            if let cached = metadataTools {
                tools = cached
            } else {
                tools = await resolver.resolve(configuration)
            }
            try Task.checkCancellation()
            let collection = try await extractor.inspect(
                snapshot.sourceURL,
                tools: tools,
                authentication: snapshot.preferences.authentication
            )
            try Task.checkCancellation()
            guard collection.completenessVerified else {
                throw AppFailure.validation("Incomplete metadata")
            }
            guard let current = jobIndex(for: id), active != id, jobs[current].stage == .waiting else { return }
            applyMetadata(collection, at: current, resolveSelection: false)
            await publish()
        } catch is CancellationError {
            if let current = jobIndex(for: id), active != id, jobs[current].metadataState == .loading {
                jobs[current].metadataState = nil
                await publish()
            }
        } catch {
            guard let current = jobIndex(for: id), active != id, jobs[current].stage == .waiting else { return }
            jobs[current].metadataState = .unavailable
            await publish()
        }
    }

    private func applyMetadata(_ collection: MediaCollection, at index: Int, resolveSelection: Bool) {
        let preferences = jobs[index].preferences
        if jobs[index].selectionPending == true {
            let selected = Set(
                collection.items
                    .filter { preferences.mode == .video || ($0.kind != .image && $0.hasAudio != false) }
                    .map(\.id)
            )
            jobs[index].children = JobRecord(collection: collection, preferences: preferences, selected: selected).children
            if resolveSelection {
                jobs[index].selectionPending = false
            }
        }
        jobs[index].title = collection.title
        jobs[index].site = collection.site
        jobs[index].collectionItemCount = collection.items.count
        jobs[index].metadataState = .ready
        if let preview = collection.items.first(where: { item in
            jobs[index].children.contains { $0.id == item.id }
        }) ?? collection.items.first {
            jobs[index].thumbnail = preview.thumbnail
            jobs[index].mediaKind = preview.kind
        }
        for c in jobs[index].children.indices {
            if let item = collection.items.first(where: { $0.id == jobs[index].children[c].id }) {
                jobs[index].children[c].estimatedBytes = StorageEstimate.bytes(for: item, preferences: preferences)
                jobs[index].children[c].duration = item.duration
            }
        }
    }

    private func finished() {
        active = nil
        work = nil
        progress = nil
        changed(.init(jobs: jobs, active: nil, progress: nil, persistenceError: persistenceError))
        schedule()
    }

    private func publish() async {
        do {
            try await store.save(jobs)
            persistenceError = nil
        } catch {
            persistenceError = "Queue could not be saved: \(error.localizedDescription)"
        }
        changed(.init(jobs: jobs, active: active, progress: progress, persistenceError: persistenceError))
    }

    private func stage(_ id: UUID, child: Int?, _ stage: JobStage) async {
        guard let i = jobIndex(for: id) else { return }
        jobs[i].stage = stage
        if let child, jobs[i].children.indices.contains(child) {
            jobs[i].children[child].stage = stage
        }
        progress = nil
        await publish()
    }

    private func engineStage(_ id: UUID, child: Int, _ next: JobStage) async {
        guard active == id,
              let job = jobs.first(where: { $0.id == id }),
              job.children.indices.contains(child),
              [.downloading, .merging].contains(job.children[child].stage) else { return }
        await stage(id, child: child, next)
    }

    private func reportProgress(_ value: Double?, id: UUID, expectedStage: JobStage) {
        guard active == id, jobs.first(where: { $0.id == id })?.stage == expectedStage else { return }
        progress = value
        changed(.init(jobs: jobs, active: active, progress: value, persistenceError: persistenceError))
    }

    // MARK: - Job Execution

    private func execute(_ id: UUID) async {
        guard let initialIndex = jobIndex(for: id) else { return }
        let attemptStarted = Date()
        jobs[initialIndex].startedAt = attemptStarted
        jobs[initialIndex].completedAt = nil
        var snapshot = jobs[initialIndex]

        do {
            try Task.checkCancellation()
            let tools = await resolver.resolve(configuration)
            try Task.checkCancellation()
            await stage(id, child: nil, .inspecting)
            let collection = try await extractor.inspect(
                snapshot.sourceURL,
                tools: tools,
                authentication: snapshot.preferences.authentication
            )
            try Task.checkCancellation()
            guard collection.completenessVerified else {
                throw AppFailure.validation("Extractor could not verify the post's complete public item list. Retry later or update tools before downloading.")
            }
            if snapshot.selectionPending == true {
                let selected = Set(
                    collection.items
                        .filter { snapshot.preferences.mode == .video || ($0.kind != .image && $0.hasAudio != false) }
                        .map(\.id)
                )
                guard !selected.isEmpty else {
                    throw AppFailure.unsupported("No media is available for this output mode. Choose Video to save photos or media without audio.")
                }
            }
            guard let refreshedIndex = jobIndex(for: id) else { return }
            applyMetadata(collection, at: refreshedIndex, resolveSelection: true)
            snapshot = jobs[refreshedIndex]
            await publish()

            for c in snapshot.children.indices where snapshot.children[c].stage != .completed {
                try Task.checkCancellation()
                do {
                    guard let item = collection.items.first(where: {
                        $0.id == snapshot.children[c].id && $0.index == snapshot.children[c].index
                    }) else {
                        throw AppFailure.validation("This post's selected item identity changed. Inspect it again.")
                    }
                    let workspace = try Workspace.create(root: root, job: id, item: item.id)
                    let receipt = workspace.appendingPathComponent("finalized.json")
                    if let data = try? Data(contentsOf: receipt),
                       let manifest = try? JSONDecoder().decode(OutputManifest.self, from: data),
                       manifest.url.deletingLastPathComponent().resolvingSymlinksInPath() == snapshot.preferences.destination.resolvingSymlinksInPath(),
                       let hash = try? Workspace.hash(manifest.url),
                       hash.map({ String(format: "%02x", $0) }).joined() == manifest.sha256
                    {
                        mutateJob(id) { job in
                            job.children[c].output = manifest.url
                            job.children[c].manifest = manifest
                            job.children[c].stage = .completed
                        }
                        await publish()
                        continue
                    }

                    let source: URL
                    if let retained = snapshot.children[c].retainedSource,
                       FileManager.default.fileExists(atPath: retained.path)
                    {
                        source = try Workspace.contained(retained, in: workspace)
                    } else {
                        await stage(id, child: c, .downloading)
                        let choice = item.kind == .image || collection.engine == .galleryDl
                            ? nil
                            : try SourcePlanner.choose(item, preferences: snapshot.preferences)
                        let parser = MachineProgressParser(
                            stage: { nextStage in Task { await self.engineStage(id, child: c, nextStage) } }
                        ) { value in
                            Task { await self.reportProgress(value, id: id, expectedStage: .downloading) }
                        }
                        source = try await Acquisition(runner: runner).download(
                            collection: collection,
                            plan: .init(item: item, source: choice, staging: workspace, authentication: snapshot.preferences.authentication),
                            tools: tools,
                            output: { channel, data in parser.accept(channel, data) }
                        )
                        mutateJob(id) { $0.children[c].retainedSource = source }
                        await publish()
                    }

                    try Task.checkCancellation()
                    let output: URL
                    let ext: String
                    let validated: ProbeResult?
                    await stage(id, child: c, .checking)
                    if item.kind == .image {
                        guard snapshot.preferences.mode == .video else {
                            throw AppFailure.unsupported("Images have no audio.")
                        }
                        ext = try OutputValidator.image(source)
                        output = source
                        validated = nil
                    } else {
                        let probe = try await MediaProbe(runner: runner).probe(source, tools: tools)
                        if item.hasAudio == true && probe.audio == nil {
                            throw AppFailure.validation("The acquired file is missing the source's audio. Source retained; retry acquisition.")
                        }
                        let plan = try OutputPlanner.plan(probe, preferences: snapshot.preferences, tools: tools)
                        ext = plan.fileExtension
                        output = workspace.appendingPathComponent("export.\(ext)")
                        let targetStage: JobStage = plan.requiresEncoding ? .converting : .merging
                        await stage(id, child: c, targetStage)
                        let parser = MachineProgressParser(duration: probe.effectiveDuration) { value in
                            Task { await self.reportProgress(value, id: id, expectedStage: targetStage) }
                        }
                        try await Transcoder(runner: runner).convert(
                            source,
                            output: output,
                            plan: plan,
                            tools: tools,
                            progress: { channel, data in parser.accept(channel, data) }
                        )
                        await stage(id, child: c, .checking)
                        validated = try await OutputValidator(runner: runner).media(
                            output,
                            source: probe,
                            plan: plan,
                            preferences: snapshot.preferences,
                            tools: tools
                        )
                    }

                    try Task.checkCancellation()
                    await stage(id, child: c, .saving)
                    let itemIndex: Int? = snapshot.children.count > 1 ? item.index : nil
                    let filename = Workspace.outputFilename(title: collection.title, sourceID: collection.id, index: itemIndex, extension: ext)
                    let saved = try await finalizer.save(output, to: snapshot.preferences.destination, filename: filename)
                    let fileSize = Int64(try saved.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
                    let sha256 = try Workspace.hash(saved).map { String(format: "%02x", $0) }.joined()
                    let manifest = OutputManifest(
                        url: saved,
                        size: fileSize,
                        sha256: sha256,
                        properties: validated,
                        imageType: item.kind == .image ? ext : nil
                    )
                    try JSONEncoder().encode(manifest).write(to: receipt, options: .atomic)
                    mutateJob(id) { job in
                        job.children[c].manifest = manifest
                        job.children[c].output = saved
                        job.children[c].stage = .completed
                        job.children[c].error = nil
                    }
                    // Persist the actual destination path before deleting recoverable source data.
                    await publish()
                    if persistenceError == nil && !snapshot.preferences.retainOriginals {
                        try? FileManager.default.removeItem(at: workspace)
                        mutateJob(id) { $0.children[c].retainedSource = nil }
                    }
                    await publish()
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    mutateJob(id) { job in
                        job.children[c].stage = .failed
                        job.children[c].error = Diagnostics.redact(error.localizedDescription)
                    }
                    await publish()
                }
            }

            mutateJob(id) { job in
                let completed = job.children.filter { $0.stage == .completed }.count
                job.stage = completed == job.children.count ? .completed : completed > 0 ? .partial : .failed
            }
        } catch is CancellationError {
            mutateJob(id) { job in
                for c in job.children.indices where job.children[c].stage != .completed {
                    job.children[c].stage = .cancelled
                }
                job.stage = job.children.contains { $0.stage == .completed } ? .partial : .cancelled
            }
        } catch {
            mutateJob(id) { job in
                job.stage = job.children.contains { $0.stage == .completed } ? .partial : .failed
                job.error = Diagnostics.redact(error.localizedDescription)
            }
        }

        mutateJob(id) { job in
            job.elapsedSeconds = (job.elapsedSeconds ?? 0) + max(0, Date().timeIntervalSince(attemptStarted))
            if job.metadataState == .loading {
                job.metadataState = nil
            }
            if job.stage == .completed {
                job.completedAt = Date()
            }
        }
        await publish()
    }
}
