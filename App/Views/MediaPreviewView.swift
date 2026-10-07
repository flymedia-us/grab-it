import SwiftUI
import AppKit
import DownloaderCore
import AVFoundation
import ImageIO

struct MediaPreviewView: View {
    let url: URL?
    let kind: MediaKind
    var fallbackURL: URL? = nil
    var width: CGFloat = 100
    var height: CGFloat = 64
    @State private var image: NSImage?
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(.quaternary)
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            else { Image(systemName: symbol).font(.title2).foregroundStyle(.secondary) }
        }
        .frame(width: width, height: height).clipped().clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                .padding(5).background(.black.opacity(0.55), in: Capsule()).padding(5)
        }
        .accessibilityHidden(true)
        .task(id: [url, fallbackURL]) {
            image = nil
            let local = fallbackURL ?? (url?.isFileURL == true ? url : nil)
            if let local, local.isFileURL, !Task.isCancelled, kind == .image || local == url {
                if let source = CGImageSourceCreateWithURL(local as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
                   let frame = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 240, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) {
                    image = NSImage(cgImage: frame, size: .zero)
                }
            } else if let local, local.isFileURL, !Task.isCancelled, kind != .audio {
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: local))
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 240, height: 160)
                if let frame = try? await generator.image(at: .zero), !Task.isCancelled {
                    image = NSImage(cgImage: frame.image, size: .zero)
                }
            }
            if let url, !url.isFileURL, let data = await ThumbnailCache.shared.data(for: url), !Task.isCancelled {
                image = NSImage(data: data) ?? image
            }
        }
    }
    private var symbol: String { kind == .image ? "photo" : kind == .audio ? "waveform" : "play.fill" }
}
