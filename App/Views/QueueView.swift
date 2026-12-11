import SwiftUI
import DownloaderCore

struct QueueView: View {
    @Bindable var model: AppModel

    private var summaryText: String? {
        guard !model.jobs.isEmpty else { return nil }
        var parts: [String] = []
        if model.activeJob != nil {
            parts.append("1 active")
        }
        if model.waitingCount > 0 {
            parts.append("\(model.waitingCount) waiting")
        }
        if parts.isEmpty {
            let count = model.jobs.count
            return "\(count) \(count == 1 ? "item" : "items")"
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Queue")
                    .font(.headline)
                if let summary = summaryText {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }
                Spacer()
                Button("Clear Finished") {
                    Task { await model.queue.clearFinished() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!model.hasFinishedJobs)
                .help("Remove finished and failed items from the list without deleting exported files (⌘K)")
            }

            if model.jobs.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("Ready to Grab")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Text("Paste or drop a link above and press Return to start downloading.")
                        .font(.callout)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, minHeight: 160)
                .padding(.vertical, 20)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                )
            } else {
                ForEach(model.jobs.reversed()) { job in
                    QueueCard(job: job, model: model)
                }
            }
        }
    }
}

private struct QueueCard: View {
    let job: JobRecord
    @Bindable var model: AppModel
    @Environment(\.openURL) private var openURL

    private var isActive: Bool { model.activeJob == job.id }
    private var platform: SourcePlatform { SourcePlatform.identify(job.sourceURL, site: job.site) }
    private var location: String { (job.preferences.destination.path as NSString).abbreviatingWithTildeInPath }
    private var completedChildCount: Int { job.children.filter { $0.stage == .completed }.count }
    private var hasAnyOutput: Bool { job.children.contains { $0.output != nil } }
    private var hasError: Bool { job.error != nil || job.children.contains { $0.error != nil } }
    private var combinedErrorText: String {
        ([job.error].compactMap { $0 } + job.children.compactMap(\.error)).joined(separator: "\n")
    }
    private var suggestsToolUpdate: Bool {
        YtDlpAdapter.suggestsToolUpdate(combinedErrorText)
    }
    private var errorHeadline: String {
        if suggestsToolUpdate {
            return "YouTube playback challenge failed — your installed yt-dlp may be outdated. Update tools in Tools Settings, then retry."
        }
        return job.stage == .partial
            ? "Some items could not be saved. Review details and retry unfinished items."
            : "Could not complete this download. Review details or retry."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Top section: Thumbnail + Metadata + Quick Actions
            HStack(alignment: .top, spacing: 12) {
                MediaPreviewView(
                    url: job.thumbnail,
                    kind: job.previewKind,
                    fallbackURL: job.children.first(where: { $0.output != nil })?.output
                )

                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 8) {
                        Text(Workspace.displayTitle(job.title))
                            .font(.headline)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        if !isActive && job.isTerminal {
                            Button {
                                Task { await model.queue.remove(job.id) }
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 22, height: 22)
                            }
                            .buttonStyle(.plain)
                            .help("Remove from queue list (keeps exported files)")
                            .accessibilityLabel("Remove from queue")
                        }
                    }

                    // Platform + Content Type + Duration
                    HStack(spacing: 6) {
                        PlatformBadge(platform: platform)
                        Text(platform == .web ? job.site ?? job.sourceURL.host ?? "Web" : platform.name)
                            .fontWeight(.medium)
                        Text("·")
                        Text(job.contentType)
                        if let duration = job.mediaDuration {
                            Text("·")
                            Label(formattedDuration(duration), systemImage: "clock")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    Spacer(minLength: 2)

                    // Format summary pills + View Online aligned to bottom of thumbnail
                    HStack(alignment: .center, spacing: 6) {
                        Text(formatSummary)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.055), in: Capsule())

                        if job.children.count > 1 {
                            Text("\(completedChildCount) of \(job.children.count) saved")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(completedChildCount == job.children.count ? .green : .secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    (completedChildCount == job.children.count ? Color.green : Color.primary).opacity(0.08),
                                    in: Capsule()
                                )
                        }

                        Spacer(minLength: 8)

                        Button {
                            openURL(job.sourceURL)
                        } label: {
                            HStack(spacing: 4) {
                                Text("View Online")
                                Image(systemName: "arrow.up.right")
                                    .font(.caption2.weight(.semibold))
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()
                        .help("Open the original page in your browser")
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
            }

            // Metadata prefetch state for waiting jobs
            if job.stage == .waiting && job.metadataState == .loading {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.mini)
                    Text("Loading media details…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if job.stage == .waiting && job.metadataState == .unavailable {
                Text("Media details unavailable right now — will retry when the download starts.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Active progress bar & live stage readout
            if isActive {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(activeStageLabel)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                        Spacer()
                        if let progress = model.progress {
                            Text("\(Int((progress * 100).rounded()))%")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let progress = model.progress {
                        ProgressView(value: progress)
                            .progressViewStyle(.linear)
                            .tint(.accentColor)
                            .accessibilityValue("\(Int(progress * 100)) percent of current stage")
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .tint(.accentColor)
                    }
                }
                .padding(.top, 2)
            }

            // Error details drawer
            if hasError {
                VStack(alignment: .leading, spacing: 6) {
                    Label(
                        errorHeadline,
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.red)

                    if suggestsToolUpdate {
                        ToolsSettingsButton(model: model) {
                            Label("Open Tools Settings", systemImage: "wrench.and.screwdriver")
                        }
                        .font(.caption)
                    }

                    DisclosureGroup("Error details") {
                        VStack(alignment: .leading, spacing: 4) {
                            if let error = job.error {
                                Text(error)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                            }
                            ForEach(job.children.filter { $0.error != nil }) { child in
                                Text("Item \(child.index): \(child.error ?? "")")
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                            }
                            if !suggestsToolUpdate {
                                ToolsSettingsButton(model: model) {
                                    Label("Open Tools Settings", systemImage: "wrench.and.screwdriver")
                                }
                                .font(.caption)
                                .padding(.top, 2)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                    }
                    .font(.caption)
                }
                .padding(10)
                .background(Color.red.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.red.opacity(0.18), lineWidth: 1)
                )
            }

            // Storage & Completion timestamp line
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                storageView
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 4)
                if job.stage == .completed, let date = job.completedAt {
                    Text(completionCaption(date: date, elapsed: job.elapsedSeconds))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .help(date.formatted(date: .abbreviated, time: .standard))
                }
            }

            Divider()
                .opacity(0.45)

            // Bottom Action Bar & Status Pill
            HStack(spacing: 8) {
                if isActive || job.stage == .waiting {
                    Button("Cancel") {
                        Task { await model.queue.cancel(job.id) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if [.failed, .cancelled, .partial, .interrupted].contains(job.stage) {
                    let hasRetainedUnfinished = job.children.contains { $0.retainedSource != nil && $0.stage != .completed }
                    Button(hasRetainedUnfinished ? "Retry Conversion" : "Retry") {
                        Task { await model.queue.retry(job.id) }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    if job.hasRetainedSources {
                        Button("Clean Staging") {
                            Task {
                                do {
                                    try await model.queue.cleanup(job.id)
                                } catch {
                                    model.setStatus(error.localizedDescription, severity: .error)
                                }
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Remove retained intermediate files for this job")
                    }
                }

                if hasAnyOutput {
                    Button {
                        model.reveal(job)
                    } label: {
                        Label("Show in Finder", systemImage: "folder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Spacer(minLength: 8)

                if !isActive {
                    statusBadge
                } else {
                    Text("In progress")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isActive ? Color.accentColor.opacity(0.42) : Color.primary.opacity(0.08),
                    lineWidth: isActive ? 1.5 : 1
                )
        )
        .contextMenu {
            Button("View Online") { openURL(job.sourceURL) }
            Button("Copy Link") { model.copySourceURL(job.sourceURL) }
            if hasAnyOutput {
                Divider()
                Button("Show in Finder") { model.reveal(job) }
            }
            if !isActive {
                Divider()
                if [.failed, .cancelled, .partial, .interrupted].contains(job.stage) {
                    Button("Retry") { Task { await model.queue.retry(job.id) } }
                }
                if job.isTerminal {
                    Button("Remove from Queue", role: .destructive) {
                        Task { await model.queue.remove(job.id) }
                    }
                }
            }
        }
    }

    // MARK: - Formatting Helpers

    private var formatSummary: String {
        if job.preferences.mode == .audio {
            return "Audio Only · \(job.preferences.audioFormat.rawValue)"
        }
        let allSavedImages = !job.children.isEmpty && job.children.allSatisfy { $0.manifest?.imageType != nil }
        if allSavedImages || (job.previewKind == .image && !job.isAlbum) {
            return job.isAlbum ? "Original Photos" : "Original Photo"
        }
        let base = job.preferences.preset == .compatible ? "Compatible MP4" : "Original MKV"
        if let cap = job.preferences.resolutionCap {
            return "\(base) · ≤\(cap)p"
        }
        return base
    }

    private var activeStageLabel: String {
        if job.children.count > 1, let ordinal = job.activeChildOrdinal {
            return "Item \(ordinal) of \(job.children.count) · \(job.stage.rawValue)"
        }
        return job.stage.rawValue
    }

    private func formattedDuration(_ seconds: TimeInterval) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }

    private func completionCaption(date: Date, elapsed: TimeInterval?) -> String {
        let timeString: String
        if Calendar.current.isDateInToday(date) {
            timeString = date.formatted(date: .omitted, time: .shortened)
        } else {
            timeString = date.formatted(date: .abbreviated, time: .shortened)
        }
        if let elapsed, elapsed >= 1 {
            let rounded = Int(elapsed.rounded())
            let elapsedLabel = rounded >= 60 ? "\(rounded / 60)m \(rounded % 60)s" : "\(rounded)s"
            return "Saved \(timeString) · \(elapsedLabel)"
        }
        return "Saved \(timeString)"
    }

    private var storageText: String {
        if job.stage == .completed || job.savedBytes > 0 {
            return "\(StorageEstimate.formatted(job.savedBytes)) · \(location)"
        }
        if let bytes = job.estimatedBytes {
            return "~\(StorageEstimate.formatted(bytes)) est. · \(location)"
        }
        return location
    }

    private var storageView: some View {
        Label(storageText, systemImage: "internaldrive")
            .font(.caption)
            .foregroundStyle(.secondary)
            .help(
                "\(job.preferences.destination.path)\n" +
                (job.stage == .completed
                    ? "Total size of saved files."
                    : "Estimates use source metadata; conversion and retained originals can require additional temporary storage.")
            )
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch job.stage {
        case .completed:
            Label("Completed", systemImage: "checkmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.green.opacity(0.12), in: Capsule())
        case .failed:
            Label("Failed", systemImage: "xmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.red)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.red.opacity(0.12), in: Capsule())
        case .partial:
            Label("Partial", systemImage: "exclamationmark.circle.fill")
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.orange.opacity(0.14), in: Capsule())
        case .cancelled, .interrupted:
            Text(job.stage.rawValue)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.06), in: Capsule())
        case .waiting:
            Label("Queued", systemImage: "clock")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.primary.opacity(0.06), in: Capsule())
        case .inspecting, .downloading, .merging, .converting, .checking, .saving:
            Label(job.stage.rawValue, systemImage: "arrow.triangle.2.circlepath")
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.accentColor.opacity(0.12), in: Capsule())
        }
    }
}
