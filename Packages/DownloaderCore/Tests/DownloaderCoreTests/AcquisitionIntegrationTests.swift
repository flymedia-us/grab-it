import Foundation
import Testing
import Darwin
import ImageIO
@testable import DownloaderCore
private final class ServerState: @unchecked Sendable {
    let lock = NSLock(); var bytes = Data()
    func append(_ d: Data) { lock.withLock { bytes.append(d) } }
    var port: Int? { lock.withLock { Int(String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)) } }
}
private struct LocalInfoRunner: ProcessRunning {
    let underlying: ProcessRunner
    let info: URL
    func run(_ r: ProcessRequest, output: ProcessOutput?) async throws -> ProcessResult {
        if r.executable.lastPathComponent == "yt-dlp" {
            let args = Array(r.arguments.prefix { $0 != "--" }) + ["--no-clean-info-json", "--load-info-json", info.path]
            return try await underlying.run(.init(r.executable, args, environment: r.environment, directory: r.directory, timeout: r.timeout), output: output)
        }
        return try await underlying.run(r, output: output)
    }
    func cancelAll() async { await underlying.cancelAll() }
}
@Suite(.serialized) struct AcquisitionIntegrationTests {
    @Test func realYtDlpFFmpegMergeCancellation() async throws {
        let runner = ProcessRunner(), serverRunner = ProcessRunner()
        var tools = await ToolchainResolver(runner: runner).resolve(.init())
        let ff = try tools.require(.ffmpeg), yt = try tools.require(.ytDlp)
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        _ = try await runner.run(.init(ff, ["-v", "error", "-y", "-f", "lavfi", "-i", "color=size=160x90:rate=30:duration=12", "-an", "-c:v", "libx264", root.appendingPathComponent("video.mp4").path]), output: nil).checked()
        _ = try await runner.run(.init(ff, ["-v", "error", "-y", "-f", "lavfi", "-i", "sine=duration=12", "-c:a", "aac", root.appendingPathComponent("audio.m4a").path]), output: nil).checked()
        let wrappers = root.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: wrappers, withIntermediateDirectories: false)
        // Test-only wrappers preserve real engine PIDs across exec. Rate-limit FFmpeg
        // inputs to make an actual yt-dlp-owned merge long enough to cancel reliably.
        for (name, real) in [("yt-dlp", yt), ("ffmpeg", ff)] {
            let script = """
            #!/usr/bin/python3
            import base64, os, sys
            real = os.fsdecode(base64.b64decode('\(Data(real.path.utf8).base64EncodedString())'))
            pidfile = os.fsdecode(base64.b64decode('\(Data(root.appendingPathComponent(name + ".pid").path.utf8).base64EncodedString())'))
            args = sys.argv[1:]
            if '\(name)' == 'yt-dlp' or '-i' in args:
                with open(pidfile, 'w') as file: file.write(str(os.getpid()))
            if '\(name)' == 'ffmpeg' and '-i' in args:
                slow = []
                for arg in args:
                    if arg == '-i': slow.append('-re')
                    slow.append(arg)
                args = slow
            os.execv(real, [real] + args)
            """
            let path = wrappers.appendingPathComponent(name)
            try Data(script.utf8).write(to: path)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: path.path)
            let toolName: ToolName = name == "yt-dlp" ? .ytDlp : .ffmpeg
            tools.tools[toolName] = .init(name: toolName, path: path, resolvedPath: real, version: "test wrapper", homebrewOwned: false, architecture: "native")
        }
        let state = ServerState()
        let server = Task { try await serverRunner.run(.init(URL(fileURLWithPath: "/usr/bin/python3"), [fixture("http-helper", "py").path, root.path], timeout: 60), output: { channel, data in if channel == .stdout { state.append(data) } }) }
        do {
            for _ in 0..<100 where state.port == nil { try await Task.sleep(for: .milliseconds(20)) }
            let port = try #require(state.port), base = "http://127.0.0.1:\(port)"
            let json: [String: Any] = ["id": "cancel-merge", "title": "Local cancellation fixture", "extractor": "generic", "extractor_key": "Generic", "webpage_url": "\(base)/watch", "duration": 12, "formats": [
                ["format_id": "v", "url": "\(base)/video.mp4", "ext": "mp4", "vcodec": "h264", "acodec": "none", "width": 160, "height": 90],
                ["format_id": "a", "url": "\(base)/audio.m4a", "ext": "m4a", "vcodec": "none", "acodec": "aac"]
            ]]
            let data = try JSONSerialization.data(withJSONObject: json), info = root.appendingPathComponent("info.json")
            try data.write(to: info)
            let collection = try YtDlpAdapter.normalize(data, source: URL(string: "\(base)/watch")!), item = collection.items[0]
            let choice = try SourcePlanner.choose(item, preferences: prefs())
            for quit in [false, true] {
                try? FileManager.default.removeItem(at: root.appendingPathComponent("ffmpeg.pid"))
                let stage = try Workspace.create(root: root, job: UUID(), item: item.id), snapshot = tools
                let download = Task { try await Acquisition(runner: LocalInfoRunner(underlying: runner, info: info)).download(collection: collection, plan: .init(item: item, source: choice, staging: stage, authentication: .none), tools: snapshot) }
                let pidfile = root.appendingPathComponent("ffmpeg.pid")
                for _ in 0..<250 where !FileManager.default.fileExists(atPath: pidfile.path) { try await Task.sleep(for: .milliseconds(20)) }
                guard FileManager.default.fileExists(atPath: pidfile.path) else {
                    download.cancel(); _ = try? await download.value
                    throw AppFailure.process("yt-dlp did not start the fixture FFmpeg merge.")
                }
                let ffPID = try #require(Int32(String(contentsOf: pidfile, encoding: .utf8)))
                let ytPID = try #require(Int32(String(contentsOf: root.appendingPathComponent("yt-dlp.pid"), encoding: .utf8)))
                try await Task.sleep(for: .milliseconds(100))
                #expect(kill(ffPID, 0) == 0); #expect(kill(ytPID, 0) == 0)
                if quit { await runner.cancelAll() } else { download.cancel() }
                do { _ = try await download.value; Issue.record("Merge cancellation unexpectedly completed") } catch is CancellationError {} catch { Issue.record(error) }
                #expect(runner.activeCount == 0)
                for _ in 0..<50 where kill(ffPID, 0) == 0 || kill(ytPID, 0) == 0 { try await Task.sleep(for: .milliseconds(20)) }
                #expect(kill(ffPID, 0) != 0); #expect(kill(ytPID, 0) != 0)
            }
        } catch { server.cancel(); _ = try? await server.value; await runner.cancelAll(); throw error }
        server.cancel(); _ = try? await server.value
        #expect(serverRunner.activeCount == 0)
    }
    @Test func bestSourceDownloadMergeAndConvert() async throws {
        let runner = ProcessRunner(), tools = await ToolchainResolver(runner: runner).resolve(.init())
        guard let ff = tools.tools[.ffmpeg]?.path, tools.tools[.ytDlp] != nil, tools.encoders.contains("libvpx-vp9") else { Issue.record("Required Homebrew media tools are missing from the acceptance-test machine."); return }
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        for (filename, size, codec) in [("low.mp4", "160x90", "libx264"), ("best.webm", "320x180", "libvpx-vp9")] {
            var args = ["-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=size=\(size):rate=30:duration=2", "-an", "-c:v", codec]
            if codec == "libvpx-vp9" { args += ["-deadline", "realtime", "-cpu-used", "8"] }
            _ = try await runner.run(.init(ff, args + [root.appendingPathComponent(filename).path]), output: nil).checked()
        }
        _ = try await runner.run(.init(ff, ["-v", "error", "-y", "-f", "lavfi", "-i", "sine=frequency=1000:sample_rate=48000:duration=2", "-c:a", "libopus", root.appendingPathComponent("audio.webm").path]), output: nil).checked()
        _ = try await runner.run(.init(ff, ["-v", "error", "-y", "-f", "lavfi", "-i", "color=size=1920x1080", "-frames:v", "1", "-threads", "1", root.appendingPathComponent("preview.png").path]), output: nil).checked()
        try Data(repeating: 0, count: 4 * 1024 * 1024 + 1).write(to: root.appendingPathComponent("oversized.bin"))
        let state = ServerState()
        let server = Task { try await runner.run(.init(URL(fileURLWithPath: "/usr/bin/python3"), [fixture("http-helper", "py").path, root.path], timeout: 60), output: { channel, data in if channel == .stdout { state.append(data) } }) }
        do {
            for _ in 0..<100 where state.port == nil { try await Task.sleep(for: .milliseconds(20)) }
            guard let port = state.port else { throw AppFailure.process("Local fixture server failed to start.") }
            let base = "http://127.0.0.1:\(port)"
            let previews = ThumbnailCache()
            let thumbnail = try #require(await previews.data(for: URL(string: "\(base)/preview.png")!))
            let imageSource = try #require(CGImageSourceCreateWithData(thumbnail as CFData, nil))
            let image = try #require(CGImageSourceCreateImageAtIndex(imageSource, 0, nil))
            #expect(image.width == 160); #expect(image.height <= 160)
            #expect(await previews.data(for: URL(string: "\(base)/oversized.bin")!) == nil)
            #expect(await previews.data(for: URL(string: "file:///tmp/preview.png")!) == nil)
            let photo = MediaItem(id: "photo", index: 1, kind: .image, title: "Public original fixture", sourceURL: URL(string: "\(base)/preview.png")!, hasAudio: false)
            let photos = MediaCollection(sourceURL: photo.sourceURL, id: "public-photo", title: photo.title, site: "Fixture", items: [photo], completenessVerified: true)
            let imageStage = try Workspace.create(root: root, job: UUID(), item: photo.id)
            let originalImage = try await Acquisition(runner: runner).download(collection: photos, plan: .init(item: photo, source: nil, staging: imageStage, authentication: .none), tools: tools)
            #expect(try Workspace.hash(originalImage) == Workspace.hash(root.appendingPathComponent("preview.png")))
            #expect(try OutputValidator.image(originalImage) == "png")
            let cancelledImage = imageStage.appendingPathComponent("cancelled.image")
            let stalled = Task { try await PublicHTTPClient().downloadImage(URL(string: "\(base)/slow-preview.png")!, to: cancelledImage, progress: nil) }
            try await Task.sleep(for: .milliseconds(50))
            let cancelTime = Date(); stalled.cancel()
            do { try await stalled.value; Issue.record("Cancelled HTTP image request unexpectedly completed") } catch is CancellationError {} catch { Issue.record(error) }
            #expect(Date().timeIntervalSince(cancelTime) < 2)
            #expect(!FileManager.default.fileExists(atPath: cancelledImage.path))
            let json: [String: Any] = ["id": "local-source", "title": "Local source quality proof", "extractor": "generic", "extractor_key": "Generic", "webpage_url": "\(base)/watch", "duration": 2, "formats": [
                ["format_id": "v-low", "url": "\(base)/low.mp4", "ext": "mp4", "vcodec": "h264", "acodec": "none", "width": 160, "height": 90],
                ["format_id": "a-high", "url": "\(base)/audio.webm", "ext": "webm", "vcodec": "none", "acodec": "opus", "tbr": 128],
                ["format_id": "v-high", "url": "\(base)/best.webm", "ext": "webm", "vcodec": "vp9", "acodec": "none", "width": 320, "height": 180]
            ]]
            let info = root.appendingPathComponent("info.json"), data = try JSONSerialization.data(withJSONObject: json)
            try data.write(to: info)
            let collection = try YtDlpAdapter.normalize(data, source: URL(string: "\(base)/watch")!)
            let preferences = OutputPreferences(destination: root), item = collection.items[0]
            let choice = try SourcePlanner.choose(item, preferences: preferences)
            #expect(choice.selector == "v-high+a-high")
            let stage = try Workspace.create(root: root, job: UUID(), item: item.id)
            let acquired = try await Acquisition(runner: LocalInfoRunner(underlying: runner, info: info)).download(collection: collection, plan: .init(item: item, source: choice, staging: stage, authentication: .none), tools: tools)
            let source = try await MediaProbe(runner: runner).probe(acquired, tools: tools)
            #expect(source.video?.codec == "vp9"); #expect(source.audio?.codec == "opus"); #expect(source.video?.width == 320)
            let plan = try OutputPlanner.plan(source, preferences: preferences, tools: tools), output = stage.appendingPathComponent("export.mp4")
            try await Transcoder(runner: runner).convert(acquired, output: output, plan: plan, tools: tools)
            let valid = try await OutputValidator(runner: runner).media(output, source: source, plan: plan, preferences: preferences, tools: tools)
            #expect(valid.video?.width == 320); #expect(valid.video?.codec == "h264"); #expect(valid.audio?.codec == "aac")
            _ = try await FileFinalizer().save(output, to: root, filename: "Downloaded fixture.mp4")
            // A real HTTP 403 is recovered by one fresh engine invocation without
            // choosing the lower-resolution H.264 format or parsing console text.
            var transient = json
            var transientFormats = json["formats"] as! [[String: Any]]
            transientFormats[2]["url"] = "\(base)/transient-best.webm"
            transient["formats"] = transientFormats
            let transientInfo = root.appendingPathComponent("transient.json")
            try JSONSerialization.data(withJSONObject: transient).write(to: transientInfo)
            let retryStage = try Workspace.create(root: root, job: UUID(), item: item.id)
            let retried = try await Acquisition(runner: LocalInfoRunner(underlying: runner, info: transientInfo)).download(collection: collection, plan: .init(item: item, source: choice, staging: retryStage, authentication: .none), tools: tools)
            let retriedProbe = try await MediaProbe(runner: runner).probe(retried, tools: tools)
            #expect(retriedProbe.video?.codec == "vp9"); #expect(retriedProbe.video?.width == 320)
            #expect(try String(contentsOf: root.appendingPathComponent("transient-attempts.txt"), encoding: .utf8) == "2")
            // A normalized multi-video post must download only its selected child, even if format IDs repeat.
            var first = json, second = json
            first["id"] = "first-child"; first["formats"] = Array((json["formats"] as! [[String: Any]]).prefix(2))
            second["id"] = "second-child"
            let postJSON: [String: Any] = ["_type": "playlist", "extractor": "generic", "extractor_key": "Generic", "webpage_url": "\(base)/post", "id": "local-post", "title": "Local multi-video post", "entries": [first, second]]
            let postData = try JSONSerialization.data(withJSONObject: postJSON), postInfo = root.appendingPathComponent("post.json")
            try postData.write(to: postInfo)
            let post = try YtDlpAdapter.normalize(postData, source: URL(string: "https://x.com/fixture/status/1")!), child = post.items[1]
            let childChoice = try SourcePlanner.choose(child, preferences: preferences), childStage = try Workspace.create(root: root, job: UUID(), item: child.id)
            let childSource = try await Acquisition(runner: LocalInfoRunner(underlying: runner, info: postInfo)).download(collection: post, plan: .init(item: child, source: childChoice, staging: childStage, authentication: .none), tools: tools)
            let childProbe = try await MediaProbe(runner: runner).probe(childSource, tools: tools)
            #expect(childProbe.video?.width == 320); #expect(childProbe.video?.codec == "vp9")
        } catch { server.cancel(); _ = try? await server.value; throw error }
        server.cancel(); _ = try? await server.value
        #expect(runner.activeCount == 0)
    }
}
