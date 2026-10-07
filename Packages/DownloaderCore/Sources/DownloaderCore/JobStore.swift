import Foundation
public protocol JobPersisting: Sendable { func load() async throws -> [JobRecord]; func save(_ jobs: [JobRecord]) async throws }
public actor JobStore: JobPersisting {
    public let file: URL
    private struct Database: Codable { let version: Int; let jobs: [JobRecord] }
    public init(file: URL) { self.file = file }
    public func load() throws -> [JobRecord] {
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        let db = try JSONDecoder().decode(Database.self, from: Data(contentsOf: file))
        guard db.version == 1 else { throw AppFailure.validation("Queue database version is unsupported. Preserve it before resetting history.") }
        return db.jobs.map { job in
            var j = job
            if ![.completed, .failed, .cancelled, .partial, .waiting].contains(j.stage) { j.stage = .interrupted }
            for i in j.children.indices where ![.completed, .failed, .cancelled, .waiting].contains(j.children[i].stage) { j.children[i].stage = .interrupted }
            return j
        }
    }
    public func save(_ jobs: [JobRecord]) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(Database(version: 1, jobs: jobs))
        try data.write(to: file, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }
}
