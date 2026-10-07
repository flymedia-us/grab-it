import Foundation
/// Sequential raw-AAC timestamps are authoritative; bitrate-derived duration and seeks are not.
final class AudioPacketTimeline: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = Data()
    private var previousEnd: Double?, end = 0.0, count = 0, discontinuous = false
    func accept(_ bytes: Data) {
        lock.withLock {
            pending.append(bytes)
            while let newline = pending.firstIndex(of: 10) {
                let fields = String(decoding: pending.prefix(upTo: newline), as: UTF8.self).split(separator: ",", omittingEmptySubsequences: false)
                pending.removeSubrange(...newline)
                guard fields.count >= 2, let pts = Double(fields[0]), let duration = Double(fields[1]), pts.isFinite, duration.isFinite, duration > 0 else { continue }
                if let previousEnd, abs(pts - previousEnd) > 0.1 { discontinuous = true }
                previousEnd = pts + duration; end = max(end, pts + duration); count += 1
            }
            if pending.count > 32768 { pending.removeAll(); discontinuous = true }
        }
    }
    func finish() throws -> Double {
        try lock.withLock {
            guard count > 0, end > 0, !discontinuous else { throw AppFailure.validation("Raw audio packet timeline is missing or discontinuous. Source retained.") }
            return end
        }
    }
}
/// Full-stream packet timing with bounded reorder storage; B-frame decode order is not presentation order.
final class PacketTimingAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var pending = Data(), reordered: [Double] = []
    private var previous: Double?, minimum = Double.infinity, maximum = 0.0
    func accept(_ data: Data) {
        lock.withLock {
            pending.append(data)
            while let end = pending.firstIndex(of: 10) {
                let line = String(decoding: pending.prefix(upTo: end), as: UTF8.self)
                pending.removeSubrange(...end)
                if let raw = line.split(separator: ",").first, let time = Double(raw), time.isFinite {
                    reordered.append(time)
                    if reordered.count > 64 { reordered.sort(); record(reordered.removeFirst()) }
                }
            }
            if pending.count > 32768 { pending.removeAll() }
        }
    }
    private func record(_ time: Double) {
        if let previous { let delta = time-previous; if delta > 0.00001 { minimum = min(minimum,delta); maximum = max(maximum,delta) } }
        previous = time
    }
    func finish() -> Bool {
        lock.withLock {
            reordered.sort(); for t in reordered { record(t) }; reordered.removeAll()
            return minimum.isFinite && maximum-minimum > max(0.0015, minimum*0.05)
        }
    }
}
