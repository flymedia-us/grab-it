import SwiftUI
import DownloaderCore

struct PlatformBadge: View {
    let platform: SourcePlatform
    var body: some View {
        Group {
            if platform == .web { Image(systemName: "globe") }
            else { Image("platform-\(platform.rawValue)").resizable().scaledToFit() }
        }
        .frame(width: 16, height: 16).foregroundStyle(color)
        .padding(5).background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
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
