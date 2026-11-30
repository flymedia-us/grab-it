import Foundation
public struct SourceChoice: Sendable, Equatable {
    public let selector: String
    public let expectedResolution: Int?
    public let needsDownscale: Bool
    public let hasAudio: Bool
}
public enum SourcePlanner {
    public static func choose(_ item: MediaItem, preferences: OutputPreferences) throws -> SourceChoice {
        let formats = item.variants
        if preferences.mode == .audio {
            let audio = formats.filter { $0.hasAudio && !$0.hasVideo }
            let pool = audio.isEmpty ? formats.filter(\.hasAudio) : audio
            // Preserve the engine's language/codec/quality ranking. Unknown numeric
            // preferences must not outrank known original tracks; bitrate is not
            // comparable quality across AAC and Opus.
            guard let best = pool.last else {
                if item.hasAudio == false { throw AppFailure.unsupported("This item has no audio.") }
                return SourceChoice(selector: "ba/b", expectedResolution: nil, needsDownscale: false, hasAudio: true)
            }
            return SourceChoice(selector: best.id, expectedResolution: nil, needsDownscale: false, hasAudio: true)
        }
        let video = formats.filter(\.hasVideo)
        if video.isEmpty { return SourceChoice(selector: item.hasAudio == false ? "bv/b" : "bv*+ba/b", expectedResolution: nil, needsDownscale: false, hasAudio: item.hasAudio != false) }
        let capped = preferences.resolutionCap.map { cap in video.filter { $0.resolution > 0 && $0.resolution <= cap } } ?? video
        let pool = capped.isEmpty ? video : capped
        // yt-dlp formats are emitted worst-to-best after engine ranking. Preserve that ranking within the cap.
        let best = pool.last!
        let audio = formats.last { $0.hasAudio && !$0.hasVideo }
        let selector = !best.hasAudio && audio != nil ? "\(best.id)+\(audio!.id)" : best.id
        guard selector.range(of: "^[A-Za-z0-9_.+-]+$", options: .regularExpression) != nil else { throw AppFailure.validation("Unsafe or unsupported format identifier.") }
        return SourceChoice(selector: selector, expectedResolution: best.resolution, needsDownscale: preferences.resolutionCap.map { best.resolution > $0 } ?? false, hasAudio: best.hasAudio || audio != nil)
    }
}
public struct MediaStream: Codable, Sendable, Equatable {
    public let codec: String, kind: String
    public let profile: String?, pixelFormat: String?, colorTransfer: String?, colorPrimaries: String?
    public let width: Int?, height: Int?, sampleRate: Int?, channels: Int?
    public let frameRate: Double?, averageRate: Double?, start: Double?, duration: Double?
    public let dolbyVision: Bool
    public var measuredVFR: Bool? = nil
    public var hdr: Bool { ["smpte2084", "arib-std-b67"].contains(colorTransfer ?? "") }
    public var vfr: Bool { if let measuredVFR { return measuredVFR }; if let f = frameRate, let a = averageRate { return abs(f-a) > 0.01 }; return false }
    public var audioCompliant: Bool { codec == "aac" && profile == "LC" && [44100,48000].contains(sampleRate ?? 0) && (channels ?? 0) <= 2 }
    public var mp3Compliant: Bool { codec == "mp3" && [44100,48000].contains(sampleRate ?? 0) && (channels ?? 0) <= 2 }
    public var videoCompliant: Bool { codec == "h264" && pixelFormat == "yuv420p" && !hdr && !dolbyVision && !vfr && (width ?? 1) % 2 == 0 && (height ?? 1) % 2 == 0 }
}
public struct ProbeResult: Codable, Sendable {
    public var streams: [MediaStream]
    public let duration: Double
    public let size: Int64
    public let container: String
    public var presentationDuration: Double? = nil
    public var timelineStart: Double = 0
    public var effectiveDuration: Double { presentationDuration ?? duration }
    public var video: MediaStream? { streams.first { $0.kind == "video" } }
    public var audio: MediaStream? { streams.first { $0.kind == "audio" } }
}
public protocol MediaProbing: Sendable { func probe(_ file: URL, tools: ToolchainSnapshot) async throws -> ProbeResult }
public struct MediaProbe: MediaProbing {
    public let runner: any ProcessRunning
    public init(runner: any ProcessRunning) { self.runner = runner }
    public func probe(_ file: URL, tools: ToolchainSnapshot) async throws -> ProbeResult {
        let r = try await runner.run(.init(try tools.require(.ffprobe), ["-v", "error", "-show_streams", "-show_format", "-of", "json", file.path], environment: tools.environment, timeout: 60), output: nil).checked()
        var probe = try Self.decode(r.stdout)
        if probe.container == "aac" {
            // ADTS durations are bitrate estimates, and random seeks reconstruct
            // approximate timestamps. Read every packet sequentially instead.
            let timeline = AudioPacketTimeline()
            _ = try await runner.run(.init(try tools.require(.ffprobe), ["-v", "error", "-select_streams", "a:0", "-show_packets", "-show_entries", "packet=pts_time,duration_time", "-of", "csv=p=0", file.path], environment: tools.environment, timeout: 3600, captureStdout: false), output: { channel, data in if channel == .stdout { timeline.accept(data) } }).checked()
            probe.presentationDuration = try timeline.finish()
            return probe
        }
        // Container duration can include negative audio priming (notably Matroska AAC).
        // Compare the actual presentation endpoint, not that padded container duration.
        let tail = try await runner.run(.init(try tools.require(.ffprobe), ["-v", "error", "-read_intervals", "\(max(0, probe.duration + probe.timelineStart - 3))%", "-show_packets", "-show_entries", "packet=pts_time,duration_time", "-of", "json", file.path], environment: tools.environment, timeout: 60), output: nil).checked()
        if let json = try JSONSerialization.jsonObject(with: tail.stdout) as? [String: Any], let packets = json["packets"] as? [[String: Any]] {
            let end = packets.compactMap { p -> Double? in
                guard let raw = p["pts_time"] as? String, let pts = Double(raw), pts.isFinite else { return nil }
                return pts + ((p["duration_time"] as? String).flatMap(Double.init) ?? 0)
            }.max()
            if let end {
                let duration = end - max(0, probe.timelineStart)
                guard duration > 0, abs(duration - probe.duration) < 5 else { throw AppFailure.validation("Discontinuous media timestamps need explicit support. Source retained.") }
                probe.presentationDuration = duration
            }
        }
        if let index = probe.streams.firstIndex(where: { $0.kind == "video" }) {
            let timing = PacketTimingAccumulator()
            _ = try await runner.run(.init(try tools.require(.ffprobe), ["-v", "error", "-select_streams", "v:0", "-show_packets", "-show_entries", "packet=pts_time", "-of", "csv=p=0", file.path], environment: tools.environment, timeout: 3600, captureStdout: false), output: { channel, data in if channel == .stdout { timing.accept(data) } }).checked()
            probe.streams[index].measuredVFR = timing.finish()
        }
        return probe
    }
    public static func decode(_ data: Data) throws -> ProbeResult {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any], let format = json["format"] as? [String: Any], let entries = json["streams"] as? [[String: Any]] else { throw AppFailure.validation("Media probing returned incomplete data.") }
        func number(_ value: Any?) -> Double? { if let n = value as? NSNumber { return n.doubleValue }; if let s = value as? String { return Double(s) }; return nil }
        func rate(_ value: Any?) -> Double? { guard let s = value as? String else { return nil }; let parts = s.split(separator: "/").compactMap { Double($0) }; guard parts.count == 2, parts[1] > 0, parts[0] > 0 else { return nil }; return parts[0]/parts[1] }
        let streams = entries.map { e in MediaStream(codec: e["codec_name"] as? String ?? "unknown", kind: e["codec_type"] as? String ?? "unknown", profile: e["profile"] as? String, pixelFormat: e["pix_fmt"] as? String, colorTransfer: e["color_transfer"] as? String, colorPrimaries: e["color_primaries"] as? String, width: e["width"] as? Int, height: e["height"] as? Int, sampleRate: number(e["sample_rate"]).map(Int.init), channels: e["channels"] as? Int, frameRate: rate(e["r_frame_rate"]), averageRate: rate(e["avg_frame_rate"]), start: number(e["start_time"]), duration: number(e["duration"]), dolbyVision: (e["side_data_list"] as? [[String: Any]] ?? []).contains { ($0["side_data_type"] as? String ?? "").contains("DOVI") }) }
        guard let duration = number(format["duration"]), duration > 0, duration.isFinite, let size = number(format["size"]), size > 0 else { throw AppFailure.validation("Empty media or missing duration.") }
        return ProbeResult(streams: streams, duration: duration, size: Int64(size), container: format["format_name"] as? String ?? "unknown", timelineStart: number(format["start_time"]) ?? 0)
    }
}
public enum StreamAction: String, Sendable, Equatable { case copy, encode, omit }
public struct ConversionPlan: Sendable, Equatable {
    public let video: StreamAction, audio: StreamAction
    public let filters: [String]
    public let frameRate: Double?
    public let fileExtension: String
    public let compatible: Bool
    public let encoder: String?
    public let audioEncoder: String?
    public var requiresEncoding: Bool { video == .encode || audio == .encode }
    public func arguments(input: URL, output: URL, softwareFallback: Bool = false) -> [String] {
        var args = ["-hide_banner", "-nostdin", "-v", "error", "-y", "-i", input.path, "-map_metadata", "-1", "-map_chapters", "-1"]
        if video != .omit {
            args += ["-map", "0:v:0", "-c:v", video == .copy ? "copy" : (softwareFallback ? "libx264" : encoder ?? "libx264")]
            if video == .encode {
                if encoder == "h264_videotoolbox" && !softwareFallback { args += ["-q:v", "65", "-allow_sw", "0"] }
                else { args += ["-crf", "18", "-preset", "medium"] }
                args += ["-pix_fmt", "yuv420p", "-profile:v", "high"]
                if !filters.isEmpty { args += ["-vf", filters.joined(separator: ",")] }
                if let frameRate { args += ["-r", String(frameRate), "-fps_mode", "cfr"] }
                if compatible { args += ["-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709"] }
            }
        } else { args += ["-vn"] }
        if audio != .omit {
            let selectedAudioEncoder = audioEncoder ?? (fileExtension == "mp3" ? "libmp3lame" : "aac")
            args += ["-map", "0:a:0", "-c:a", audio == .copy ? "copy" : selectedAudioEncoder]
            if audio == .encode {
                if selectedAudioEncoder == "libmp3lame" {
                    args += ["-b:a", "256k", "-ar", "48000", "-ac", "2"]
                } else {
                    args += ["-profile:a", "aac_low", "-b:a", "256k", "-ar", "48000", "-ac", "2"]
                }
            }
        }
        else { args += ["-an"] }
        if ["mp4", "m4a"].contains(fileExtension) { args += ["-movflags", "+faststart"] }
        return args + ["-progress", "pipe:1", "-nostats", output.path]
    }
}
public enum OutputPlanner {
    public static func plan(_ probe: ProbeResult, preferences: OutputPreferences, tools: ToolchainSnapshot) throws -> ConversionPlan {
        let v = probe.video, a = probe.audio
        if preferences.mode == .audio {
            guard let a else { throw AppFailure.unsupported("This item has no audio.") }
            if preferences.audioFormat == .mp3 {
                if a.mp3Compliant {
                    return ConversionPlan(video: .omit, audio: .copy, filters: [], frameRate: nil, fileExtension: "mp3", compatible: true, encoder: nil, audioEncoder: nil)
                }
                guard tools.encoders.contains("libmp3lame") else {
                    throw AppFailure.conversion("MP3 encoding requires FFmpeg with libmp3lame. Choose M4A or install a compatible FFmpeg.")
                }
                return ConversionPlan(video: .omit, audio: .encode, filters: [], frameRate: nil, fileExtension: "mp3", compatible: true, encoder: nil, audioEncoder: "libmp3lame")
            }
            return ConversionPlan(video: .omit, audio: a.audioCompliant ? .copy : .encode, filters: [], frameRate: nil, fileExtension: "m4a", compatible: true, encoder: nil, audioEncoder: "aac")
        }
        guard let v else { throw AppFailure.validation("No video stream was downloaded.") }
        if preferences.preset == .original {
            guard preferences.resolutionCap.map({ min(v.width ?? 0, v.height ?? 0) <= $0 }) ?? true else { throw AppFailure.conversion("Original quality cannot downscale. Choose Compatible for editing to apply this cap.") }
            return ConversionPlan(video: .copy, audio: a == nil ? .omit : .copy, filters: [], frameRate: nil, fileExtension: "mkv", compatible: false, encoder: nil, audioEncoder: nil)
        }
        if v.dolbyVision { throw AppFailure.conversion("Dolby Vision conversion is not yet validated. Keep Original or use an SDR source.") }
        var filters: [String] = []
        if v.hdr {
            guard tools.filters.isSuperset(of: ["zscale", "tonemap"]) else { throw AppFailure.conversion("HDR→SDR requires FFmpeg zscale and tonemap. Source retained for retry.") }
            filters += ["zscale=t=linear:npl=100", "format=gbrpf32le", "zscale=p=bt709", "tonemap=tonemap=mobius:desat=0", "zscale=t=bt709:m=bt709:r=tv"]
        }
        let downscale = preferences.resolutionCap.map { min(v.width ?? 0, v.height ?? 0) > $0 } ?? false
        if downscale, let cap = preferences.resolutionCap {
            // Short edge cap handles both portrait and landscape without stretching or upscaling.
            filters.append("scale=w='if(gte(iw,ih),-2,\(cap))':h='if(gte(iw,ih),\(cap),-2)'")
        } else if !v.videoCompliant { filters.append("scale=trunc(iw/2)*2:trunc(ih/2)*2") }
        let encode = !v.videoCompliant || downscale
        let encoder = tools.videoToolboxVerified ? "h264_videotoolbox" : tools.encoders.contains("libx264") ? "libx264" : nil
        if encode && encoder == nil { throw AppFailure.conversion("No validated H.264 encoder. Install a compatible FFmpeg and retry conversion.") }
        return ConversionPlan(video: encode ? .encode : .copy, audio: a == nil ? .omit : a!.audioCompliant ? .copy : .encode, filters: filters, frameRate: v.vfr ? (v.frameRate ?? v.averageRate) : nil, fileExtension: "mp4", compatible: true, encoder: encoder, audioEncoder: "aac")
    }
}
public protocol Transcoding: Sendable { func convert(_ input: URL, output: URL, plan: ConversionPlan, tools: ToolchainSnapshot, progress: ProcessOutput?) async throws }
public struct Transcoder: Transcoding {
    public let runner: any ProcessRunning
    public init(runner: any ProcessRunning) { self.runner = runner }
    public func convert(_ input: URL, output: URL, plan: ConversionPlan, tools: ToolchainSnapshot, progress: ProcessOutput? = nil) async throws {
        let ff = try tools.require(.ffmpeg)
        let r = try await runner.run(.init(ff, plan.arguments(input: input, output: output), environment: tools.environment), output: progress)
        if r.status != 0 && plan.encoder == "h264_videotoolbox" && tools.encoders.contains("libx264") {
            try Task.checkCancellation()
            // One same-dimensions/cadence fallback; original remains in staging.
            _ = try await runner.run(.init(ff, plan.arguments(input: input, output: output, softwareFallback: true), environment: tools.environment), output: progress).checked()
        } else { _ = try r.checked() }
    }
}
