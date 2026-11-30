import SwiftUI
import AppKit
import DownloaderCore
import AVFoundation
import ImageIO

struct MediaPreviewView: View {
    let url: URL?
    let kind: MediaKind
    var fallbackURL: URL? = nil
    var width: CGFloat = 88
    var height: CGFloat = 88

    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.quaternary.opacity(0.65))
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity.animation(.easeOut(duration: 0.16)))
            } else {
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(.secondary.opacity(0.75))
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 4)
                .background(.black.opacity(0.58), in: Capsule())
                .padding(5)
        }
        .accessibilityHidden(true)
        .task(id: [url, fallbackURL]) {
            image = nil

            // 1. Prefer remote thumbnail (cached in ThumbnailCache) when available.
            if let url, !url.isFileURL {
                if let data = await ThumbnailCache.shared.data(for: url),
                   !Task.isCancelled,
                   let decoded = NSImage(data: data) {
                    image = decoded
                    return
                }
            }

            // 2. Load local file thumbnail (either explicit file URL or fallback saved output) off the main thread.
            let local = (url?.isFileURL == true ? url : nil) ?? (fallbackURL?.isFileURL == true ? fallbackURL : nil)
            guard let local, !Task.isCancelled else { return }

            if kind == .image || local == url {
                let cgImage = await Task.detached(priority: .utility) { () -> CGImage? in
                    let options = [kCGImageSourceShouldCache: false] as CFDictionary
                    guard let source = CGImageSourceCreateWithURL(local as CFURL, options) else { return nil }
                    let thumbOptions = [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: 240,
                        kCGImageSourceCreateThumbnailWithTransform: true
                    ] as CFDictionary
                    return CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions)
                }.value
                if let cgImage, !Task.isCancelled {
                    image = NSImage(cgImage: cgImage, size: .zero)
                }
            } else if kind != .audio {
                let asset = AVURLAsset(url: local)
                let generator = AVAssetImageGenerator(asset: asset)
                generator.appliesPreferredTrackTransform = true
                generator.maximumSize = CGSize(width: 240, height: 240)
                let targetTime = CMTime(seconds: 0.5, preferredTimescale: 600)
                if let frame = try? await generator.image(at: targetTime), !Task.isCancelled {
                    image = NSImage(cgImage: frame.image, size: .zero)
                } else if let frame = try? await generator.image(at: .zero), !Task.isCancelled {
                    image = NSImage(cgImage: frame.image, size: .zero)
                }
            }
        }
    }

    private var symbol: String {
        switch kind {
        case .image: "photo"
        case .audio: "waveform"
        case .video, .unknown: "play.fill"
        }
    }
}
