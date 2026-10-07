import SwiftUI
import AppKit
import DownloaderCore

struct MediaPreviewView: View {
    let url: URL
    let kind: MediaKind
    @State private var image: NSImage?
    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFit() }
            else { Image(systemName: kind == .image ? "photo" : "film") }
        }
        .frame(width: 60, height: 40).accessibilityHidden(true)
        .task(id: url) {
            image = nil
            guard let data = await ThumbnailCache.shared.data(for: url), !Task.isCancelled else { return }
            image = NSImage(data: data)
        }
    }
}
