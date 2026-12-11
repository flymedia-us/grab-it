import SwiftUI
import AppKit
import DownloaderCore

struct IntakeView: View {
    @Bindable var model: AppModel
    @State private var isDropTargeted = false

    private var destinationDisplay: String {
        (model.destination.path as NSString).abbreviatingWithTildeInPath
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Primary URL entry bar
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "link")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    TextField("Paste or drop a media link…", text: $model.input)
                        .textFieldStyle(.plain)
                        .lineLimit(1)
                        .onSubmit { model.grab() }
                        .accessibilityLabel("Media links")
                        .onChange(of: model.input) { _, value in
                            if value.contains(where: \.isNewline) {
                                model.input = value.split(whereSeparator: \.isNewline).joined(separator: " ")
                            }
                        }
                    if !model.input.isEmpty {
                        Button {
                            model.clearInput()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .help("Clear link field")
                        .accessibilityLabel("Clear link field")
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(isDropTargeted ? Color.accentColor : Color.primary.opacity(0.14), lineWidth: isDropTargeted ? 1.5 : 1)
                )

                Button {
                    model.pasteFromClipboard()
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .fixedSize()
                .help("Paste one or more HTTP(S) links (⌘⇧V)")

                Button {
                    model.grab()
                } label: {
                    Label(model.actionTitle, systemImage: model.hasQueuedWork ? "plus.circle.fill" : "arrow.down.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .fixedSize()
                .disabled(!model.canSubmit)
                .help("\(model.actionTitle) using current output settings (⌘Return)")
            }

            // Reflexive output controls: only show Video/Audio toggle when the link or inspected media contains video.
            if model.intakeControlsMode != .idle || model.inspecting {
                HStack(spacing: 10) {
                    switch model.intakeControlsMode {
                    case .videoCapable:
                        OutputModeSwitch(selection: $model.mode)
                            .fixedSize()
                            .onChange(of: model.mode) {
                                model.selectForMode()
                            }

                        if model.mode == .video {
                            HStack(spacing: 5) {
                                Text("Quality")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                                Picker("Resolution", selection: $model.resolutionCap) {
                                    Text("Highest available").tag(Int?.none)
                                    ForEach(AppModel.resolutionCaps, id: \.self) { cap in
                                        Text("Up to \(String(cap))p").tag(Optional(cap))
                                    }
                                }
                                .labelsHidden()
                                .controlSize(.small)
                                .frame(width: 140)
                                .onChange(of: model.resolutionCap) {
                                    model.persistSettings()
                                }
                            }
                        } else {
                            HStack(spacing: 5) {
                                Text("Format")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                                Picker("Audio format", selection: $model.audioFormat) {
                                    ForEach(AudioFormat.allCases, id: \.self) { format in
                                        Text(format.displayName).tag(format)
                                    }
                                }
                                .labelsHidden()
                                .controlSize(.small)
                                .frame(width: 140)
                                .onChange(of: model.audioFormat) {
                                    model.persistSettings()
                                }
                            }
                        }

                    case .instagramPost:
                        Label("Instagram post · Original photos & compatible video", systemImage: "photo.on.rectangle.angled")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.055), in: Capsule())
                            .help("Saves all photos and videos in the post. Click Inspect to select specific slides or extract audio from videos.")

                    case .photoOnly:
                        Label("Photos · Original image quality", systemImage: "photo")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.055), in: Capsule())
                            .help("Saves photos in their original image format without re-encoding.")

                    case .idle:
                        EmptyView()
                    }

                    Spacer(minLength: 4)

                    if model.inspecting {
                        HStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Inspecting…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("Cancel") {
                                model.cancelInspection()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    } else if !model.trimmedInput.isEmpty {
                        Button {
                            model.inspect()
                        } label: {
                            Label("Inspect", systemImage: "eye")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .fixedSize()
                        .disabled(!model.canInspect)
                        .help("Preview media and choose individual items before downloading (⌘I)")
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Compact destination bar
            HStack(spacing: 6) {
                Text("Save to")
                    .font(.caption)
                    .foregroundStyle(.tertiary)

                Button {
                    model.revealDestination()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(.secondary)
                        Text(destinationDisplay)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Open destination folder: \(model.destination.path)")

                Button("Change…") {
                    model.chooseDestination()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Spacer(minLength: 8)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(isDropTargeted ? Color.accentColor.opacity(0.06) : Color.clear)
        .animation(.easeInOut(duration: 0.16), value: model.intakeControlsMode)
        .dropDestination(for: String.self) { items, _ in
            let combined = items
                .flatMap { $0.split(whereSeparator: \.isNewline).map(String.init) }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            guard !combined.isEmpty else { return false }
            model.input = combined
            return true
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
    }
}
