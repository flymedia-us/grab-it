import SwiftUI
import DownloaderCore

struct MainWindow: View {
    @Bindable var model: AppModel
    @State private var confirmToolUpdate = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                if model.installing {
                    HStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Updating Homebrew tools…")
                            .font(.callout)
                        Spacer()
                        ToolsSettingsButton(model: model) {
                            Text("View Output")
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                        .fixedSize()
                        Button("Cancel") {
                            model.cancelInstallation()
                        }
                        .buttonStyle(.bordered)
                        .buttonBorderShape(.capsule)
                        .controlSize(.small)
                        .fixedSize()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color.accentColor.opacity(0.22), lineWidth: 1)
                    )
                } else if model.showsToolUpdateBanner {
                    ToolUpdateBanner(
                        model: model,
                        message: model.toolUpdateBannerMessage,
                        highlightsYtDlp: model.availableToolUpdates.contains(where: { $0.formula == "yt-dlp" }),
                        canUpdate: !model.busy && model.tools.tools[.brew] != nil,
                        onUpdate: { confirmToolUpdate = true },
                        onDismiss: { model.dismissToolUpdateBanner() }
                    )
                }

                if let notice = model.statusNotice {
                    StatusBanner(notice: notice) {
                        model.dismissStatus()
                    }
                }

                if !model.failedInspections.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(model.failedInspections) { failure in
                            FailedInspectionCard(failure: failure, model: model)
                        }
                    }
                }

                if !model.inspections.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Inspected Media")
                            .font(.headline)
                        ForEach(model.inspections) { entry in
                            CollectionPickerView(entry: entry, model: model)
                        }
                    }
                    Divider()
                        .padding(.vertical, 2)
                }

                QueueView(model: model)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                IntakeView(model: model)
                Divider()
            }
            .background(.bar)
        }
        .frame(minWidth: 620, minHeight: 480)
        .background(Color(nsColor: .windowBackgroundColor))
        .preferredColorScheme(model.colorMode.scheme)
        .onChange(of: model.colorMode) {
            model.applyAppearance()
        }
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                if model.checkingTools {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Checking tools…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 6)
                } else if model.toolsNeedAttention {
                    ToolsSettingsButton(model: model) {
                        Label("Tools Setup", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    .help("Some required media tools are missing or unverified. Click to open Tools Settings.")
                } else if model.hasToolUpdates {
                    ToolsSettingsButton(model: model) {
                        Label(
                            model.availableToolUpdates.count == 1 ? "1 Tool Update" : "\(model.availableToolUpdates.count) Tool Updates",
                            systemImage: "arrow.down.circle.fill"
                        )
                        .foregroundStyle(model.availableToolUpdates.contains(where: { $0.formula == "yt-dlp" }) ? .orange : Color.accentColor)
                    }
                    .help(model.toolUpdateBannerMessage)
                }

                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                }
                .help("Open Grab It Settings (⌘,)")
            }
        }
        .alert("Confirm Homebrew changes", isPresented: $confirmToolUpdate) {
            Button("Cancel", role: .cancel) { confirmToolUpdate = false }
            Button("Update") {
                confirmToolUpdate = false
                model.mutateTools(update: true)
            }
        } message: {
            Text(model.updateConfirmationMessage)
        }
    }
}

struct ToolsSettingsButton<Label: View>: View {
    @Bindable var model: AppModel
    @Environment(\.openSettings) private var openSettings
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            model.selectedSettingsTab = .tools
            openSettings()
        } label: {
            label()
        }
    }
}

private struct ToolUpdateBanner: View {
    @Bindable var model: AppModel
    let message: String
    let highlightsYtDlp: Bool
    let canUpdate: Bool
    let onUpdate: () -> Void
    let onDismiss: () -> Void

    private var tint: Color {
        highlightsYtDlp ? .orange : .accentColor
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "arrow.down.circle.fill")
                .foregroundStyle(tint)
            Text(message)
                .font(.callout)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Tool update available: \(message)")

            #if DIRECT_EDITION
            Button("Update Tools…", action: onUpdate)
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.regular)
                .fixedSize()
                .disabled(!canUpdate)
            #endif

            ToolsSettingsButton(model: model) {
                Text("Tools Settings")
            }
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.regular)
            .fixedSize()

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Dismiss update notice")
            .accessibilityLabel("Dismiss tool update notice")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tint.opacity(0.24), lineWidth: 1)
        )
    }
}

private struct StatusBanner: View {
    let notice: StatusNotice
    let dismiss: () -> Void

    private var tint: Color {
        switch notice.severity {
        case .error: .red
        case .warning: .orange
        case .info: .accentColor
        case .success: .green
        }
    }

    private var icon: String {
        switch notice.severity {
        case .error: "exclamationmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .info: "info.circle.fill"
        case .success: "checkmark.circle.fill"
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(tint)
            Text(notice.message)
                .font(.callout)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Status: \(notice.message)")
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Dismiss message")
            .accessibilityLabel("Dismiss status message")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(tint.opacity(0.24), lineWidth: 1)
        )
    }
}

private struct FailedInspectionCard: View {
    let failure: FailedInspection
    @Bindable var model: AppModel

    private var suggestsToolUpdate: Bool {
        YtDlpAdapter.suggestsToolUpdate(failure.message)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                Text(URL(string: failure.input)?.host ?? "Invalid media link")
                    .font(.headline)
                Spacer()
                Button {
                    model.failedInspections.removeAll { $0.id == failure.id }
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss failed inspection")
            }

            Text(
                suggestsToolUpdate
                    ? "YouTube playback challenge failed — your installed yt-dlp may be outdated. Update tools in Tools Settings, then retry."
                    : "Inspection failed"
            )
            .font(.callout)
            .foregroundStyle(.red)

            DisclosureGroup("Details") {
                Text(failure.message)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }
            .font(.caption)

            HStack(spacing: 8) {
                Button("Retry") {
                    model.input = failure.input
                    model.failedInspections.removeAll { $0.id == failure.id }
                    model.inspect()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(model.inspecting || model.installing || model.checkingTools)

                ToolsSettingsButton(model: model) {
                    Text("Tools Settings")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize()

                Spacer()

                Button("Dismiss") {
                    model.failedInspections.removeAll { $0.id == failure.id }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(14)
        .background(Color.red.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.red.opacity(0.22), lineWidth: 1)
        )
    }
}
