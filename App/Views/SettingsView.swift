import SwiftUI
import AppKit
import DownloaderCore
struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var confirmMutation: Bool?
    var body: some View {
        TabView {
            Form {
                Picker("Color mode", selection: $model.colorMode) {
                    ForEach(ColorMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.onChange(of: model.colorMode) { model.persistSettings() }
                LabeledContent("Default folder", value: model.destination.path)
                Button("Choose Folder…") { model.chooseDestination() }
                Picker("Default output", selection: $model.mode) { ForEach(OutputMode.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                Picker("Default preset", selection: $model.preset) { ForEach(OutputPreset.allCases, id: \.self) { Text($0.rawValue).tag($0) } }
                Toggle("Retain originals", isOn: $model.retainOriginals)
                Button("Save Defaults") { model.persistSettings() }
                Text("No account or subscription. Media stays on this Mac.").font(.caption).foregroundStyle(.secondary)
            }.formStyle(.grouped).tabItem { Label("General", systemImage: "slider.horizontal.3") }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(ToolName.allCases, id: \.self) { name in
                        HStack {
                            VStack(alignment: .leading) { Text(name.rawValue).font(.headline); if let tool = model.tools.tools[name] { Text(tool.version).font(.caption); Text(tool.path.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) } else { Text("Missing").foregroundStyle(.red) } }
                            Spacer(); Button("Browse…") { model.chooseTool(name) }.disabled(model.busy)
                        }
                    }
                    Text(model.tools.ejsVerified ? "YouTube EJS verified" : "YouTube EJS unverified").font(.caption)
                    Text(model.tools.videoToolboxVerified ? "Hardware H.264 probe passed" : "Hardware H.264 unavailable; software capability checked").font(.caption)
                    ForEach(model.tools.issues, id: \.self) { Text($0).font(.caption).foregroundStyle(.secondary) }
                    Button("Choose Homebrew Prefix…") { model.chooseBrewPrefix() }.disabled(model.busy)
                    HStack {
                        Button("Recheck") { Task { await model.recheck() } }.disabled(model.busy)
                        #if DIRECT_EDITION
                        Button("Install Missing Tools…") { confirmMutation = false }.disabled(model.busy || model.tools.missingFormulae.isEmpty || model.tools.tools[.brew] == nil)
                        Button("Update Tools…") { confirmMutation = true }.disabled(model.busy || model.tools.tools[.brew] == nil)
                        #endif
                    }
                    if model.tools.tools[.brew] == nil { Text("Install Homebrew yourself, then recheck. The app does not install Homebrew.").font(.caption); Link("Open Homebrew Website", destination: URL(string: "https://brew.sh")!) }
                    if model.installing { ProgressView("Homebrew is working…"); Button("Cancel Install/Update") { model.cancelInstallation() } }
                    if !model.installerLog.isEmpty { DisclosureGroup("Tool output") { Text(model.installerLog).font(.system(.caption, design: .monospaced)).textSelection(.enabled) } }
                    if let status = model.status { Text(status).foregroundStyle(.red).font(.caption) }
                }.padding()
            }.tabItem { Label("Tools", systemImage: "wrench.and.screwdriver") }
            Form {
                Text("Downloads public media only. No browser-session import, cookie-file selection or account login.").font(.caption).foregroundStyle(.secondary)
                Button("Export Diagnostics…") { model.exportDiagnostics() }
                Text("Exports tool versions, capability flags and queue stage counts. Media links, titles, file paths, session data and engine logs are omitted.").font(.caption).foregroundStyle(.secondary)
                Button("Clear Finished History") { Task { await model.queue.clearFinished() } }.disabled(model.activeJob != nil || model.jobs.isEmpty)
                Text("Clearing history keeps exported files. Clean Staging in a queue row removes retained intermediates separately.").font(.caption).foregroundStyle(.secondary)
            }.formStyle(.grouped).tabItem { Label("Advanced", systemImage: "ellipsis.circle") }
        }.frame(width: 630, height: 520)
        .preferredColorScheme(model.colorMode.scheme)
        .alert("Confirm Homebrew changes", isPresented: Binding(get: { confirmMutation != nil }, set: { if !$0 { confirmMutation = nil } })) {
            Button("Cancel", role: .cancel) { confirmMutation = nil }
            Button(confirmMutation == true ? "Update" : "Install") { let update = confirmMutation == true; confirmMutation = nil; model.mutateTools(update: update) }
        } message: {
            Text(confirmMutation == true ? "Update only the relevant Homebrew-owned tool formulae. Homebrew may update their required dependencies." : "Install: \(model.tools.missingFormulae.joined(separator: ", ")). These enable extraction, Instagram collections, JavaScript and media conversion. Homebrew may install or update their required dependencies.")
        }
    }
}
