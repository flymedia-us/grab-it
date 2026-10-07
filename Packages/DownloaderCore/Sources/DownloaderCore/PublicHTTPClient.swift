import Foundation

public protocol PublicPageFetching: Sendable { func page(_ url: URL) async throws -> Data }
public struct PublicHTTPClient: PublicPageFetching, Sendable {
    public init() {}
    private func session() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil; config.urlCredentialStorage = nil; config.urlCache = nil
        config.httpShouldSetCookies = false; config.timeoutIntervalForRequest = 30; config.timeoutIntervalForResource = 120
        return URLSession(configuration: config)
    }
    private func response(_ response: URLResponse, limit: Int64) throws {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              ["http", "https"].contains(response.url?.scheme?.lowercased() ?? "") else {
            throw AppFailure.unsupported("The public server did not return media (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)). Retry later; private or restricted items are not supported.")
        }
        guard response.expectedContentLength <= limit else { throw AppFailure.oversized }
    }
    private func cancellable<Value: Sendable>(_ session: URLSession, work: @Sendable () async throws -> Value) async throws -> Value {
        try await withTaskCancellationHandler {
            do { return try await work() }
            catch { if Task.isCancelled { throw CancellationError() }; throw error }
        } onCancel: { session.invalidateAndCancel() }
    }
    public func page(_ url: URL) async throws -> Data {
        let url = try SourceURL.validated(url.absoluteString), session = session()
        defer { session.invalidateAndCancel() }
        return try await cancellable(session) {
        let (bytes, metadata) = try await session.bytes(from: url)
        let limit = 16 * 1024 * 1024
        try response(metadata, limit: Int64(limit))
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < limit else { throw AppFailure.oversized }
            data.append(byte)
        }
        return data
        }
    }
    public func downloadImage(_ url: URL, to file: URL, progress: ProcessOutput?) async throws {
        let url = try SourceURL.validated(url.absoluteString), session = session()
        defer { session.invalidateAndCancel() }
        try await cancellable(session) {
        let (bytes, metadata) = try await session.bytes(from: url)
        let limit = 64 * 1024 * 1024
        try response(metadata, limit: Int64(limit))
        guard metadata.mimeType != "text/html" else { throw AppFailure.validation("The public image request returned an HTML page.") }
        guard FileManager.default.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw AppFailure.destination("Cannot create image staging file.") }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        do {
            var buffer = Data(), count = 0, reported = Date.distantPast
            func report() {
                var values: [String: Int64] = ["downloaded_bytes": Int64(count)]
                if metadata.expectedContentLength > 0 { values["total_bytes"] = metadata.expectedContentLength }
                if let data = try? JSONSerialization.data(withJSONObject: values) { progress?(.stdout, Data("MD_PROGRESS ".utf8) + data + Data([10])) }
            }
            for try await byte in bytes {
                try Task.checkCancellation()
                guard count < limit else { throw AppFailure.oversized }
                buffer.append(byte); count += 1
                if buffer.count == 64 * 1024 {
                    try handle.write(contentsOf: buffer); buffer.removeAll(keepingCapacity: true)
                    if Date().timeIntervalSince(reported) >= 0.3 { report(); reported = Date() }
                }
            }
            try handle.write(contentsOf: buffer); try handle.synchronize(); report()
            guard count > 0, metadata.expectedContentLength < 0 || Int64(count) == metadata.expectedContentLength else { throw AppFailure.validation("Image download was empty or incomplete.") }
        } catch { try? FileManager.default.removeItem(at: file); throw error }
        }
    }
}
