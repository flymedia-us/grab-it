import Foundation
import Testing
@testable import DownloaderCore
@Suite(.serialized) struct MediaIntegrationTests {
    @Test func realCodecPipeline() async throws {
        let runner = ProcessRunner()
        let tools = await ToolchainResolver(runner: runner).resolve(.init())
        guard let ff = tools.tools[.ffmpeg]?.path, tools.tools[.ffprobe] != nil else { Issue.record("Required Homebrew media tools are missing from the acceptance-test machine."); return }
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        for codec in ["libvpx-vp9", "libsvtav1"] where tools.encoders.contains(codec) {
            let video = root.appendingPathComponent("\(codec).mkv"), audio = root.appendingPathComponent("audio.ogg"), merged = root.appendingPathComponent("source.mkv"), final = root.appendingPathComponent("output.mp4")
            var args = ["-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=30:duration=2", "-an", "-c:v", codec]
            if codec == "libvpx-vp9" { args += ["-deadline", "realtime", "-cpu-used", "8"] } else { args += ["-preset", "12"] }
            _ = try await runner.run(.init(ff, args + [video.path], timeout: 60), output: nil).checked()
            _ = try await runner.run(.init(ff, ["-v", "error", "-y", "-f", "lavfi", "-i", "sine=frequency=1000:sample_rate=48000:duration=2", "-c:a", "libopus", audio.path]), output: nil).checked()
            _ = try await runner.run(.init(ff, ["-v", "error", "-y", "-i", video.path, "-i", audio.path, "-map", "0:v", "-map", "1:a", "-c", "copy", merged.path]), output: nil).checked()
            let source = try await MediaProbe(runner: runner).probe(merged, tools: tools)
            let preferences = OutputPreferences(destination: root)
            let plan = try OutputPlanner.plan(source, preferences: preferences, tools: tools)
            #expect(plan.video == .encode); #expect(plan.audio == .encode)
            try await Transcoder(runner: runner).convert(merged, output: final, plan: plan, tools: tools)
            let valid = try await OutputValidator(runner: runner).media(final, source: source, plan: plan, preferences: preferences, tools: tools)
            #expect(valid.video?.codec == "h264"); #expect(valid.audio?.codec == "aac"); #expect(valid.video?.width == 320)
            #expect(abs((valid.video?.start ?? 0)-(valid.audio?.start ?? 0)) <= 0.1)
            let copyPlan = try OutputPlanner.plan(valid, preferences: preferences, tools: tools)
            #expect(copyPlan.video == .copy); #expect(copyPlan.audio == .copy)
            let audioPlan = try OutputPlanner.plan(source, preferences: .init(mode: .audio, destination: root), tools: tools)
            #expect(audioPlan.video == .omit)
            let saved = try await FileFinalizer().save(final, to: root, filename: "Editing clip.mp4")
            #expect(try Workspace.hash(saved) == Workspace.hash(final))
        }
    }
    @Test func HDRAndVFRGates() throws {
        let data = Data("{\"format\":{\"duration\":\"2\",\"size\":\"1000\",\"format_name\":\"matroska\"},\"streams\":[{\"codec_type\":\"video\",\"codec_name\":\"hevc\",\"width\":1920,\"height\":1080,\"pix_fmt\":\"yuv420p10le\",\"color_transfer\":\"smpte2084\",\"r_frame_rate\":\"30/1\",\"avg_frame_rate\":\"24/1\"}]}".utf8)
        let p = try MediaProbe.decode(data)
        #expect(p.video?.hdr == true); #expect(p.video?.vfr == true)
        #expect(throws: AppFailure.self) { try OutputPlanner.plan(p, preferences: prefs(), tools: .init()) }
        var t = ToolchainSnapshot(); t.encoders = ["libx264"]; t.filters = ["zscale", "tonemap"]
        let plan = try OutputPlanner.plan(p, preferences: prefs(), tools: t)
        #expect(plan.filters.contains("zscale=t=linear:npl=100")); #expect(plan.frameRate == 30)
    }
    @Test func realMP3AudioPipeline() async throws {
        let runner = ProcessRunner()
        let tools = await ToolchainResolver(runner: runner).resolve(.init())
        guard let ff = tools.tools[.ffmpeg]?.path, tools.tools[.ffprobe] != nil, tools.encoders.contains("libmp3lame") else {
            Issue.record("FFmpeg with libmp3lame is required for MP3 audio tests.")
            return
        }
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source.mkv")
        let output = root.appendingPathComponent("output.mp3")
        _ = try await runner.run(.init(ff, ["-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=30:duration=2", "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000:duration=2", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "libopus", source.path]), output: nil).checked()
        let probe = try await MediaProbe(runner: runner).probe(source, tools: tools)
        let mp3Prefs = OutputPreferences(mode: .audio, audioFormat: .mp3, destination: root)
        let plan = try OutputPlanner.plan(probe, preferences: mp3Prefs, tools: tools)
        #expect(plan.video == .omit)
        #expect(plan.audio == .encode)
        #expect(plan.fileExtension == "mp3")
        #expect(plan.audioEncoder == "libmp3lame")
        try await Transcoder(runner: runner).convert(source, output: output, plan: plan, tools: tools)
        let valid = try await OutputValidator(runner: runner).media(output, source: probe, plan: plan, preferences: mp3Prefs, tools: tools)
        #expect(valid.video == nil)
        #expect(valid.audio?.codec == "mp3")
        #expect(valid.audio?.mp3Compliant == true)
        #expect(valid.container.contains("mp3"))

        // Compliant MP3 input should copy without re-encoding.
        let copyPlan = try OutputPlanner.plan(valid, preferences: mp3Prefs, tools: tools)
        #expect(copyPlan.audio == .copy)
        #expect(copyPlan.fileExtension == "mp3")

        // Missing libmp3lame fails with a clear conversion error.
        let emptyTools = ToolchainSnapshot()
        #expect(throws: AppFailure.self) { try OutputPlanner.plan(probe, preferences: mp3Prefs, tools: emptyTools) }

        // Legacy OutputPreferences JSON without audioFormat defaults to .m4a.
        let legacyJSON = #"{"mode":"Audio Only","preset":"Compatible for editing","destination":"file:///tmp","retainOriginals":false,"authentication":{"none":{}}}"#
        let decoded = try JSONDecoder().decode(OutputPreferences.self, from: Data(legacyJSON.utf8))
        #expect(decoded.audioFormat == .m4a)
    }
}

/// Opt-in only. Keep authorized URLs/cookie references outside the repository and CI.
@Suite(.serialized) struct AuthorizedLiveTests {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["MD_LIVE_URL"] != nil)) func authorizedLivePipeline() async throws {
        guard let text = ProcessInfo.processInfo.environment["MD_LIVE_URL"] else { return }
        let url = try SourceURL.validated(text), runner = ProcessRunner()
        let tools = await ToolchainResolver(runner: runner).resolve(.init())
        let c = try await ExtractorRouter(runner: runner).inspect(url, tools: tools, authentication: .none)
        #expect(c.completenessVerified)
        print("Authorized live case: \(c.items.count) items; engine \(c.engine.rawValue); kinds \(c.items.map { $0.kind.rawValue }.joined(separator: ", "))")
        let evidence = ProcessInfo.processInfo.environment["MD_LIVE_DIRECTORY"].map { URL(fileURLWithPath: $0) }
        let root = try evidence ?? tempDirectory()
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { if evidence == nil { try? FileManager.default.removeItem(at: root) } }
        for item in c.items {
            let stage = try Workspace.create(root: root, job: UUID(), item: item.id)
            let p = OutputPreferences(destination: root)
            let choice = item.kind == .image || c.engine == .galleryDl ? nil : try SourcePlanner.choose(item, preferences: p)
            let source = try await Acquisition(runner: runner).download(collection: c, plan: .init(item: item, source: choice, staging: stage, authentication: .none), tools: tools)
            if item.kind == .image {
                let ext = try OutputValidator.image(source)
                _ = try await FileFinalizer().save(source, to: root, filename: "Live item \(item.index).\(ext)")
            } else {
                let probe = try await MediaProbe(runner: runner).probe(source, tools: tools)
                print("Acquired source: container duration \(probe.duration); video start \(probe.video?.start ?? 0), duration \(probe.video?.duration ?? 0), rates \(probe.video?.frameRate ?? 0)/\(probe.video?.averageRate ?? 0); audio start \(probe.audio?.start ?? 0), duration \(probe.audio?.duration ?? 0)")
                let plan = try OutputPlanner.plan(probe, preferences: p, tools: tools)
                let output = stage.appendingPathComponent("output.\(plan.fileExtension)")
                try await Transcoder(runner: runner).convert(source, output: output, plan: plan, tools: tools)
                let valid = try await OutputValidator(runner: runner).media(output, source: probe, plan: plan, preferences: p, tools: tools)
                print("Validated authorized output: \(valid.video?.codec ?? "none")/\(valid.audio?.codec ?? "none"), \(valid.video?.width ?? 0)x\(valid.video?.height ?? 0), \(valid.duration)s")
                _ = try await FileFinalizer().save(output, to: root, filename: "Live item \(item.index).\(plan.fileExtension)")
            }
        }
    }
}

@Suite(.serialized) struct HardMediaIntegrationTests {
    @Test func rawAACUsesSequentialDuration() async throws {
        let runner = ProcessRunner(), tools = await ToolchainResolver(runner: runner).resolve(.init())
        let ff = try tools.require(.ffmpeg), root = try tempDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("raw.aac"), output = root.appendingPathComponent("output.m4a")
        _ = try await runner.run(.init(ff, ["-v", "error", "-f", "lavfi", "-i", "aevalsrc='if(lt(t,4),0.6*sin(2*PI*1000*t),0)':s=44100:d=8", "-c:a", "aac", "-b:a", "128k", "-f", "adts", source.path]), output: nil).checked()
        let probe = try await MediaProbe(runner: runner).probe(source, tools: tools)
        #expect(abs(probe.effectiveDuration - 8) < 0.1)
        let p = OutputPreferences(mode: .audio, destination: root)
        let plan = try OutputPlanner.plan(probe, preferences: p, tools: tools)
        try await Transcoder(runner: runner).convert(source, output: output, plan: plan, tools: tools)
        let valid = try await OutputValidator(runner: runner).media(output, source: probe, plan: plan, preferences: p, tools: tools)
        #expect(valid.video == nil); #expect(valid.audio?.codec == "aac")
        let broken = AudioPacketTimeline(); broken.accept(Data("0,0.02\n1,0.02\n".utf8))
        #expect(throws: AppFailure.self) { try broken.finish() }
    }
    @Test func flashAndToneSynchronization() async throws {
        let runner = ProcessRunner(), tools = await ToolchainResolver(runner: runner).resolve(.init())
        guard let ff = tools.tools[.ffmpeg]?.path else { Issue.record("FFmpeg is required for media acceptance tests."); return }
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("sync.webm"), output = root.appendingPathComponent("sync.mp4")
        _ = try await runner.run(.init(ff, ["-v", "error", "-f", "lavfi", "-i", "color=black:s=320x180:r=30:d=2,drawbox=x=0:y=0:w=iw:h=ih:color=white:t=fill:enable='gte(t,0.5)'", "-f", "lavfi", "-i", "aevalsrc='if(gte(t,0.5),0.5*sin(2*PI*1000*t),0)':s=48000:d=2", "-c:v", "libvpx-vp9", "-deadline", "realtime", "-cpu-used", "8", "-c:a", "libopus", source.path]), output: nil).checked()
        let probe = try await MediaProbe(runner: runner).probe(source, tools: tools), p = OutputPreferences(destination: root)
        let plan = try OutputPlanner.plan(probe, preferences: p, tools: tools)
        try await Transcoder(runner: runner).convert(source, output: output, plan: plan, tools: tools)
        _ = try await OutputValidator(runner: runner).media(output, source: probe, plan: plan, preferences: p, tools: tools)
        let video = try await runner.run(.init(ff, ["-v", "error", "-i", output.path, "-an", "-vf", "scale=1:1,format=gray", "-f", "rawvideo", "pipe:1"]), output: nil).checked()
        let audio = try await runner.run(.init(ff, ["-v", "error", "-i", output.path, "-vn", "-ac", "1", "-ar", "48000", "-f", "s16le", "pipe:1"]), output: nil).checked()
        let flash = try #require(video.stdout.firstIndex(where: { $0 > 180 }))
        let bytes = [UInt8](audio.stdout)
        let sample = stride(from: 0, to: bytes.count - 1, by: 2).first { offset in abs(Int(Int16(bitPattern: UInt16(bytes[offset]) | UInt16(bytes[offset+1]) << 8))) > 3000 }
        let onset = Double(try #require(sample) / 2) / 48000
        #expect(abs(Double(flash)/30 - onset) < 0.1)
        #expect(abs(onset - 0.5) < 0.1)
    }
    @Test func silentPortraitCapAndAudioCopyMatrix() async throws {
        let runner = ProcessRunner(), tools = await ToolchainResolver(runner: runner).resolve(.init())
        guard let ff = tools.tools[.ffmpeg]?.path else { Issue.record("FFmpeg is required."); return }
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("portrait.webm"), output = root.appendingPathComponent("portrait.mp4")
        _ = try await runner.run(.init(ff, ["-v", "error", "-f", "lavfi", "-i", "testsrc2=size=180x320:rate=30:duration=1", "-an", "-c:v", "libvpx-vp9", "-deadline", "realtime", "-cpu-used", "8", source.path]), output: nil).checked()
        let probe = try await MediaProbe(runner: runner).probe(source, tools: tools), p = OutputPreferences(resolutionCap: 90, destination: root)
        let plan = try OutputPlanner.plan(probe, preferences: p, tools: tools)
        #expect(plan.audio == .omit)
        try await Transcoder(runner: runner).convert(source, output: output, plan: plan, tools: tools)
        let valid = try await OutputValidator(runner: runner).media(output, source: probe, plan: plan, preferences: p, tools: tools)
        #expect(valid.audio == nil); #expect(valid.video?.width == 90); #expect(valid.video?.height == 160)
        let noUpscale = try OutputPlanner.plan(valid, preferences: .init(resolutionCap: 1080, destination: root), tools: tools)
        #expect(noUpscale.video == .copy)
        let h264Opus = root.appendingPathComponent("h264-opus.mkv")
        _ = try await runner.run(.init(ff, ["-v", "error", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=30:duration=1", "-f", "lavfi", "-i", "sine=duration=1:sample_rate=48000", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "libopus", h264Opus.path]), output: nil).checked()
        let opus = try await MediaProbe(runner: runner).probe(h264Opus, tools: tools)
        let audioConvert = try OutputPlanner.plan(opus, preferences: .init(destination: root), tools: tools)
        #expect(audioConvert.video == .copy); #expect(audioConvert.audio == .encode)
        let bad = root.appendingPathComponent("html.mp4"); try Data("<html>not media</html>".utf8).write(to: bad)
        await #expect(throws: AppFailure.self) { try await MediaProbe(runner: runner).probe(bad, tools: tools) }
    }
    @Test func realVFRToCFR() async throws {
        let runner = ProcessRunner(), tools = await ToolchainResolver(runner: runner).resolve(.init())
        guard let ff = tools.tools[.ffmpeg]?.path else { Issue.record("FFmpeg is required."); return }
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("vfr.mkv"), output = root.appendingPathComponent("cfr.mp4")
        _ = try await runner.run(.init(ff, ["-v", "error", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=30:duration=1.5", "-vf", "setpts='if(lt(N,15),N/(30*TB),0.5/TB+(N-15)/(15*TB))'", "-fps_mode", "vfr", "-c:v", "libx264", source.path]), output: nil).checked()
        let probe = try await MediaProbe(runner: runner).probe(source, tools: tools), p = OutputPreferences(destination: root)
        #expect(probe.video?.vfr == true)
        let plan = try OutputPlanner.plan(probe, preferences: p, tools: tools)
        #expect(plan.frameRate != nil)
        try await Transcoder(runner: runner).convert(source, output: output, plan: plan, tools: tools)
        let valid = try await OutputValidator(runner: runner).media(output, source: probe, plan: plan, preferences: p, tools: tools)
        #expect(valid.video?.vfr == false)
    }
}
