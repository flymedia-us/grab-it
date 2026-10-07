import SwiftUI
import DownloaderCore

struct OutputModeSwitch: View {
    @Binding var selection: OutputMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var highlight
    var body: some View {
        if #available(macOS 26, *) {
            segments.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            segments.background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.quaternary, lineWidth: 1))
        }
    }
    private var segments: some View {
        HStack(spacing: 0) {
            ForEach(OutputMode.allCases, id: \.self) { mode in
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)) { selection = mode }
                } label: {
                    Label(mode == .video ? "Video" : "Audio Only", systemImage: mode == .video ? "video" : "waveform")
                        .font(.callout.weight(.medium)).lineLimit(1).fixedSize()
                        .frame(width: 110, height: 32)
                        .foregroundStyle(selection == mode ? Color.accentColor : Color.secondary)
                        .background {
                            if selection == mode {
                                Capsule().fill(Color.accentColor.opacity(0.18))
                                    .matchedGeometryEffect(id: "selection", in: highlight)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == mode ? .isSelected : [])
            }
        }
        .padding(4).accessibilityElement(children: .contain).accessibilityLabel("Output")
    }
}
