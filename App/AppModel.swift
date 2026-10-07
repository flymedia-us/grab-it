import SwiftUI
import AppKit
import Observation
import DownloaderCore

struct Inspection: Identifiable {
    let id = UUID()
    let collection: MediaCollection
    var selected: Set<String>
}
struct FailedInspection: Identifiable {
    let id = UUID()
    let input: String
    let message: String
}
@MainActor @Observable final class AppModel {
    var input = ""
    var mode: OutputMode = .video
    var preset: OutputPreset = .compatible
    var resolutionCap: Int?
    var destination: URL
    var retainOriginals = false
    var tools = ToolchainSnapshot()
    var inspections: [Inspection] = []
    var failedInspections: [FailedInspection] = []
    var jobs: [JobRecord] = []
    var activeJob: UUID?
    var progress: Double?
    var inspecting = false
    var checkingTools = false
    var installing = false
    var installerLog = ""
    var status: String?
    var toolOverrides: [ToolName: URL] = [:]
    var brewPrefix: URL?
    @ObservationIgnored let runner = ProcessRunner()
    @ObservationIgnored private var inspectionTask: Task<Void, Never>?
    @ObservationIgnored private var installationTask: Task<Void, Never>?
    @ObservationIgnored private var started = false
    @ObservationIgnored private let support: URL
    @ObservationIgnored lazy var queue = QueueCoordinator(runner: runner, resolver: ToolchainResolver(runner: runner), extractor: ExtractorRouter(runner: runner), store: JobStore(file: support.appendingPathComponent("jobs.json")), stagingRoot: support.appendingPathComponent("Staging"), changed: { [weak self] update in
        Task { @MainActor in
            self?.jobs = update.jobs; self?.activeJob = update.active; self?.progress = update.progress
            if let error = update.persistenceError { self?.status = error }
        }
    })
    init() {
        let supportRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        support = AppIdentity.supportDirectory(in: supportRoot)
        let defaults = UserDefaults.standard
        AppIdentity.importLegacySettings(into: defaults)
        destination = defaults.url(forKey: "destination") ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
        mode = OutputMode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .video
        preset = OutputPreset(rawValue: defaults.string(forKey: "preset") ?? "") ?? .compatible
        retainOriginals = defaults.bool(forKey: "retainOriginals")
        resolutionCap = defaults.object(forKey: "resolutionCap") as? Int
        brewPrefix = defaults.url(forKey: "brewPrefix")
        for name in ToolName.allCases { toolOverrides[name] = defaults.url(forKey: "tool.\(name.rawValue)") }
    }
    var authentication: AuthReference { .none }
    var busy: Bool { inspecting || checkingTools || installing || activeJob != nil || jobs.contains { $0.stage == .waiting } }
    var configuration: ToolchainConfiguration { .init(overrides: toolOverrides, brewPrefix: brewPrefix) }
    func start() async {
        guard !started else { return }; started = true
        await recheck()
        do { await queue.configure(configuration); try await queue.restore() } catch { status = error.localizedDescription }
    }
    func recheck() async {
        guard !checkingTools, !installing, activeJob == nil else { return }
        checkingTools = true; defer { checkingTools = false }
        tools = await ToolchainResolver(runner: runner).resolve(configuration)
        await queue.configure(configuration)
    }
    func persistSettings() {
        let d = UserDefaults.standard
        d.set(destination, forKey: "destination"); d.set(mode.rawValue, forKey: "mode"); d.set(preset.rawValue, forKey: "preset"); d.set(retainOriginals, forKey: "retainOriginals"); d.set(resolutionCap, forKey: "resolutionCap"); d.set(brewPrefix, forKey: "brewPrefix")
        for name in ToolName.allCases { d.set(toolOverrides[name], forKey: "tool.\(name.rawValue)") }
    }
    func inspect() {
        guard !inspecting, !checkingTools, !installing else { return }
        let texts = input.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !texts.isEmpty, texts.count + inspections.count + failedInspections.count <= 20 else { status = "Keep at most 20 pending inspections. Dismiss or enqueue existing media first."; return }
        inspecting = true; status = nil
        let tools = tools, auth = authentication
        inspectionTask = Task {
            defer { inspecting = false; inspectionTask = nil }
            for text in texts {
                do {
                    try Task.checkCancellation()
                    let url = try SourceURL.validated(text)
                    let collection = try await ExtractorRouter(runner: runner).inspect(url, tools: tools, authentication: auth)
                    if !collection.completenessVerified { status = "Public post completeness could not be verified. Retry later or update tools." }
                    inspections.append(Inspection(collection: collection, selected: Set(collection.items.filter { eligible($0) }.map(\.id))))
                } catch is CancellationError { break }
                catch { failedInspections.append(.init(input: text, message: Diagnostics.redact(error.localizedDescription))) }
            }
        }
    }
    func eligible(_ item: MediaItem) -> Bool { mode == .video || (item.kind != .image && item.hasAudio != false) }
    func selectForMode() {
        for i in inspections.indices { inspections[i].selected = Set(inspections[i].collection.items.filter { eligible($0) }.map(\.id)) }
        persistSettings()
    }
    func enqueue(_ id: UUID) async {
        guard let i = inspections.firstIndex(where: { $0.id == id }), !installing else { return }
        let entry = inspections[i]
        guard entry.collection.completenessVerified else { status = "Cannot enqueue a post whose completeness is unverified."; return }
        let preferences = OutputPreferences(mode: mode, preset: preset, resolutionCap: resolutionCap, destination: destination, retainOriginals: retainOriginals, authentication: authentication)
        do {
            try await queue.enqueue(JobRecord(collection: entry.collection, preferences: preferences, selected: entry.selected))
            inspections.removeAll { $0.id == id }; input = ""; persistSettings()
        } catch { status = error.localizedDescription }
    }
    func chooseDestination() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.allowsMultipleSelection = false; panel.prompt = "Choose Folder"; panel.directoryURL = destination
        if panel.runModal() == .OK, let url = panel.url { destination = url; persistSettings() }
    }
    func chooseTool(_ name: ToolName) {
        let p = NSOpenPanel(); p.canChooseDirectories = false; p.canChooseFiles = true; p.prompt = "Use Tool"
        if p.runModal() == .OK, let url = p.url { toolOverrides[name] = url; persistSettings(); Task { await recheck() } }
    }
    func chooseBrewPrefix() {
        let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.prompt = "Use Prefix"
        if p.runModal() == .OK, let url = p.url { brewPrefix = url; persistSettings(); Task { await recheck() } }
    }
    func mutateTools(update: Bool) {
        guard !busy else { status = "Wait for engine work to finish before changing tools."; return }
        installing = true; installerLog = ""; status = nil
        let snapshot = tools
        let installerOutput: ProcessOutput = { [weak self] _, data in
            let text = Diagnostics.redact(String(decoding: data, as: UTF8.self))
            Task { @MainActor in self?.installerLog = String(((self?.installerLog ?? "") + text).suffix(16384)) }
        }
        installationTask = Task {
            do {
                try await HomebrewManager(runner: runner).mutate(snapshot: snapshot, update: update, engineIdle: true, output: installerOutput)
            } catch { status = error.localizedDescription }
            installing = false; installationTask = nil; await recheck()
        }
    }
    func cancelInstallation() { installationTask?.cancel() }
    func exportDiagnostics() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "Grab It-diagnostics.json"
        panel.title = "Export Diagnostics"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let tools = tools, jobs = jobs
        Task {
            do {
                try await Task.detached(priority: .utility) {
                    let data = try Diagnostics.report(tools: tools, jobs: jobs)
                    try data.write(to: url, options: .atomic)
                }.value
                status = "Diagnostic report saved. It contains only tool versions, capability flags and queue stage counts."
            } catch { status = Diagnostics.redact(error.localizedDescription) }
        }
    }
    func reveal(_ job: JobRecord) { NSWorkspace.shared.activateFileViewerSelecting(job.children.compactMap(\.output)) }
    func quit() async { inspectionTask?.cancel(); installationTask?.cancel(); await queue.shutdown(); await runner.cancelAll() }
}
