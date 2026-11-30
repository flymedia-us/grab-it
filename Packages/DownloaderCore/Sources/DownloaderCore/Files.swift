import Foundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers
import Darwin
public enum Workspace {
    public static func create(root: URL, job: UUID, item: String) throws -> URL {
        let hash = SHA256.hash(data: Data(item.utf8)).map { String(format: "%02x", $0) }.joined().prefix(16)
        let url = root.appendingPathComponent(job.uuidString).appendingPathComponent(String(hash))
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return url
    }
    public static func contained(_ file: URL, in directory: URL) throws -> URL {
        let canonical = file.resolvingSymlinksInPath().standardizedFileURL
        let root = directory.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        guard canonical.path.hasPrefix(root), !canonical.lastPathComponent.hasPrefix(".") else { throw AppFailure.validation("Engine output escaped the private workspace.") }
        let values = try canonical.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw AppFailure.validation("Engine output is not a regular file.") }
        return canonical
    }
    public static func safeName(_ text: String, characterLimit: Int = 100, byteLimit: Int = 180) -> String {
        let illegal = CharacterSet.illegalCharacters.union(CharacterSet(charactersIn: "/\\:%*?\"<>|"))
        let sanitized = text.precomposedStringWithCanonicalMapping.unicodeScalars.map { scalar in
            if hiddenFormatting(scalar) { return "" }
            return illegal.contains(scalar) || scalar.properties.generalCategory == .control ? "_" : String(scalar)
        }.joined()
        var bounded = "", bytes = 0, count = 0
        for character in sanitized {
            let size = String(character).utf8.count
            guard count < characterLimit, bytes + size <= byteLimit else { break }
            bounded.append(character); count += 1; bytes += size
        }
        let clean = bounded.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        guard !clean.isEmpty else { return "Media" }
        // Avoid device names when exports are copied to Windows or a NAS.
        let stem = clean.split(separator: ".").first.map(String.init)?.uppercased() ?? ""
        let reserved = ["CON", "PRN", "AUX", "NUL"] + (1...9).flatMap { ["COM\($0)", "LPT\($0)"] }
        return reserved.contains(stem) ? safeName("_" + clean, characterLimit: characterLimit, byteLimit: byteLimit) : clean
    }
    public static func displayTitle(_ text: String) -> String {
        let scalars = text.precomposedStringWithCanonicalMapping.unicodeScalars.map { scalar in
            if CharacterSet.whitespacesAndNewlines.contains(scalar) { return " " }
            if hiddenFormatting(scalar) || scalar.properties.generalCategory == .control || CharacterSet.illegalCharacters.contains(scalar) { return "" }
            return String(scalar)
        }.joined()
        let title = scalars.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return title.isEmpty ? "Media" : title
    }
    private static func hiddenFormatting(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x00AD, 0x061C, 0x200B, 0x200E...0x200F, 0x202A...0x202E, 0x2060, 0x2066...0x2069, 0xFEFF: true
        default: false
        }
    }
    fileprivate static func safeExtension(_ text: String) -> String {
        let ext = String(text.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(10))
        return ext.isEmpty ? "bin" : ext
    }
    public static func outputFilename(title: String, sourceID: String, index: Int?, extension ext: String) -> String {
        let identity = safeName(sourceID, characterLimit: 24, byteLimit: 48)
        let suffix = index.map { " [\(identity)]-\(String(format: "%02d", $0))" } ?? " [\(identity)]"
        let title = safeName(title, characterLimit: 100 - suffix.count, byteLimit: 180 - suffix.utf8.count)
        return "\(title)\(suffix).\(safeExtension(ext))"
    }
    public static func hash(_ file: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: file); defer { try? handle.close() }
        var hash = SHA256()
        while let bytes = try handle.read(upToCount: 1024 * 1024), !bytes.isEmpty { try Task.checkCancellation(); hash.update(data: bytes) }
        return Data(hash.finalize())
    }
}
public struct OutputValidator: Sendable {
    public let runner: any ProcessRunning
    public init(runner: any ProcessRunning) { self.runner = runner }
    public func media(_ file: URL, source: ProbeResult, plan: ConversionPlan, preferences: OutputPreferences, tools: ToolchainSnapshot) async throws -> ProbeResult {
        let result = try await MediaProbe(runner: runner).probe(file, tools: tools)
        guard result.size > 0, abs(result.effectiveDuration-source.effectiveDuration) <= max(0.1, 1/(source.video?.averageRate ?? 30)) else { throw AppFailure.validation("Output duration differs from the source (\(result.effectiveDuration)s versus \(source.effectiveDuration)s); source retained.") }
        if plan.video != .omit {
            guard let v = result.video, (v.width ?? 0) > 0, (v.height ?? 0) > 0 else { throw AppFailure.validation("Output video is missing.") }
            if plan.compatible && !v.videoCompliant { throw AppFailure.validation("Output failed the SDR H.264 8-bit compatibility checks.") }
            if let cap = preferences.resolutionCap, min(v.width ?? 0, v.height ?? 0) > cap { throw AppFailure.validation("Output exceeds the selected resolution cap.") }
            if let src = source.video, let sw = src.width, let sh = src.height, let ow = v.width, let oh = v.height {
                let same = abs(Double(sw)/Double(sh)-Double(ow)/Double(oh)) < 0.02
                let rotated = abs(Double(sh)/Double(sw)-Double(ow)/Double(oh)) < 0.02
                guard same || rotated, max(ow,oh) <= max(sw,sh) else { throw AppFailure.validation("Output aspect ratio or no-upscaling invariant failed.") }
            }
        } else if result.video != nil { throw AppFailure.validation("Audio output unexpectedly contains video.") }
        if source.audio != nil {
            guard let a = result.audio else { throw AppFailure.validation("Source audio is missing from output.") }
            if plan.compatible {
                if plan.fileExtension == "mp3" {
                    guard a.mp3Compliant else { throw AppFailure.validation("Output audio is not compatible MP3.") }
                } else {
                    guard a.audioCompliant else { throw AppFailure.validation("Output audio is not compatible AAC-LC.") }
                }
            }
        } else if result.audio != nil { throw AppFailure.validation("Silent source unexpectedly acquired an audio track.") }
        if plan.compatible {
            if plan.fileExtension == "mp3" {
                guard result.container.contains("mp3") else { throw AppFailure.validation("Output container is not MP3.") }
            } else {
                guard result.container.contains("mp4") else { throw AppFailure.validation("Output container is not MP4/M4A.") }
            }
        }
        // Decode every packet: ffprobe alone accepts some truncated files.
        _ = try await runner.run(.init(try tools.require(.ffmpeg), ["-nostdin", "-v", "error", "-xerror", "-i", file.path, "-map", "0:v?", "-map", "0:a?", "-f", "null", "-"], environment: tools.environment), output: nil).checked()
        return result
    }
    public static func image(_ file: URL) throws -> String {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil), CGImageSourceGetCount(source) > 0,
              let type = CGImageSourceGetType(source), let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary), image.width > 0, image.height > 0,
              let ext = UTType(type as String)?.preferredFilenameExtension else { throw AppFailure.validation("Image bytes are not a decodable supported image.") }
        return ext
    }
}
public protocol FileFinalizing: Sendable { func save(_ source: URL, to destination: URL, filename: String) async throws -> URL }
public actor FileFinalizer: FileFinalizing {
    public init() {}
    public func save(_ source: URL, to destination: URL, filename: String) async throws -> URL {
        let fm = FileManager.default
        var directory: ObjCBool = false
        guard fm.fileExists(atPath: destination.path, isDirectory: &directory), directory.boolValue else { throw AppFailure.destination("Destination is unavailable. Reconnect the drive or choose a folder.") }
        let temp = destination.appendingPathComponent(".md-save-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: temp) }
        do {
            try Task.checkCancellation()
            try fm.copyItem(at: source, to: temp)
            guard try Workspace.hash(source) == Workspace.hash(temp) else { throw AppFailure.validation("Destination copy failed its checksum check.") }
            let handle = try FileHandle(forWritingTo: temp); try handle.synchronize(); try handle.close()
            let safe = Workspace.safeName(URL(fileURLWithPath: filename).deletingPathExtension().lastPathComponent)
            let ext = Workspace.safeExtension(URL(fileURLWithPath: filename).pathExtension)
            for suffix in 0..<10000 {
                try Task.checkCancellation()
                let final = destination.appendingPathComponent("\(safe)\(suffix == 0 ? "" : " (\(suffix))").\(ext)")
                // Exclusive rename is atomic on the destination volume and never overwrites an existing export.
                if renamex_np(temp.path, final.path, UInt32(RENAME_EXCL)) == 0 { return final }
                if errno != EEXIST { if errno == ENOSPC { throw AppFailure.storage }; throw AppFailure.destination("Cannot finalize the file: \(String(cString: strerror(errno))).") }
            }
            throw AppFailure.destination("Too many filename collisions.")
        } catch is CancellationError { throw CancellationError() }
        catch let error as AppFailure { throw error }
        catch {
            let e = error as NSError
            if e.code == NSFileWriteOutOfSpaceError { throw AppFailure.storage }
            throw AppFailure.destination("Cannot save to this folder. Check permissions and available storage.")
        }
    }
}
