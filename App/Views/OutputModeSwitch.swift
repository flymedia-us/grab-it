import SwiftUI
import DownloaderCore

struct OutputModeSwitch: View {
    @Binding var selection: OutputMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var highlight

    private var trackFill: Color {
        colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06)
    }

    private var trackBorder: Color {
        colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.12)
    }

    private var inactiveForeground: Color {
        colorScheme == .dark ? Color.white.opacity(0.88) : Color.primary.opacity(0.82)
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(OutputMode.allCases, id: \.self) { mode in
                let isSelected = selection == mode
                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                        selection = mode
                    }
                } label: {
                    Label(
                        mode == .video ? "Video" : "Audio Only",
                        systemImage: mode == .video ? "video.fill" : "waveform"
                    )
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .fixedSize()
                    .frame(width: 108, height: 28)
                    .foregroundStyle(isSelected ? Color.white : inactiveForeground)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(Color.accentColor)
                                .shadow(color: Color.accentColor.opacity(colorScheme == .dark ? 0.35 : 0.25), radius: 3, y: 1)
                                .matchedGeometryEffect(id: "selection", in: highlight)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(trackFill, in: Capsule())
        .overlay(Capsule().inset(by: 0.5).stroke(trackBorder, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Output")
    }
}
