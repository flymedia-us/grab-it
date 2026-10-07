import SwiftUI
import DownloaderCore

struct QueueView: View {
    @Bindable var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Queue").font(.headline)
                Spacer()
                Button("Clear Finished") { Task { await model.queue.clearFinished() } }.disabled(model.jobs.isEmpty || model.activeJob != nil)
            }
            if model.jobs.isEmpty {
                Text("Paste a link and choose Grab It to start downloading.").font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 100)
            }
            ForEach(model.jobs.reversed()) { job in QueueCard(job: job, model: model) }
        }
    }
}

private struct QueueCard: View {
    let job: JobRecord
    @Bindable var model: AppModel
    @Environment(\.openURL) private var openURL
    private var platform: SourcePlatform { SourcePlatform.identify(job.sourceURL, site: job.site) }
    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    MediaPreviewView(url: job.thumbnail, kind: job.previewKind, fallbackURL: job.children.first?.output)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(Workspace.displayTitle(job.title)).font(.headline).lineLimit(2)
                        HStack(spacing: 6) {
                            PlatformBadge(platform: platform)
                            Text(platform == .web ? job.site ?? job.sourceURL.host ?? "Web" : platform.name)
                            Text("· \(job.contentType)")
                        }.font(.caption).foregroundStyle(.secondary)
                        if let duration = job.mediaDuration {
                            let length = Duration.seconds(duration).formatted(.time(pattern: duration >= 3600 ? .hourMinuteSecond : .minuteSecond))
                            Label("\(job.children.count > 1 ? "Total length" : "Length"): \(length)", systemImage: "clock")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Button("View Source") { openURL(job.sourceURL) }
                        .buttonStyle(.bordered).controlSize(.regular).fixedSize()
                        .help("Open the original source in your browser")
                }
                Text("\(job.preferences.mode == .audio && job.isAlbum ? "Audio Only · " : "")\(job.preferences.preset.rawValue) · \(job.preferences.destination.lastPathComponent)")
                    .font(.caption).foregroundStyle(.secondary).help(job.preferences.destination.path)
                if job.selectionPending == true {
                    Text("Media will be selected automatically when this job starts.").font(.caption).foregroundStyle(.secondary)
                } else if job.children.count > 1 {
                    Text("\(job.children.filter { $0.stage == .completed }.count) of \(job.children.count) saved").font(.caption)
                }
                storage
                if job.stage == .completed {
                    if let elapsed = job.elapsedSeconds {
                        Label("Downloaded in \(Duration.seconds(max(1, elapsed)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)))", systemImage: "timer")
                            .font(.caption).foregroundStyle(.secondary)
                            .help("Time spent processing this download, including inspection, conversion and saving. Queue wait time is excluded.")
                    }
                    if let date = job.completedAt {
                        Text("Downloaded \(date.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if model.activeJob == job.id {
                    if let progress = model.progress {
                        ProgressView(value: progress).accessibilityValue("\(Int(progress * 100)) percent of current stage")
                    } else { ProgressView().controlSize(.small) }
                }
                if job.error != nil || job.children.contains(where: { $0.error != nil }) {
                    Text("Some media could not be saved. Review details and retry the unfinished items.").font(.caption).foregroundStyle(.red)
                    DisclosureGroup("Error details") {
                        if let error = job.error { Text(error).font(.caption).textSelection(.enabled) }
                        ForEach(job.children.filter { $0.error != nil }) { child in Text("Item \(child.index): \(child.error ?? "")").font(.caption).textSelection(.enabled) }
                    }
                    SettingsLink { Text("Tools Settings") }.font(.caption)
                }
                HStack {
                    if model.activeJob == job.id || job.stage == .waiting { Button("Cancel") { Task { await model.queue.cancel(job.id) } } }
                    if [.failed, .cancelled, .partial, .interrupted].contains(job.stage) {
                        Button(job.children.contains(where: { $0.retainedSource != nil && $0.stage != .completed }) ? "Retry / Retry Conversion" : "Retry Unfinished") { Task { await model.queue.retry(job.id) } }
                        Button("Clean Staging") { Task { do { try await model.queue.cleanup(job.id) } catch { model.status = error.localizedDescription } } }
                    }
                    if job.children.contains(where: { $0.output != nil }) { Button("Show in Finder") { model.reveal(job) } }
                    Spacer()
                    if job.stage == .completed {
                        Label("Completed", systemImage: "checkmark.circle.fill").font(.callout.weight(.medium)).foregroundStyle(.green)
                    } else { Text(job.stage.rawValue).font(.callout).foregroundStyle(.secondary) }
                }
            }.padding(6).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    @ViewBuilder private var storage: some View {
        if job.stage == .completed {
            Text("Storage: \(StorageEstimate.formatted(job.savedBytes)) saved").font(.caption).foregroundStyle(.secondary)
        } else {
            if let bytes = job.estimatedBytes {
                Text("Estimated download: ~\(StorageEstimate.formatted(bytes))").font(.caption).foregroundStyle(.secondary)
                    .help("Approximate source size. Missing metadata uses a five-minute media budget or 5 MB per photo. Conversion and retained originals can use additional storage.")
            } else { Text("Storage estimate available after inspection").font(.caption).foregroundStyle(.secondary) }
            if job.savedBytes > 0 { Text("Storage: \(StorageEstimate.formatted(job.savedBytes)) saved so far").font(.caption).foregroundStyle(.secondary) }
        }
    }
}
