import SwiftUI
import AppKit
import DownloaderCore

struct SettingsView: View {
    @Bindable var model: AppModel
    @State private var confirmMutation: Bool?

    private var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.2.1"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "3"
        return "\(AppIdentity.name) \(short) (\(build))"
    }

    var body: some View {
        TabView(selection: $model.selectedSettingsTab) {
            generalTab
                .tabItem { Label("General", systemImage: "slider.horizontal.3") }
                .tag(SettingsTab.general)
            toolsTab
                .tabItem { Label("Tools", systemImage: "wrench.and.screwdriver") }
                .tag(SettingsTab.tools)
            advancedTab
                .tabItem { Label("Advanced", systemImage: "ellipsis.circle") }
                .tag(SettingsTab.advanced)
        }
        .frame(width: 640, height: 540)
        .preferredColorScheme(model.colorMode.scheme)
        .onChange(of: model.colorMode) {
            model.applyAppearance()
        }
        .alert(
            "Confirm Homebrew changes",
            isPresented: Binding(
                get: { confirmMutation != nil },
                set: { if !$0 { confirmMutation = nil } }
            )
        ) {
            Button("Cancel", role: .cancel) { confirmMutation = nil }
            Button(confirmMutation == true ? "Update" : "Install") {
                let update = confirmMutation == true
                confirmMutation = nil
                model.mutateTools(update: update)
            }
        } message: {
            Text(
                confirmMutation == true
                    ? model.updateConfirmationMessage
                    : "Install: \(model.tools.missingFormulae.joined(separator: ", ")). These enable extraction, Instagram collections, JavaScript, and media conversion. Homebrew may install or update their required dependencies."
            )
        }
    }

    // MARK: - General Tab

    private var generalTab: some View {
        Form {
            Section("Appearance") {
                Picker("Color mode", selection: $model.colorMode) {
                    ForEach(ColorMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: model.colorMode) {
                    model.persistSettings()
                    model.applyAppearance()
                }
            }

            Section("Downloads") {
                LabeledContent("Save folder") {
                    HStack(spacing: 8) {
                        Text((model.destination.path as NSString).abbreviatingWithTildeInPath)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(model.destination.path)
                        Button("Choose…") { model.chooseDestination() }
                        Button("Reveal") { model.revealDestination() }
                    }
                }

                Picker("Default output", selection: $model.mode) {
                    ForEach(OutputMode.allCases, id: \.self) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .onChange(of: model.mode) {
                    model.selectForMode()
                }

                Picker("Default audio format", selection: $model.audioFormat) {
                    ForEach(AudioFormat.allCases, id: \.self) { format in
                        Text(format.displayName).tag(format)
                    }
                }
                .onChange(of: model.audioFormat) {
                    model.persistSettings()
                }

                Picker("Default resolution", selection: $model.resolutionCap) {
                    Text("Highest available").tag(Int?.none)
                    ForEach(AppModel.resolutionCaps, id: \.self) { cap in
                        Text("Up to \(String(cap))p").tag(Optional(cap))
                    }
                }
                .onChange(of: model.resolutionCap) {
                    model.persistSettings()
                }

                Picker("Video output preset", selection: $model.preset) {
                    ForEach(OutputPreset.allCases, id: \.self) { preset in
                        Text(preset.rawValue).tag(preset)
                    }
                }
                .onChange(of: model.preset) {
                    model.persistSettings()
                }

                Toggle("Retain originals in staging", isOn: $model.retainOriginals)
                    .onChange(of: model.retainOriginals) {
                        model.persistSettings()
                    }

                Text("Compatible for editing saves H.264/AAC MP4. Original quality preserves source codecs in Matroska (MKV). Audio Only exports M4A (AAC) or MP3 at 256 kbps.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - Tools Tab

    private var toolsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Capability summary strip
                HStack(spacing: 10) {
                    capabilityPill(
                        title: "YouTube EJS",
                        ok: model.tools.ejsVerified && model.tools.tools[.deno] != nil,
                        okLabel: "Verified",
                        failLabel: "Unverified"
                    )
                    capabilityPill(
                        title: "Hardware H.264",
                        ok: model.tools.videoToolboxVerified,
                        okLabel: "VideoToolbox Ready",
                        failLabel: "Software Fallback"
                    )
                    toolUpdatesPill
                    Spacer()
                }

                // Update check status bar
                if model.tools.tools[.brew] != nil && !model.tools.managedHomebrewFormulae.isEmpty {
                    HStack(spacing: 8) {
                        if model.hasToolUpdates {
                            Label(model.toolUpdateBannerMessage, systemImage: "arrow.down.circle.fill")
                                .font(.caption)
                                .foregroundStyle(model.availableToolUpdates.contains(where: { $0.formula == "yt-dlp" }) ? .orange : Color.accentColor)
                        } else if case .checked(let date) = model.toolUpdateCheckState {
                            Label(
                                "All Homebrew-managed tools are up to date · Checked \(date.formatted(date: .omitted, time: .shortened))",
                                systemImage: "checkmark.circle.fill"
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        } else if case .failed(let reason) = model.toolUpdateCheckState {
                            Label("Update check unavailable: \(reason)", systemImage: "exclamationmark.triangle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        } else if model.checkingToolUpdates {
                            HStack(spacing: 6) {
                                ProgressView()
                                    .controlSize(.mini)
                                Text("Checking Homebrew for newer tool versions…")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 8)
                        Button("Check for Updates") {
                            model.checkForToolUpdates(showMainWindowBanner: false)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(!model.canCheckToolUpdates)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        (model.hasToolUpdates ? Color.accentColor : Color.primary).opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                }

                // Tool rows
                VStack(spacing: 8) {
                    ForEach(ToolName.allCases, id: \.self) { name in
                        toolRow(name)
                    }
                }

                if !model.tools.issues.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(model.tools.issues, id: \.self) { issue in
                            Label(issue, systemImage: "info.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                // Homebrew prefix & actions
                HStack(spacing: 8) {
                    Button("Choose Homebrew Prefix…") { model.chooseBrewPrefix() }
                        .disabled(model.busy)
                    if model.brewPrefix != nil {
                        Button("Reset Prefix") { model.clearBrewPrefix() }
                            .disabled(model.busy)
                    }
                    Spacer()
                    Button("Recheck") { Task { await model.recheck() } }
                        .disabled(model.busy)
                    #if DIRECT_EDITION
                    Button("Install Missing…") { confirmMutation = false }
                        .disabled(model.busy || model.tools.missingFormulae.isEmpty || model.tools.tools[.brew] == nil)
                    Button(model.hasToolUpdates ? "Update Tools (\(model.availableToolUpdates.count))…" : "Update Tools…") { confirmMutation = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.busy || model.tools.tools[.brew] == nil)
                    #endif
                }

                if model.tools.tools[.brew] == nil {
                    HStack(spacing: 8) {
                        Text("Install Homebrew yourself, then click Recheck. Grab It does not install Homebrew.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Link("Open brew.sh", destination: URL(string: "https://brew.sh")!)
                            .font(.caption)
                    }
                }

                if model.installing {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Homebrew is working…")
                            .font(.callout)
                        Spacer()
                        Button("Cancel") { model.cancelInstallation() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .padding(10)
                    .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }

                if !model.installerLog.isEmpty {
                    DisclosureGroup("Tool output") {
                        ScrollView {
                            Text(model.installerLog)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 160)
                        .padding(8)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .font(.callout)
                }

                if let notice = model.statusNotice {
                    Text(notice.message)
                        .foregroundStyle(notice.severity == .success ? .green : notice.severity == .warning ? .orange : .red)
                        .font(.caption)
                }
            }
            .padding(18)
        }
    }

    private func capabilityPill(title: String, ok: Bool, okLabel: String, failLabel: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? .green : .orange)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(ok ? okLabel : failLabel)
                    .font(.caption.weight(.medium))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder((ok ? Color.green : Color.orange).opacity(0.25), lineWidth: 1)
        )
    }

    private var toolUpdatesPill: some View {
        let count = model.availableToolUpdates.count
        let tint: Color
        let label: String
        let symbol: String
        if model.checkingToolUpdates {
            tint = .accentColor
            label = "Checking…"
            symbol = "arrow.triangle.2.circlepath"
        } else if count > 0 {
            tint = model.availableToolUpdates.contains(where: { $0.formula == "yt-dlp" }) ? .orange : .accentColor
            label = count == 1 ? "1 update available" : "\(count) updates available"
            symbol = "arrow.down.circle.fill"
        } else if case .checked = model.toolUpdateCheckState {
            tint = .green
            label = "Up to date"
            symbol = "checkmark.circle.fill"
        } else if case .failed = model.toolUpdateCheckState {
            tint = .orange
            label = "Check failed"
            symbol = "exclamationmark.triangle.fill"
        } else {
            tint = .secondary
            label = model.tools.tools[.brew] == nil ? "Homebrew needed" : "Not checked"
            symbol = "info.circle.fill"
        }
        return HStack(spacing: 6) {
            if model.checkingToolUpdates {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Tool Updates")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(label)
                    .font(.caption.weight(.medium))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(tint.opacity(0.25), lineWidth: 1)
        )
    }

    private func toolRow(_ name: ToolName) -> some View {
        let tool = model.tools.tools[name]
        let hasOverride = model.toolOverrides[name] != nil
        let update = model.availableUpdate(for: name)
        return HStack(spacing: 10) {
            Image(systemName: tool != nil ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(tool != nil ? .green : .red)
                .font(.callout)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(name.rawValue)
                        .font(.callout.weight(.semibold))
                    if let tool {
                        if tool.homebrewOwned {
                            Text("Homebrew")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                        if hasOverride {
                            Text("Custom")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Color.accentColor.opacity(0.12), in: Capsule())
                        }
                        if let update {
                            let badgeColor: Color = update.formula == "yt-dlp" ? .orange : .accentColor
                            Text("Update \(update.availableVersion)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(badgeColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(badgeColor.opacity(0.14), in: Capsule())
                        }
                    } else {
                        Text("Missing")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.red)
                    }
                }
                if let tool {
                    Text(shortVersion(tool.version))
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let update {
                        Text("Newer version available: \(update.installedVersion) → \(update.availableVersion)")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(update.formula == "yt-dlp" ? .orange : Color.accentColor)
                            .lineLimit(1)
                    }
                    Text(tool.path.path)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
            }

            Spacer(minLength: 8)

            if hasOverride {
                Button("Reset") { model.clearToolOverride(name) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(model.busy)
            }

            Button("Browse…") { model.chooseTool(name) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(model.busy)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func shortVersion(_ raw: String) -> String {
        if let range = raw.range(of: " Copyright") {
            return String(raw[..<range.lowerBound])
        }
        return raw
    }

    // MARK: - Advanced Tab

    private var advancedTab: some View {
        Form {
            Section("Privacy") {
                Text("Downloads public media only. No browser-session import, cookie-file selection, or account login.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Diagnostics") {
                Button("Export Diagnostics…") { model.exportDiagnostics() }
                Text("Exports tool versions, capability flags, and queue stage counts. Media links, titles, file paths, session data, and engine logs are omitted.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Queue History") {
                Button("Clear Finished History") {
                    Task { await model.queue.clearFinished() }
                }
                .disabled(!model.hasFinishedJobs)
                Text("Clearing history keeps exported files. Clean Staging in a queue card removes retained intermediates separately.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("About") {
                LabeledContent("Version", value: appVersion)
            }
        }
        .formStyle(.grouped)
    }
}
