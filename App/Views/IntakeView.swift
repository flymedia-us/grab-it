import SwiftUI
import AppKit
import DownloaderCore

struct IntakeView: View {
    @Bindable var model: AppModel
    @State private var showAdvanced = false
    @State private var isDropTargeted = false

    private var destinationDisplay: String {
        (model.destination.path as NSString).abbreviatingWithTildeInPath
    }

    private var hasNonDefaultAdvanced: Bool {
        model.preset != .compatible || model.retainOriginals
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Primary URL entry bar
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "link")
                        .font(.callout)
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
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(isDropTargeted ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: isDropTargeted ? 1.5 : 1)
                )

                Button {
                    model.pasteFromClipboard()
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .help("Paste one or more HTTP(S) links (⌘⇧V)")

                Button {
                    model.grab()
                } label: {
                    Label(model.actionTitle, systemImage: model.hasQueuedWork ? "plus.circle.fill" : "arrow.down.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(!model.canSubmit)
                .help("\(model.actionTitle) using current output settings (⌘Return)")
            }

            // Reflexive output controls: only show Video/Audio toggle when the link or inspected media contains video.
            if model.intakeControlsMode != .idle || model.inspecting {
                HStack(spacing: 12) {
                    switch model.intakeControlsMode {
                    case .videoCapable:
                        OutputModeSwitch(selection: $model.mode)
                            .fixedSize()
                            .onChange(of: model.mode) {
                                model.selectForMode()
                            }

                        if model.mode == .video {
                            HStack(spacing: 6) {
                                Text("Quality")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                                Picker("Resolution", selection: $model.resolutionCap) {
                                    Text("Highest available").tag(Int?.none)
                                    ForEach(AppModel.resolutionCaps, id: \.self) { cap in
                                        Text("Up to \(String(cap))p").tag(Optional(cap))
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 152)
                                .onChange(of: model.resolutionCap) {
                                    model.persistSettings()
                                }
                            }
                        } else {
                            HStack(spacing: 6) {
                                Text("Format")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                                Picker("Audio format", selection: $model.audioFormat) {
                                    ForEach(AudioFormat.allCases, id: \.self) { format in
                                        Text(format.displayName).tag(format)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 152)
                                .onChange(of: model.audioFormat) {
                                    model.persistSettings()
                                }
                            }
                        }

                    case .instagramPost:
                        Label("Instagram post · Original photos & compatible video", systemImage: "photo.on.rectangle.angled")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.055), in: Capsule())
                            .help("Saves all photos and videos in the post. Click Inspect to select specific slides or extract audio from videos.")

                    case .photoOnly:
                        Label("Photos · Original image quality", systemImage: "photo")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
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
                                .font(.callout)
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
                        .controlSize(.regular)
                        .disabled(!model.canInspect)
                        .help("Preview media and choose individual items before downloading (⌘I)")
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Divider()
                .opacity(0.5)

            // Destination folder and Advanced options toggle
            HStack(spacing: 8) {
                Button {
                    model.revealDestination()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(.secondary)
                        Text(destinationDisplay)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .font(.callout)
                }
                .buttonStyle(.plain)
                .help("Open destination folder: \(model.destination.path)")

                Button("Change…") {
                    model.chooseDestination()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer(minLength: 8)

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        showAdvanced.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        if hasNonDefaultAdvanced {
                            Circle()
                                .fill(Color.accentColor)
                                .frame(width: 6, height: 6)
                        }
                        Text("Advanced")
                            .font(.callout)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .rotationEffect(.degrees(showAdvanced ? 90 : 0))
                    }
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            if showAdvanced {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Text("Output preset")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Picker("Output preset", selection: $model.preset) {
                            ForEach(OutputPreset.allCases, id: \.self) { preset in
                                Text(preset.rawValue).tag(preset)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: 220)
                        .disabled(model.mode == .audio)
                        .onChange(of: model.preset) {
                            model.persistSettings()
                        }
                        Spacer()
                        Toggle("Retain originals in staging", isOn: $model.retainOriginals)
                            .font(.callout)
                            .toggleStyle(.checkbox)
                            .onChange(of: model.retainOriginals) {
                                model.persistSettings()
                            }
                    }
                    Text("Compatible output uses H.264/AAC MP4. Original quality preserves source codecs in Matroska (MKV). Audio Only exports M4A (AAC) or MP3 at 256 kbps.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(16)
        .animation(.easeInOut(duration: 0.18), value: model.intakeControlsMode)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.09),
                    lineWidth: isDropTargeted ? 2 : 1
                )
        )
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
