import SwiftUI
import DownloaderCore
struct MainWindow: View {
    @Bindable var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            IntakeView(model: model)
            if let status = model.status { Text(status).font(.callout).foregroundStyle(.red).textSelection(.enabled).accessibilityLabel("Status: \(status)") }
            if model.checkingTools { ProgressView("Checking tools…") }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(model.failedInspections) { failure in
                        GroupBox {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(URL(string: failure.input)?.host ?? "Invalid media link").font(.headline)
                                Text("Inspection failed").foregroundStyle(.red)
                                DisclosureGroup("Details") { Text(failure.message).font(.caption).textSelection(.enabled) }
                                HStack {
                                    Button("Retry") { model.input = failure.input; model.failedInspections.removeAll { $0.id == failure.id }; model.inspect() }.disabled(model.inspecting || model.installing || model.checkingTools)
                                    SettingsLink { Text("Tools Settings") }
                                    Button("Dismiss") { model.failedInspections.removeAll { $0.id == failure.id } }
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    ForEach(model.inspections) { entry in CollectionPickerView(entry: entry, model: model) }
                    if !model.inspections.isEmpty { Divider() }
                    QueueView(model: model)
                }
            }
        }
        .padding(20).frame(minWidth: 600, minHeight: 440)
        .preferredColorScheme(model.colorMode.scheme)
        .toolbar { ToolbarItem { SettingsLink { Label("Settings", systemImage: "gearshape") } } }
    }
}
