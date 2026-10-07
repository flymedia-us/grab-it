import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Small public previews only; never imports browser sessions or persists source images.
public actor ThumbnailCache {
    public static let shared = ThumbnailCache()
    private let session: URLSession
    private var cache: [URL: Data] = [:]
    private var order: [URL] = []
    private var cachedBytes = 0
    private var active = 0
    private var waiting: [(UUID, CheckedContinuation<Void, Error>)] = []
    public init() {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil; config.httpCookieStorage = nil; config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false; config.timeoutIntervalForRequest = 12; config.timeoutIntervalForResource = 20
        session = URLSession(configuration: config)
    }
    public func data(for url: URL) async -> Data? {
        guard ["https", "http"].contains(url.scheme?.lowercased() ?? ""), url.user == nil, url.password == nil, !Task.isCancelled else { return nil }
        if let data = cache[url] { return data }
        let id = UUID()
        do {
            try await withTaskCancellationHandler {
                try await acquire(id)
            } onCancel: { Task { await self.cancelWaiter(id) } }
        } catch { return nil }
        defer { release() }
        do {
            try Task.checkCancellation()
            let (bytes, response) = try await session.bytes(from: url)
            guard let response = response as? HTTPURLResponse, response.statusCode == 200,
                  response.expectedContentLength <= 4 * 1024 * 1024 else { return nil }
            var source = Data()
            for try await byte in bytes {
                try Task.checkCancellation()
                guard source.count < 4 * 1024 * 1024 else { return nil }
                source.append(byte)
            }
            guard let imageSource = CGImageSourceCreateWithData(source as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
                  let image = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 240, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return nil }
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { return nil }
            let data = output as Data
            if let old = cache.removeValue(forKey: url) { cachedBytes -= old.count; order.removeAll { $0 == url } }
            while !order.isEmpty && (order.count >= 64 || cachedBytes + data.count > 4 * 1024 * 1024) {
                let old = order.removeFirst(); cachedBytes -= cache.removeValue(forKey: old)?.count ?? 0
            }
            cache[url] = data; order.append(url); cachedBytes += data.count
            return data
        } catch { return nil }
    }
    private func acquire(_ id: UUID) async throws {
        try Task.checkCancellation()
        if active < 2 { active += 1; return }
        try await withCheckedThrowingContinuation { continuation in waiting.append((id, continuation)) }
    }
    private func cancelWaiter(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.0 == id }) else { return }
        waiting.remove(at: index).1.resume(throwing: CancellationError())
    }
    private func release() {
        if waiting.isEmpty { active -= 1 }
        else { waiting.removeFirst().1.resume() }
    }
}
