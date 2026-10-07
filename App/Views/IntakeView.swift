import SwiftUI
import AppKit
import DownloaderCore
struct IntakeView: View {
    @Bindable var model: AppModel
    let caps = [2160, 1440, 1080, 720, 480]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Paste a media link", text: $model.input).lineLimit(1).textFieldStyle(.roundedBorder).onSubmit { model.grab() }.accessibilityLabel("Media links")
                    .onChange(of: model.input) { _, value in
                        if value.contains(where: \.isNewline) { model.input = value.split(whereSeparator: \.isNewline).joined(separator: " ") }
                    }
                Button("Paste") { model.input = NSPasteboard.general.string(forType: .string) ?? "" }.help("Paste one or more HTTP(S) links")
                Button(model.actionTitle) { model.grab() }.buttonStyle(.borderedProminent).disabled(!model.canSubmit)
            }
            HStack {
                Button(model.inspecting ? "Inspecting…" : "Inspect") { model.inspect() }
                    .buttonStyle(.bordered).controlSize(.small).tint(.secondary).foregroundStyle(.secondary)
                    .disabled(model.inspecting || model.submitting || model.installing || model.checkingTools || model.input.isEmpty)
                    .help("Optional: preview media and choose individual items before downloading")
                if model.inspecting { ProgressView().controlSize(.mini) }
                Spacer()
                if model.hasQueuedWork { Text("New downloads will run in queue order.").font(.caption).foregroundStyle(.secondary) }
            }
            HStack {
                Text("Output").fixedSize(horizontal: true, vertical: false)
                OutputModeSwitch(selection: $model.mode).fixedSize().onChange(of: model.mode) { model.selectForMode() }
                Spacer()
                HStack(spacing: 8) {
                    Text("Resolution").fixedSize(horizontal: true, vertical: false)
                    Picker("Resolution", selection: $model.resolutionCap) {
                        Text("Highest available").tag(Int?.none)
                        ForEach(caps, id: \.self) { cap in Text("Up to \(String(cap))p").tag(Optional(cap)) }
                    }.labelsHidden().frame(width: 160).disabled(model.mode == .audio)
                }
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
        .dropDestination(for: String.self) { items, _ in model.input = items.joined(separator: " "); return true }
    }
}
