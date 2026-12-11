import SwiftUI
import AppKit
import Observation
import DownloaderCore

enum ColorMode: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum StatusSeverity: Equatable {
    case error
    case warning
    case info
    case success
}

struct StatusNotice: Equatable {
    let message: String
    let severity: StatusSeverity
}

enum IntakeControlsMode: Equatable {
    case idle
    case videoCapable
    case instagramPost
    case photoOnly
}

enum SettingsTab: Hashable {
    case general
    case tools
    case advanced
}

enum ToolUpdateCheckState: Equatable {
    case idle
    case checking
    case checked(Date)
    case failed(String)
}

@MainActor @Observable final class Inspection: Identifiable {
    let id = UUID()
    let collection: MediaCollection
    var selected: Set<String>

    init(collection: MediaCollection, selected: Set<String>) {
        self.collection = collection
        self.selected = selected
    }
}

struct FailedInspection: Identifiable {
    let id = UUID()
    let input: String
    let message: String
}

@MainActor @Observable final class AppModel {
    static let resolutionCaps = [2160, 1440, 1080, 720, 480]

    var input = ""
    var mode: OutputMode = .video
    var preset: OutputPreset = .compatible
    var audioFormat: AudioFormat = .m4a
    var resolutionCap: Int?
    var destination: URL
    var retainOriginals = false
    var colorMode: ColorMode = .system
    var selectedSettingsTab: SettingsTab = .general

    var tools = ToolchainSnapshot()
    var hasCheckedTools = false
    var availableToolUpdates: [ToolUpdate] = []
    var toolUpdateCheckState: ToolUpdateCheckState = .idle
    var dismissedUpdateSignature: String?
    var inspections: [Inspection] = []
    var failedInspections: [FailedInspection] = []
    var jobs: [JobRecord] = []
    var activeJob: UUID?
    var progress: Double?

    var inspecting = false
    var submitting = false
    var checkingTools = false
    var installing = false
    var installerLog = ""
    var statusNotice: StatusNotice?

    var toolOverrides: [ToolName: URL] = [:]
    var brewPrefix: URL?

    var status: String? {
        get { statusNotice?.message }
        set {
            if let newValue, !newValue.isEmpty {
                statusNotice = StatusNotice(message: newValue, severity: .error)
            } else {
                statusNotice = nil
            }
        }
    }

    @ObservationIgnored let runner = ProcessRunner()
    @ObservationIgnored private var inspectionTask: Task<Void, Never>?
    @ObservationIgnored private var submissionTask: Task<Void, Never>?
    @ObservationIgnored private var installationTask: Task<Void, Never>?
    @ObservationIgnored private var updateCheckTask: Task<Void, Never>?
    @ObservationIgnored private var updateCheckGeneration = 0
    @ObservationIgnored private var started = false
    @ObservationIgnored private let support: URL
    @ObservationIgnored private let defaults: UserDefaults

    @ObservationIgnored lazy var queue = QueueCoordinator(
        runner: runner,
        resolver: ToolchainResolver(runner: runner),
        extractor: ExtractorRouter(runner: runner),
        store: JobStore(file: support.appendingPathComponent("jobs.json")),
        stagingRoot: support.appendingPathComponent("Staging"),
        changed: { [weak self] update in
            Task { @MainActor in
                self?.jobs = update.jobs
                self?.activeJob = update.active
                self?.progress = update.progress
                if let error = update.persistenceError {
                    self?.setStatus(error, severity: .error)
                }
            }
        }
    )

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let supportRoot = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        support = AppIdentity.supportDirectory(in: supportRoot)
        AppIdentity.importLegacySettings(into: defaults)

        destination = defaults.url(forKey: "destination")
            ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
        mode = OutputMode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .video
        preset = OutputPreset(rawValue: defaults.string(forKey: "preset") ?? "") ?? .compatible
        audioFormat = AudioFormat(rawValue: defaults.string(forKey: "audioFormat") ?? "") ?? .m4a
        retainOriginals = defaults.bool(forKey: "retainOriginals")
        colorMode = ColorMode(rawValue: defaults.string(forKey: "colorMode") ?? "") ?? .system
        resolutionCap = defaults.object(forKey: "resolutionCap") as? Int
        brewPrefix = defaults.url(forKey: "brewPrefix")
        for name in ToolName.allCases {
            toolOverrides[name] = defaults.url(forKey: "tool.\(name.rawValue)")
        }
    }

    // MARK: - Derived State

    var authentication: AuthReference { .none }

    var trimmedInput: String {
        input.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var parsedInputURLs: [URL] {
        trimmedInput
            .split(whereSeparator: \.isWhitespace)
            .compactMap { try? SourceURL.validated(String($0)) }
    }

    var intakeControlsMode: IntakeControlsMode {
        let urls = parsedInputURLs
        if !urls.isEmpty {
            let profiles: [SourceURL.LinkProfile] = urls.map { url in
                if let inspection = inspections.first(where: { $0.collection.sourceURL == url }) {
                    return collectionHasVideoOrAudio(inspection.collection) ? .videoCapable : .photoOnly
                }
                return SourceURL.linkProfile(for: url)
            }
            if profiles.contains(.videoCapable) { return .videoCapable }
            if profiles.allSatisfy({ $0 == .photoOnly }) { return .photoOnly }
            return .instagramPost
        }
        if !inspections.isEmpty {
            return inspections.contains(where: { collectionHasVideoOrAudio($0.collection) }) ? .videoCapable : .photoOnly
        }
        return .idle
    }

    var showsOutputModeToggle: Bool {
        intakeControlsMode == .videoCapable
    }

    func collectionHasVideoOrAudio(_ collection: MediaCollection) -> Bool {
        collection.items.contains { $0.kind != .image && $0.hasAudio != false }
    }

    func effectiveMode(for collection: MediaCollection) -> OutputMode {
        collectionHasVideoOrAudio(collection) ? mode : .video
    }

    func effectivePreferences(for url: URL) -> OutputPreferences {
        let resolvedMode: OutputMode
        if let inspection = inspections.first(where: { $0.collection.sourceURL == url }) {
            resolvedMode = effectiveMode(for: inspection.collection)
        } else {
            resolvedMode = SourceURL.linkProfile(for: url) == .videoCapable ? mode : .video
        }
        return OutputPreferences(
            mode: resolvedMode,
            preset: preset,
            audioFormat: audioFormat,
            resolutionCap: resolutionCap,
            destination: destination,
            retainOriginals: retainOriginals,
            authentication: authentication
        )
    }

    func effectivePreferences(for collection: MediaCollection) -> OutputPreferences {
        OutputPreferences(
            mode: effectiveMode(for: collection),
            preset: preset,
            audioFormat: audioFormat,
            resolutionCap: resolutionCap,
            destination: destination,
            retainOriginals: retainOriginals,
            authentication: authentication
        )
    }

    var hasQueuedWork: Bool {
        activeJob != nil || jobs.contains { $0.stage == .waiting }
    }

    var hasFinishedJobs: Bool {
        jobs.contains { $0.isTerminal && $0.id != activeJob }
    }

    var waitingCount: Int {
        jobs.filter { $0.stage == .waiting && $0.id != activeJob }.count
    }

    var actionTitle: String {
        hasQueuedWork ? "Queue It" : "Grab It"
    }

    var canSubmit: Bool {
        !submitting && !inspecting && !checkingTools && !installing && !trimmedInput.isEmpty
    }

    var canInspect: Bool {
        !inspecting && !submitting && !checkingTools && !installing && !trimmedInput.isEmpty
    }

    var busy: Bool {
        inspecting || submitting || checkingTools || installing || hasQueuedWork
    }

    var toolsNeedAttention: Bool {
        hasCheckedTools && (!tools.missingFormulae.isEmpty || !tools.ejsVerified)
    }

    var checkingToolUpdates: Bool {
        toolUpdateCheckState == .checking
    }

    var hasToolUpdates: Bool {
        !availableToolUpdates.isEmpty
    }

    var canCheckToolUpdates: Bool {
        !checkingTools && !installing && !checkingToolUpdates && tools.tools[.brew] != nil && !tools.managedHomebrewFormulae.isEmpty
    }

    var toolUpdateSignature: String {
        availableToolUpdates.map { "\($0.formula):\($0.availableVersion)" }.joined(separator: ",")
    }

    var showsToolUpdateBanner: Bool {
        hasToolUpdates && !installing && dismissedUpdateSignature != toolUpdateSignature
    }

    func availableUpdate(for name: ToolName) -> ToolUpdate? {
        guard name != .brew, tools.tools[name]?.homebrewOwned == true else { return nil }
        let formula = name == .ffprobe ? "ffmpeg" : name.rawValue
        return availableToolUpdates.first { $0.formula == formula }
    }

    var toolUpdateBannerMessage: String {
        guard !availableToolUpdates.isEmpty else { return "" }
        if availableToolUpdates.count == 1, let update = availableToolUpdates.first {
            if update.formula == "yt-dlp" {
                return "yt-dlp \(update.availableVersion) is available (installed: \(update.installedVersion)). Updating keeps YouTube and site downloads working."
            }
            return "\(update.formula) \(update.availableVersion) is available (installed: \(update.installedVersion))."
        }
        let summary = availableToolUpdates.map { "\($0.formula) \($0.availableVersion)" }.joined(separator: ", ")
        if availableToolUpdates.contains(where: { $0.formula == "yt-dlp" }) {
            return "Tool updates available (\(summary)). Updating keeps YouTube and site downloads working."
        }
        return "Tool updates available: \(summary)."
    }

    var updateConfirmationMessage: String {
        if !availableToolUpdates.isEmpty {
            let list = availableToolUpdates
                .map { "\($0.formula) (\($0.installedVersion) → \($0.availableVersion))" }
                .joined(separator: ", ")
            return "Update \(list). Homebrew may also update their required dependencies."
        }
        return "Update only the relevant Homebrew-owned tool formulae. Homebrew may update their required dependencies."
    }

    func dismissToolUpdateBanner() {
        dismissedUpdateSignature = toolUpdateSignature
    }

    var preferences: OutputPreferences {
        OutputPreferences(
            mode: mode,
            preset: preset,
            audioFormat: audioFormat,
            resolutionCap: resolutionCap,
            destination: destination,
            retainOriginals: retainOriginals,
            authentication: authentication
        )
    }

    var configuration: ToolchainConfiguration {
        ToolchainConfiguration(overrides: toolOverrides, brewPrefix: brewPrefix)
    }

    // MARK: - Lifecycle & Settings

    func start() async {
        guard !started else { return }
        started = true
        applyAppearance()
        await recheck()
        do {
            await queue.configure(configuration, tools: tools)
            try await queue.restore()
        } catch {
            setStatus(error.localizedDescription, severity: .error)
        }
    }

    func applyAppearance() {
        NSApp?.appearance = colorMode.nsAppearance
    }

    func recheck() async {
        guard !checkingTools, !installing, activeJob == nil else { return }
        checkingTools = true
        defer {
            checkingTools = false
            hasCheckedTools = true
        }
        tools = await ToolchainResolver(runner: runner).resolve(configuration)
        await queue.configure(configuration, tools: tools)
        let managed = Set(tools.managedHomebrewFormulae)
        availableToolUpdates.removeAll { !managed.contains($0.formula) }
        checkForToolUpdates(showMainWindowBanner: true)
    }

    func checkForToolUpdates(showMainWindowBanner: Bool = true) {
        updateCheckTask?.cancel()
        updateCheckTask = nil
        updateCheckGeneration += 1
        let generation = updateCheckGeneration
        let snapshot = tools
        guard snapshot.tools[.brew] != nil, !snapshot.managedHomebrewFormulae.isEmpty else {
            availableToolUpdates = []
            toolUpdateCheckState = .idle
            return
        }
        toolUpdateCheckState = .checking
        updateCheckTask = Task {
            defer {
                if updateCheckGeneration == generation {
                    updateCheckTask = nil
                }
            }
            do {
                let updates = try await HomebrewManager(runner: runner).checkOutdated(snapshot: snapshot)
                guard !Task.isCancelled, updateCheckGeneration == generation else { return }
                let bannerWasVisible = showsToolUpdateBanner
                availableToolUpdates = updates
                toolUpdateCheckState = .checked(Date())
                if !showMainWindowBanner && !bannerWasVisible && !updates.isEmpty {
                    dismissedUpdateSignature = toolUpdateSignature
                }
            } catch is CancellationError {
                if updateCheckGeneration == generation {
                    toolUpdateCheckState = .idle
                }
            } catch {
                guard updateCheckGeneration == generation else { return }
                let message = Diagnostics.redact(error.localizedDescription)
                toolUpdateCheckState = .failed(message)
            }
        }
    }

    func persistSettings() {
        let d = defaults
        d.set(destination, forKey: "destination")
        d.set(mode.rawValue, forKey: "mode")
        d.set(preset.rawValue, forKey: "preset")
        d.set(audioFormat.rawValue, forKey: "audioFormat")
        d.set(retainOriginals, forKey: "retainOriginals")
        if let resolutionCap {
            d.set(resolutionCap, forKey: "resolutionCap")
        } else {
            d.removeObject(forKey: "resolutionCap")
        }
        if let brewPrefix {
            d.set(brewPrefix, forKey: "brewPrefix")
        } else {
            d.removeObject(forKey: "brewPrefix")
        }
        d.set(colorMode.rawValue, forKey: "colorMode")
        for name in ToolName.allCases {
            if let override = toolOverrides[name] {
                d.set(override, forKey: "tool.\(name.rawValue)")
            } else {
                d.removeObject(forKey: "tool.\(name.rawValue)")
            }
        }
    }

    func setStatus(_ message: String, severity: StatusSeverity = .error) {
        statusNotice = StatusNotice(message: message, severity: severity)
    }

    func dismissStatus() {
        statusNotice = nil
    }

    // MARK: - Input & Inspection

    func pasteFromClipboard() {
        guard let raw = NSPasteboard.general.string(forType: .string) else { return }
        let normalized = raw
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard !normalized.isEmpty else { return }
        input = normalized
    }

    func clearInput() {
        input = ""
    }

    func inspect() {
        guard canInspect else { return }
        let texts = trimmedInput.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !texts.isEmpty, texts.count + inspections.count + failedInspections.count <= 20 else {
            setStatus("Keep at most 20 pending inspections. Dismiss or enqueue existing media first.", severity: .warning)
            return
        }
        inspecting = true
        statusNotice = nil
        let tools = tools
        let auth = authentication
        inspectionTask = Task {
            defer {
                inspecting = false
                inspectionTask = nil
            }
            for text in texts {
                do {
                    try Task.checkCancellation()
                    let url = try SourceURL.validated(text)
                    let collection = try await ExtractorRouter(runner: runner).inspect(url, tools: tools, authentication: auth)
                    if !collection.completenessVerified {
                        setStatus("Public post completeness could not be verified. Retry later or update tools.", severity: .warning)
                    }
                    let selected = Set(collection.items.filter { eligible($0, in: collection) }.map(\.id))
                    inspections.append(Inspection(collection: collection, selected: selected))
                } catch is CancellationError {
                    break
                } catch {
                    failedInspections.append(FailedInspection(input: text, message: Diagnostics.redact(error.localizedDescription)))
                }
            }
        }
    }

    func cancelInspection() {
        inspectionTask?.cancel()
    }

    func eligible(_ item: MediaItem, in collection: MediaCollection? = nil) -> Bool {
        let activeMode = collection.map { effectiveMode(for: $0) } ?? mode
        return activeMode == .video || (item.kind != .image && item.hasAudio != false)
    }

    func dismissInspection(_ id: UUID) {
        inspections.removeAll { $0.id == id }
    }

    func grab() {
        guard canSubmit else { return }
        let submittedInput = input
        let texts = submittedInput.split(whereSeparator: \.isWhitespace).map(String.init)
        guard texts.count <= 20 else {
            setStatus("Grab up to 20 links at a time.", severity: .warning)
            return
        }
        let urls: [URL]
        do {
            urls = try texts.map(SourceURL.validated)
        } catch {
            setStatus(error.localizedDescription, severity: .error)
            return
        }
        submitting = true
        statusNotice = nil
        submissionTask = Task {
            defer {
                submitting = false
                submissionTask = nil
            }
            for (index, url) in urls.enumerated() {
                do {
                    try Task.checkCancellation()
                    if let entry = inspections.first(where: { $0.collection.sourceURL == url }) {
                        guard entry.collection.completenessVerified else {
                            throw AppFailure.validation("Cannot enqueue a post whose completeness is unverified.")
                        }
                        let prefs = effectivePreferences(for: entry.collection)
                        try await queue.enqueue(JobRecord(collection: entry.collection, preferences: prefs, selected: entry.selected))
                        inspections.removeAll { $0.id == entry.id }
                    } else {
                        let prefs = effectivePreferences(for: url)
                        try await queue.enqueue(JobRecord(sourceURL: url, preferences: prefs))
                    }
                } catch {
                    if input == submittedInput {
                        input = texts[index...].joined(separator: " ")
                    }
                    if !(error is CancellationError) {
                        setStatus(error.localizedDescription, severity: .error)
                    }
                    return
                }
            }
            if input == submittedInput {
                input = ""
            }
            persistSettings()
        }
    }

    func selectForMode() {
        for i in inspections.indices {
            let collection = inspections[i].collection
            inspections[i].selected = Set(collection.items.filter { eligible($0, in: collection) }.map(\.id))
        }
        persistSettings()
    }

    func enqueue(_ id: UUID) async {
        guard let i = inspections.firstIndex(where: { $0.id == id }), !installing, !submitting else { return }
        let entry = inspections[i]
        guard entry.collection.completenessVerified else {
            setStatus("Cannot enqueue a post whose completeness is unverified.", severity: .error)
            return
        }
        let prefs = effectivePreferences(for: entry.collection)
        submitting = true
        defer { submitting = false }
        do {
            try await queue.enqueue(JobRecord(collection: entry.collection, preferences: prefs, selected: entry.selected))
            inspections.removeAll { $0.id == id }
            if (try? SourceURL.validated(input)) == entry.collection.sourceURL {
                input = ""
            }
            persistSettings()
        } catch {
            setStatus(error.localizedDescription, severity: .error)
        }
    }

    // MARK: - Folders, Tools & Export

    func chooseDestination() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose Folder"
        panel.directoryURL = destination
        if panel.runModal() == .OK, let url = panel.url {
            destination = url
            persistSettings()
        }
    }

    func revealDestination() {
        NSWorkspace.shared.open(destination)
    }

    func chooseTool(_ name: ToolName) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Use Tool"
        if panel.runModal() == .OK, let url = panel.url {
            toolOverrides[name] = url
            persistSettings()
            Task { await recheck() }
        }
    }

    func clearToolOverride(_ name: ToolName) {
        toolOverrides[name] = nil
        persistSettings()
        Task { await recheck() }
    }

    func chooseBrewPrefix() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Use Prefix"
        if panel.runModal() == .OK, let url = panel.url {
            brewPrefix = url
            persistSettings()
            Task { await recheck() }
        }
    }

    func clearBrewPrefix() {
        brewPrefix = nil
        persistSettings()
        Task { await recheck() }
    }

    func mutateTools(update: Bool) {
        guard !busy else {
            setStatus("Wait for engine work to finish before changing tools.", severity: .warning)
            return
        }
        updateCheckTask?.cancel()
        updateCheckTask = nil
        updateCheckGeneration += 1
        if toolUpdateCheckState == .checking {
            toolUpdateCheckState = .idle
        }
        installing = true
        installerLog = ""
        statusNotice = nil
        let snapshot = tools
        let installerOutput: ProcessOutput = { [weak self] _, data in
            let text = Diagnostics.redact(String(decoding: data, as: UTF8.self))
            Task { @MainActor in
                self?.installerLog = String(((self?.installerLog ?? "") + text).suffix(16384))
            }
        }
        installationTask = Task {
            do {
                try await HomebrewManager(runner: runner).mutate(
                    snapshot: snapshot,
                    update: update,
                    engineIdle: true,
                    output: installerOutput
                )
                setStatus(update ? "Tools updated successfully." : "Missing tools installed successfully.", severity: .success)
            } catch is CancellationError {
                setStatus("Tool update cancelled.", severity: .info)
            } catch {
                setStatus(error.localizedDescription, severity: .error)
            }
            installing = false
            installationTask = nil
            await recheck()
        }
    }

    func cancelInstallation() {
        installationTask?.cancel()
    }

    func exportDiagnostics() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Grab It-diagnostics.json"
        panel.title = "Export Diagnostics"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let tools = tools
        let jobs = jobs
        Task {
            do {
                try await Task.detached(priority: .utility) {
                    let data = try Diagnostics.report(tools: tools, jobs: jobs)
                    try data.write(to: url, options: .atomic)
                }.value
                setStatus("Diagnostic report saved. Contains only tool versions, capability flags, and queue stage counts.", severity: .success)
            } catch {
                setStatus(Diagnostics.redact(error.localizedDescription), severity: .error)
            }
        }
    }

    func reveal(_ job: JobRecord) {
        let outputs = job.children.compactMap(\.output).filter {
            FileManager.default.fileExists(atPath: $0.path)
        }
        guard !outputs.isEmpty else {
            setStatus("Saved file is no longer at its original location.", severity: .warning)
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting(outputs)
    }

    func copySourceURL(_ url: URL) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
    }

    func quit() async {
        inspectionTask?.cancel()
        submissionTask?.cancel()
        installationTask?.cancel()
        updateCheckTask?.cancel()
        await queue.shutdown()
        await runner.cancelAll()
    }
}
