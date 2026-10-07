import SwiftUI
import DownloaderCore
struct CollectionPickerView: View {
    @Environment(\.openURL) private var openURL
    @Bindable var entry: Inspection
    @Bindable var model: AppModel
    var estimatedBytes: Int64 {
        entry.collection.items.filter { entry.selected.contains($0.id) }.reduce(0) { $0 + StorageEstimate.bytes(for: $1, preferences: model.preferences) }
    }
    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    PlatformBadge(platform: SourcePlatform.identify(entry.collection.sourceURL, site: entry.collection.site))
                    Text(Workspace.displayTitle(entry.collection.title)).font(.headline).lineLimit(2)
                    Spacer()
                    Button("View Source") { openURL(entry.collection.sourceURL) }
                        .buttonStyle(.bordered).controlSize(.regular)
                        .help("Open the original source in your browser")
                }
                Text("\(entry.collection.site)\(entry.collection.items.count > 1 && SourcePlatform.identify(entry.collection.sourceURL, site: entry.collection.site) == .instagram ? " · Carousel" : "") · \(entry.collection.items.count) item(s)").font(.caption).foregroundStyle(.secondary)
                Text("Estimated download: ~\(StorageEstimate.formatted(estimatedBytes))").font(.caption).foregroundStyle(.secondary)
                    .help("Approximate source size for selected items. Missing metadata uses a five-minute media budget or 5 MB per photo. Conversion and retained originals can use additional storage.")
                ForEach(entry.collection.items) { item in
                    HStack(spacing: 10) {
                        Toggle(isOn: Binding(get: { entry.selected.contains(item.id) }, set: { if $0 { entry.selected.insert(item.id) } else { entry.selected.remove(item.id) } })) { Text("\(item.index). \(item.kind.rawValue.capitalized)") }.disabled(!model.eligible(item))
                        MediaPreviewView(url: item.thumbnail, kind: item.kind)
                        Spacer()
                        if let duration = item.duration, duration.isFinite, duration > 0, duration < 1_000_000_000, item.kind != .image {
                            Text(Duration.seconds(duration).formatted(.time(pattern: duration >= 3600 ? .hourMinuteSecond : .minuteSecond))).font(.caption).foregroundStyle(.secondary)
                        }
                        if model.mode == .video && item.hasAudio == false && item.kind != .image { Text("Source has no audio").font(.caption).foregroundStyle(.secondary) }
                        if !model.eligible(item) { Text("No audio").font(.caption).foregroundStyle(.secondary) }
                        else if let choice = try? SourcePlanner.choose(item, preferences: .init(mode: model.mode, preset: model.preset, resolutionCap: model.resolutionCap, destination: model.destination)), item.kind != .image {
                            VStack(alignment: .trailing) {
                                if let res = choice.expectedResolution { Text("\(String(res))p source").font(.caption) }
                                if choice.needsDownscale { Text("Downscale required").font(.caption).foregroundStyle(.secondary) }
                                else if model.preset == .compatible && item.variants.last?.videoCodec?.hasPrefix("avc") != true { Text("Conversion may be required").font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                if !entry.collection.completenessVerified { Text("Incomplete extraction — downloading is disabled.").foregroundStyle(.red).font(.caption) }
                HStack {
                    Button("Select All") { entry.selected = Set(entry.collection.items.filter { model.eligible($0) }.map(\.id)) }
                    Button("Dismiss") { model.dismissInspection(entry.id) }
                    Spacer()
                    Button(model.actionTitle) { Task { await model.enqueue(entry.id) } }.buttonStyle(.borderedProminent).disabled(entry.selected.isEmpty || !entry.collection.completenessVerified || model.installing || model.submitting)
                        .help("Download the selected items using the current output settings")
                }
                if entry.collection.items.contains(where: { $0.kind == .image }) && model.mode == .video { Text("Selected photos will be saved as image files.").font(.caption).foregroundStyle(.secondary) }
            }.padding(4)
        }
    }
}
