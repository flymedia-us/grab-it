import SwiftUI
import DownloaderCore
struct QueueView: View {
    @Bindable var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Queue").font(.headline); Spacer(); Button("Clear Finished") { Task { await model.queue.clearFinished() } }.disabled(model.jobs.isEmpty || model.activeJob != nil) }
            if model.jobs.isEmpty { Text("Inspected media and queued downloads appear here.").font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 100) }
            ForEach(model.jobs) { job in
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack { Text(job.title).font(.headline).lineLimit(1); Spacer(); Text(job.stage.rawValue).font(.callout) }
                        Text("\(job.preferences.mode.rawValue) · \(job.preferences.preset.rawValue) · \(job.preferences.destination.lastPathComponent)").font(.caption).foregroundStyle(.secondary).help(job.preferences.destination.path)
                        Text("\(job.children.filter { $0.stage == .completed }.count) of \(job.children.count) saved").font(.caption)
                        if model.activeJob == job.id {
                            if let progress = model.progress { ProgressView(value: progress).accessibilityValue("\(Int(progress*100)) percent of current stage") } else { ProgressView().controlSize(.small) }
                            Button("Cancel") { Task { await model.queue.cancel(job.id) } }
                        } else if job.stage == .waiting { Button("Cancel") { Task { await model.queue.cancel(job.id) } } }
                        if job.error != nil || job.children.contains(where: { $0.error != nil }) {
                            Text("Some media could not be saved. Review details and retry the unfinished items.").font(.caption).foregroundStyle(.red)
                            DisclosureGroup("Error details") {
                                if let error = job.error { Text(error).font(.caption).textSelection(.enabled) }
                                ForEach(job.children.filter { $0.error != nil }) { child in Text("Item \(child.index): \(child.error ?? "")").font(.caption).textSelection(.enabled) }
                            }
                            SettingsLink { Text("Tools Settings") }.font(.caption)
                        }
                        HStack {
                            if [.failed, .cancelled, .partial, .interrupted].contains(job.stage) {
                                Button(job.children.contains(where: { $0.retainedSource != nil && $0.stage != .completed }) ? "Retry / Retry Conversion" : "Retry Unfinished") { Task { await model.queue.retry(job.id) } }
                                Button("Clean Staging") { Task { do { try await model.queue.cleanup(job.id) } catch { model.status = error.localizedDescription } } }
                            }
                            if job.children.contains(where: { $0.output != nil }) { Button("Show in Finder") { model.reveal(job) } }
                        }
                    }.padding(4).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}
