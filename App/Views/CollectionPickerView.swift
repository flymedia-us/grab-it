import SwiftUI
import DownloaderCore
struct CollectionPickerView: View {
    @Binding var entry: Inspection
    @Bindable var model: AppModel
    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                Text(entry.collection.title).font(.headline).lineLimit(2)
                Text("\(entry.collection.site) · \(entry.collection.items.count) item(s)").font(.caption).foregroundStyle(.secondary)
                ForEach(entry.collection.items) { item in
                    HStack(spacing: 10) {
                        Toggle(isOn: Binding(get: { entry.selected.contains(item.id) }, set: { if $0 { entry.selected.insert(item.id) } else { entry.selected.remove(item.id) } })) { Text("\(item.index). \(item.kind.rawValue.capitalized)") }.disabled(!model.eligible(item))
                        if let url = item.thumbnail, ["http", "https"].contains(url.scheme ?? "") {
                            MediaPreviewView(url: url, kind: item.kind)
                        }
                        Spacer()
                        if let duration = item.duration { Text(Duration.seconds(duration).formatted(.time(pattern: .minuteSecond))).font(.caption).foregroundStyle(.secondary) }
                        if model.mode == .video && item.hasAudio == false && item.kind != .image { Text("Source has no audio").font(.caption).foregroundStyle(.secondary) }
                        if !model.eligible(item) { Text("No audio").font(.caption).foregroundStyle(.secondary) }
                        else if let choice = try? SourcePlanner.choose(item, preferences: .init(mode: model.mode, preset: model.preset, resolutionCap: model.resolutionCap, destination: model.destination)), item.kind != .image {
                            VStack(alignment: .trailing) {
                                if let res = choice.expectedResolution { Text("\(res)p source").font(.caption) }
                                if choice.needsDownscale { Text("Downscale required").font(.caption).foregroundStyle(.secondary) }
                                else if model.preset == .compatible && item.variants.last?.videoCodec?.hasPrefix("avc") != true { Text("Conversion may be required").font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                if !entry.collection.completenessVerified { Text("Incomplete extraction — downloading is disabled.").foregroundStyle(.red).font(.caption) }
                HStack {
                    Button("Select All") { entry.selected = Set(entry.collection.items.filter { model.eligible($0) }.map(\.id)) }
                    Button("Dismiss") { model.inspections.removeAll { $0.id == entry.id } }
                    Spacer()
                    Button("Add \(entry.selected.count) item(s) to Queue") { Task { await model.enqueue(entry.id) } }.buttonStyle(.borderedProminent).disabled(entry.selected.isEmpty || !entry.collection.completenessVerified || model.installing)
                }
                if entry.collection.items.contains(where: { $0.kind == .image }) && model.mode == .video { Text("Selected photos will be saved as image files.").font(.caption).foregroundStyle(.secondary) }
            }.padding(4)
        }
    }
}
