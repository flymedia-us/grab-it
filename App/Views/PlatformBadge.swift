import SwiftUI
import DownloaderCore

struct PlatformBadge: View {
    let platform: SourcePlatform

    var body: some View {
        Group {
            if platform == .web {
                Image(systemName: "globe")
                    .font(.system(size: 12, weight: .medium))
            } else {
                Image("platform-\(platform.rawValue)")
                    .resizable()
                    .scaledToFit()
            }
        }
        .frame(width: 14, height: 14)
        .foregroundStyle(color)
        .padding(4)
        .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(color.opacity(0.16), lineWidth: 0.5)
        )
        .accessibilityLabel(platform.name)
    }

    private var color: Color {
        switch platform {
        case .youtube: .red
        case .tiktok, .x: .primary
        case .instagram: .pink
        case .vimeo: .cyan
        case .facebook: .blue
        case .twitch: .purple
        case .reddit: .orange
        case .web: .secondary
        }
    }
}
