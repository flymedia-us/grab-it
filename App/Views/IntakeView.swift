import SwiftUI
import AppKit
import DownloaderCore
struct IntakeView: View {
    @Bindable var model: AppModel
    var caps: [Int] {
        let max = model.inspections.flatMap { $0.collection.items }.flatMap(\.variants).map(\.resolution).max() ?? 0
        return [2160,1440,1080,720,480].filter { $0 <= max }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Paste a media link", text: $model.input, axis: .vertical).lineLimit(1...3).textFieldStyle(.roundedBorder).onSubmit { model.inspect() }.accessibilityLabel("Media links")
                Button("Paste") { model.input = NSPasteboard.general.string(forType: .string) ?? "" }.help("Paste one or more HTTP(S) links")
                Button(model.inspecting ? "Inspecting…" : "Inspect") { model.inspect() }.disabled(model.inspecting || model.installing || model.checkingTools || model.input.isEmpty)
            }
            HStack {
                Picker("Output", selection: $model.mode) { ForEach(OutputMode.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).frame(width: 230).onChange(of: model.mode) { model.selectForMode() }
                Spacer()
                Picker("Resolution", selection: $model.resolutionCap) {
                    Text("Highest available").tag(Int?.none)
                    ForEach(caps, id: \.self) { cap in Text("Up to \(cap)p").tag(Optional(cap)) }
                }.frame(width: 230).disabled(model.mode == .audio || model.inspections.flatMap { $0.collection.items }.allSatisfy { $0.kind == .image })
            }
            HStack {
                Label(model.destination.lastPathComponent, systemImage: "folder").help(model.destination.path).lineLimit(1)
                Button("Change…") { model.chooseDestination() }
                Spacer()
                Text("M4A (AAC)").foregroundStyle(.secondary).opacity(model.mode == .audio ? 1 : 0)
            }.font(.callout)
            DisclosureGroup("Advanced") {
                Picker("Output preset", selection: $model.preset) { ForEach(OutputPreset.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.disabled(model.mode == .audio)
                Toggle("Retain originals in app staging", isOn: $model.retainOriginals)
                Text("Compatible output uses H.264/AAC. Sources are selected independently; conversion may be required.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .dropDestination(for: String.self) { items, _ in model.input = items.joined(separator: "\n"); return true }
    }
}
