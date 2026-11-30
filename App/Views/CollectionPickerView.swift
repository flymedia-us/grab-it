import SwiftUI
import DownloaderCore

struct CollectionPickerView: View {
    @Environment(\.openURL) private var openURL
    @Bindable var entry: Inspection
    @Bindable var model: AppModel

    private var platform: SourcePlatform {
        SourcePlatform.identify(entry.collection.sourceURL, site: entry.collection.site)
    }

    private var eligibleIDs: Set<String> {
        Set(entry.collection.items.filter { model.eligible($0, in: entry.collection) }.map(\.id))
    }

    private var allEligibleSelected: Bool {
        !eligibleIDs.isEmpty && eligibleIDs.isSubset(of: entry.selected)
    }

    var estimatedBytes: Int64 {
        let prefs = model.effectivePreferences(for: entry.collection)
        return entry.collection.items
            .filter { entry.selected.contains($0.id) }
            .reduce(0) { $0 + StorageEstimate.bytes(for: $1, preferences: prefs) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    Text(Workspace.displayTitle(entry.collection.title))
                        .font(.headline)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button {
                        model.dismissInspection(entry.id)
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 22, height: 22)
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss inspection")
                    .accessibilityLabel("Dismiss inspection")
                }

                HStack(spacing: 6) {
                    PlatformBadge(platform: platform)
                    Text(entry.collection.site)
                        .fontWeight(.medium)
                    if entry.collection.items.count > 1 && platform == .instagram {
                        Text("· Carousel")
                    }
                    Text("· \(entry.collection.items.count) \(entry.collection.items.count == 1 ? "item" : "items")")
                    if !entry.selected.isEmpty {
                        Text("· ~\(StorageEstimate.formatted(estimatedBytes))")
                            .help("Approximate source size for selected items. Missing metadata uses a five-minute media budget or 5 MB per photo. Conversion and retained originals can use additional storage.")
                    }
                    Spacer(minLength: 8)
                    Button {
                        openURL(entry.collection.sourceURL)
                    } label: {
                        HStack(spacing: 4) {
                            Text("View Online")
                            Image(systemName: "arrow.up.right")
                                .font(.caption2.weight(.semibold))
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .fixedSize()
                    .help("Open the original page in your browser")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Divider()
                .opacity(0.5)

            // Item rows
            VStack(spacing: 8) {
                ForEach(entry.collection.items) { item in
                    itemRow(item)
                }
            }

            if !entry.collection.completenessVerified {
                Label("Incomplete extraction — downloading is disabled.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red)
                    .font(.caption)
            }

            if entry.collection.items.contains(where: { $0.kind == .image }) && model.mode == .video {
                Text("Selected photos will be saved as original image files.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Footer actions
            HStack(spacing: 8) {
                Button(allEligibleSelected ? "Deselect All" : "Select All") {
                    entry.selected = allEligibleSelected ? [] : eligibleIDs
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .disabled(eligibleIDs.isEmpty)

                Button("Dismiss") {
                    model.dismissInspection(entry.id)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Spacer()

                Button {
                    Task { await model.enqueue(entry.id) }
                } label: {
                    let countLabel = entry.collection.items.count > 1 ? " (\(entry.selected.count))" : ""
                    Label("\(model.actionTitle)\(countLabel)", systemImage: model.hasQueuedWork ? "plus.circle.fill" : "arrow.down.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(entry.selected.isEmpty || !entry.collection.completenessVerified || model.installing || model.submitting)
                .help("Download the selected items using the current output settings")
            }
        }
        .padding(14)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.25), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func itemRow(_ item: MediaItem) -> some View {
        let isEligible = model.eligible(item, in: entry.collection)
        let isSelected = entry.selected.contains(item.id)
        let effectivePrefs = model.effectivePreferences(for: entry.collection)
        HStack(spacing: 10) {
            Toggle(
                isOn: Binding(
                    get: { entry.selected.contains(item.id) },
                    set: { checked in
                        if checked { entry.selected.insert(item.id) }
                        else { entry.selected.remove(item.id) }
                    }
                )
            ) {
                EmptyView()
            }
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(!isEligible)

            MediaPreviewView(url: item.thumbnail, kind: item.kind, width: 56, height: 56)

            VStack(alignment: .leading, spacing: 3) {
                Text("\(item.index). \(item.kind.rawValue.capitalized)")
                    .font(.callout.weight(.medium))
                HStack(spacing: 8) {
                    if let duration = item.duration, duration.isFinite, duration > 0, duration < 1_000_000_000, item.kind != .image {
                        Label(
                            Duration.seconds(duration).formatted(.time(pattern: duration >= 3600 ? .hourMinuteSecond : .minuteSecond)),
                            systemImage: "clock"
                        )
                    }
                    if model.mode == .video && item.hasAudio == false && item.kind != .image {
                        Text("No audio track")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if !isEligible {
                Text("No audio")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.primary.opacity(0.05), in: Capsule())
            } else if let choice = try? SourcePlanner.choose(
                item,
                preferences: effectivePrefs
            ), item.kind != .image {
                VStack(alignment: .trailing, spacing: 2) {
                    if let res = choice.expectedResolution, res > 0 {
                        Text("\(String(res))p source")
                            .font(.caption.weight(.medium))
                    }
                    if choice.needsDownscale {
                        Text("Downscale required")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else if model.preset == .compatible && item.variants.last?.videoCodec?.hasPrefix("avc") != true {
                        Text("Conversion may be required")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.06) : Color.primary.opacity(0.025))
        )
        .opacity(isEligible ? 1 : 0.6)
    }
}
