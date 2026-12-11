import Foundation
import Testing
import Darwin
@testable import DownloaderCore

func fixture(_ name: String, _ ext: String) -> URL { Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures")! }
func tempDirectory() throws -> URL { let u = FileManager.default.temporaryDirectory.appendingPathComponent("md-tests-\(UUID())"); try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
func prefs(_ cap: Int? = nil, mode: OutputMode = .video) -> OutputPreferences { .init(mode: mode, resolutionCap: cap, destination: URL(fileURLWithPath: "/tmp")) }
private final class Capture: @unchecked Sendable {
    let lock = NSLock(); var data = Data(); var values: [Double?] = []
    func add(_ d: Data) { lock.withLock { data.append(d) } }
    func value(_ d: Double?) { lock.withLock { values.append(d) } }
    var text: String { lock.withLock { String(decoding: data, as: UTF8.self) } }
}
@Suite struct CoreTests {
    @Test func sourcePolicy() throws {
        let c = try YtDlpAdapter.normalize(Data(contentsOf: fixture("youtube", "json")), source: URL(string: "https://example.invalid/video")!)
        let item = c.items[0]
        #expect(try SourcePlanner.choose(item, preferences: prefs()).selector == "401+251")
        #expect(try SourcePlanner.choose(item, preferences: prefs(1080)).selector == "137+251")
        #expect(try SourcePlanner.choose(item, preferences: prefs(mode: .audio)).selector == "251")
        let portrait = MediaItem(id: "portrait", index: 1, kind: .video, title: "Short", sourceURL: c.sourceURL, variants: [.init(id: "p", width: 1080, height: 1920, videoCodec: "vp9", audioCodec: "none")], hasAudio: false)
        let choice = try SourcePlanner.choose(portrait, preferences: prefs(720))
        #expect(choice.expectedResolution == 1080); #expect(choice.needsDownscale); #expect(!choice.hasAudio)
        #expect(throws: AppFailure.self) { try SourcePlanner.choose(portrait, preferences: prefs(mode: .audio)) }
    }
    @Test func instagramOrderAndCompleteness() throws {
        let data = try Data(contentsOf: fixture("instagram-mixed", "json"))
        let c = try GalleryDlAdapter.normalize(data, source: URL(string: "https://instagram.com/p/fixture/")!)
        #expect(c.items.map(\.kind) == [.image, .video, .image]); #expect(c.items.map(\.index) == [1,2,3]); #expect(c.completenessVerified)
        let broken = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\"count\":3", with: "\"count\":4")
        #expect(try !GalleryDlAdapter.normalize(Data(broken.utf8), source: c.sourceURL).completenessVerified)
        let photoOnly = "[[2,\"\",{\"count\":1}],[3,\"https://example.invalid/p.jpg\",{\"post_id\":\"p\",\"num\":1,\"count\":1,\"extension\":\"jpg\"}]]"
        #expect(try GalleryDlAdapter.normalize(Data(photoOnly.utf8), source: c.sourceURL).items.first?.kind == .image)
    }
    @Test func URLAndWorkspaceSafety() throws {
        #expect(throws: AppFailure.self) { try SourceURL.validated("file:///tmp/example.mp4") }
        #expect(throws: AppFailure.self) { try SourceURL.validated("https://youtube.com/playlist?list=test") }
        #expect(throws: AppFailure.self) { try SourceURL.validated("https://instagram.com/person/") }
        #expect(try SourceURL.validated("https://www.x.com/user/status/123?s=20&t=abc").query == nil)
        #expect(try SourceURL.validated("https://mobile.twitter.com/user/status/123?ref=1").query == nil)
        #expect(try SourceURL.validated("https://www.tiktok.com/@user/photo/123?is_from_webapp=1").query == nil)
        #expect(try SourceURL.linkProfile(for: SourceURL.validated("https://youtube.com/watch?v=abc")) == .videoCapable)
        #expect(try SourceURL.linkProfile(for: SourceURL.validated("https://instagram.com/reel/abc/")) == .videoCapable)
        #expect(try SourceURL.linkProfile(for: SourceURL.validated("https://instagram.com/p/abc/")) == .instagramPost)
        #expect(try SourceURL.linkProfile(for: SourceURL.validated("https://www.tiktok.com/@user/photo/123")) == .photoOnly)
        #expect(try SourceURL.linkProfile(for: SourceURL.validated("https://www.tiktok.com/@user/video/123")) == .videoCapable)
        #expect(Workspace.safeName("../../雪\n/title") == "_.._雪__title")
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let link = root.appendingPathComponent("escape")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        #expect(throws: AppFailure.self) { try Workspace.contained(link, in: root) }
    }
    @Test func deterministicFinderDiscovery() async throws {
        let runner = ProcessRunner()
        let s = await ToolchainResolver(runner: runner).resolve(.init(inheritedDirectories: []))
        // Optional integration expectation on provisioned machines; structural ordering is unconditional.
        #expect(ToolchainResolver.candidates(.ffmpeg, .init(architecture: "arm64"))[0].path == "/opt/homebrew/bin/ffmpeg")
        #expect(ToolchainResolver.candidates(.ffmpeg, .init(architecture: "x86_64"))[0].path == "/usr/local/bin/ffmpeg")
        #expect(ToolchainResolver.candidates(.ffmpeg, .init(overrides: [.ffmpeg: URL(fileURLWithPath: "/custom/ffmpeg")], brewPrefix: URL(fileURLWithPath: "/custombrew")))[0].path == "/custom/ffmpeg")
        if FileManager.default.isExecutableFile(atPath: "/opt/homebrew/bin/ffmpeg") { #expect(s.tools[.ffmpeg]?.path.path == "/opt/homebrew/bin/ffmpeg"); #expect(s.tools[.ffprobe] != nil); #expect(s.tools[.ffmpeg]?.homebrewOwned == true) }
        let empty = ToolchainSnapshot(); #expect(!empty.ejsVerified); #expect(empty.missingFormulae.contains("ffmpeg")); #expect(!empty.missingFormulae.contains("ffprobe"))
    }
    @Test func processPipesAndErrors() async throws {
        let runner = ProcessRunner()
        let r = try await runner.run(.init(URL(fileURLWithPath: "/usr/bin/python3"), [fixture("process-helper", "py").path, "pipes"], timeout: 10), output: nil)
        #expect(r.status == 0); #expect(r.text == String(repeating: "雪\n", count: 100)); #expect(r.stderr.count >= 100 * 16384); #expect(r.stderr.contains(Data(repeating: 101, count: 16384)))
        let failure = try await runner.run(.init(URL(fileURLWithPath: "/usr/bin/python3"), [fixture("process-helper", "py").path, "fail"]), output: nil)
        #expect(failure.status == 7)
        await #expect(throws: AppFailure.timedOut) { try await runner.run(.init(URL(fileURLWithPath: "/usr/bin/python3"), [fixture("process-helper", "py").path, "hang"], timeout: 0.1), output: nil) }
        await #expect(throws: AppFailure.oversized) { try await runner.run(.init(URL(fileURLWithPath: "/usr/bin/python3"), [fixture("process-helper", "py").path, "pipes"], outputLimit: 1000), output: nil) }
    }
    @Test func cancelAndQuitProcessTree() async throws {
        let runner = ProcessRunner(), capture = Capture()
        let task = Task { try await runner.run(.init(URL(fileURLWithPath: "/usr/bin/python3"), [fixture("process-helper", "py").path, "tree"], timeout: 10), output: { channel, data in if channel == .stdout { capture.add(data) } }) }
        for _ in 0..<100 where !capture.text.contains("\n") { try await Task.sleep(for: .milliseconds(20)) }
        let pids = capture.text.split(whereSeparator: \.isWhitespace).compactMap { Int32($0) }
        #expect(pids.count == 2)
        task.cancel()
        do { _ = try await task.value; Issue.record("Cancellation unexpectedly succeeded") } catch is CancellationError {} catch { Issue.record(error) }
        try await Task.sleep(for: .milliseconds(150))
        for pid in pids { #expect(kill(pid, 0) != 0) }
        #expect(runner.activeCount == 0)
        let quit = Task { try await runner.run(.init(URL(fileURLWithPath: "/usr/bin/python3"), [fixture("process-helper", "py").path, "tree"], timeout: 10), output: nil) }
        try await Task.sleep(for: .milliseconds(200)); await runner.cancelAll()
        do { _ = try await quit.value; Issue.record("Quit unexpectedly succeeded") } catch is CancellationError {} catch { Issue.record(error) }
        #expect(runner.activeCount == 0)
    }
    @Test func progressChunks() {
        let capture = Capture(); let parser = MachineProgressParser { capture.value($0) }
        for byte in Data("MD_PROGRESS {\"downloaded_bytes\":50,\"total_bytes\":100,\"filename\":\"雪\"}\n".utf8) { parser.accept(.stdout, Data([byte])) }
        #expect(capture.values.count == 1); #expect(capture.values.first! == 0.5)
    }
    @Test func finalizationAndPersistence() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let stage = root.appendingPathComponent("stage.bin"), dest = root.appendingPathComponent("destination 雪")
        try Data(repeating: 42, count: 100000).write(to: stage); try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: false)
        let f = FileFinalizer()
        let first = try await f.save(stage, to: dest, filename: "../../name.bin"), second = try await f.save(stage, to: dest, filename: "../../name.bin")
        #expect(first != second); #expect(try Workspace.hash(first) == Workspace.hash(stage))
        await #expect(throws: AppFailure.self) { try await f.save(stage, to: root.appendingPathComponent("missing"), filename: "x.bin") }
        let collection = try YtDlpAdapter.normalize(Data(contentsOf: fixture("youtube", "json")), source: URL(string: "https://example.invalid/video")!)
        var job = JobRecord(collection: collection, preferences: .init(resolutionCap: 1080, destination: dest), selected: [collection.items[0].id]); job.stage = .converting; job.children[0].stage = .converting
        let store = JobStore(file: root.appendingPathComponent("jobs.json")); try await store.save([job]); let loaded = try await store.load()
        #expect(loaded[0].stage == .interrupted); #expect(loaded[0].preferences.resolutionCap == 1080)
        #expect(loaded[0].children[0].stage == .interrupted)
    }
}

@Suite struct ConfigurationAndSecurityTests {
    @Test func diagnosticExportOmitsPrivateData() throws {
        let secret = "private-marker-82"
        let url = URL(string: "https://example.invalid/\(secret)?token=credential")!
        let item = MediaItem(id: secret, index: 1, kind: .video, title: secret, sourceURL: url)
        let collection = MediaCollection(sourceURL: url, id: secret, title: secret, site: secret, items: [item], completenessVerified: true)
        var job = JobRecord(collection: collection, preferences: .init(destination: URL(fileURLWithPath: "/tmp/\(secret)"), authentication: .browser(secret)), selected: [secret])
        job.stage = .failed; job.error = secret; job.children[0].error = secret
        var tools = ToolchainSnapshot(); tools.issues = [secret]; tools.encoders = [secret, "libx264"]
        tools.tools[.ytDlp] = .init(name: .ytDlp, path: URL(fileURLWithPath: "/tmp/\(secret)"), resolvedPath: URL(fileURLWithPath: "/tmp/\(secret)"), version: "2026.09.25", homebrewOwned: false, architecture: secret)
        tools.tools[.ffmpeg] = .init(name: .ffmpeg, path: url, resolvedPath: url, version: secret + " https://example.invalid", homebrewOwned: false, architecture: secret)
        let data = try Diagnostics.report(tools: tools, jobs: [job])
        let text = String(decoding: data, as: UTF8.self)
        #expect(!text.contains(secret)); #expect(!text.contains("credential")); #expect(!text.contains("example.invalid"))
        #expect(!text.contains("/tmp")); #expect(text.contains("2026.09.25")); #expect(text.contains("Failed"))
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(root["softwareH264Available"] as? Bool == true)
        #expect((root["jobCountsByStage"] as? [String: Int])?["Failed"] == 1)
    }
    @Test func configIsolationAndArgumentSafety() async throws {
        let opts = EngineOptions.yt(.init(), .none)
        #expect(opts.contains("--ignore-config")); #expect(opts.contains("--no-plugin-dirs")); #expect(opts.contains("--no-remote-components")); #expect(opts.contains("--no-playlist"))
        #expect(opts.contains("--color")); #expect(opts.contains("never"))
        let value = "$(touch /tmp/should-not-exist); `echo bad` 雪"
        let r = try await ProcessRunner().run(.init(URL(fileURLWithPath: "/usr/bin/python3"), ["-c", "import sys; print(sys.argv[1])", value]), output: nil)
        #expect(r.text.trimmingCharacters(in: .newlines) == value)
        #expect(!FileManager.default.fileExists(atPath: "/tmp/should-not-exist"))
        #expect(!Diagnostics.redact("Authorization: secret\nhttps://cdn.invalid/file?token=secret").contains("secret"))
        let colored = "\u{001B}[0m\u{001B}[1m\u{001B}[31merror\u{001B}[0m: Uncaught TypeError"
        #expect(Diagnostics.redact(colored) == "error: Uncaught TypeError")
    }
    @Test func homebrewMutationRefreshesFormulaIndex() async throws {
        final class RecordingRunner: ProcessRunning, @unchecked Sendable {
            let lock = NSLock()
            var requests: [ProcessRequest] = []
            func run(_ request: ProcessRequest, output: ProcessOutput?) async throws -> ProcessResult {
                lock.withLock { requests.append(request) }
                return ProcessResult(status: 0, stdout: Data(), stderr: Data(), truncated: false)
            }
            func cancelAll() async {}
        }
        let prefix = URL(fileURLWithPath: "/opt/homebrew")
        var snapshot = ToolchainSnapshot()
        snapshot.tools[.brew] = .init(name: .brew, path: prefix.appendingPathComponent("bin/brew"), resolvedPath: prefix.appendingPathComponent("bin/brew"), version: "Homebrew 7.0.7", homebrewOwned: false, architecture: "arm64")
        snapshot.tools[.ytDlp] = .init(name: .ytDlp, path: prefix.appendingPathComponent("bin/yt-dlp"), resolvedPath: prefix.appendingPathComponent("Cellar/yt-dlp/2026.10.26/bin/yt-dlp"), version: "2026.10.26", homebrewOwned: true, architecture: "arm64", homebrewPrefix: prefix)
        snapshot.tools[.deno] = .init(name: .deno, path: prefix.appendingPathComponent("bin/deno"), resolvedPath: prefix.appendingPathComponent("Cellar/deno/2.9.8/bin/deno"), version: "deno 2.9.8", homebrewOwned: true, architecture: "arm64", homebrewPrefix: prefix)
        #expect(snapshot.environment["HOMEBREW_NO_AUTO_UPDATE"] == "1")
        #expect(snapshot.environment["NO_COLOR"] == "1")
        let runner = RecordingRunner()
        try await HomebrewManager(runner: runner).mutate(snapshot: snapshot, update: true, engineIdle: true)
        let request = try #require(runner.requests.first)
        #expect(request.arguments == ["upgrade", "deno", "yt-dlp"])
        #expect(request.environment["HOMEBREW_NO_AUTO_UPDATE"] == nil)
        #expect(request.environment["HOMEBREW_API_AUTO_UPDATE_SECS"] == "0")
        #expect(request.environment["NONINTERACTIVE"] == "1")
        #expect(request.environment["HOMEBREW_NO_ANALYTICS"] == "1")
        #expect(request.environment["NO_COLOR"] == "1")
    }
    @Test func homebrewOutdatedCheckParsesPreambleAndExitCodes() async throws {
        final class ScriptedRunner: ProcessRunning, @unchecked Sendable {
            let lock = NSLock()
            var requests: [ProcessRequest] = []
            var nextResult: ProcessResult
            init(_ result: ProcessResult) { self.nextResult = result }
            func setResult(_ result: ProcessResult) { lock.withLock { nextResult = result } }
            func run(_ request: ProcessRequest, output: ProcessOutput?) async throws -> ProcessResult {
                lock.withLock {
                    requests.append(request)
                    return nextResult
                }
            }
            func cancelAll() async {}
        }
        let prefix = URL(fileURLWithPath: "/opt/homebrew")
        var snapshot = ToolchainSnapshot()
        snapshot.tools[.brew] = .init(name: .brew, path: prefix.appendingPathComponent("bin/brew"), resolvedPath: prefix.appendingPathComponent("bin/brew"), version: "Homebrew 7.0.7", homebrewOwned: false, architecture: "arm64")
        snapshot.tools[.ytDlp] = .init(name: .ytDlp, path: prefix.appendingPathComponent("bin/yt-dlp"), resolvedPath: prefix.appendingPathComponent("Cellar/yt-dlp/2026.10.26/bin/yt-dlp"), version: "2026.10.26", homebrewOwned: true, architecture: "arm64", homebrewPrefix: prefix)
        snapshot.tools[.ffmpeg] = .init(name: .ffmpeg, path: prefix.appendingPathComponent("bin/ffmpeg"), resolvedPath: prefix.appendingPathComponent("Cellar/ffmpeg/9.0.2_1/bin/ffmpeg"), version: "ffmpeg version 9.0.2", homebrewOwned: true, architecture: "arm64", homebrewPrefix: prefix)
        snapshot.tools[.ffprobe] = .init(name: .ffprobe, path: prefix.appendingPathComponent("bin/ffprobe"), resolvedPath: prefix.appendingPathComponent("Cellar/ffmpeg/9.0.2_1/bin/ffprobe"), version: "ffprobe version 9.0.2", homebrewOwned: true, architecture: "arm64", homebrewPrefix: prefix)
        snapshot.tools[.deno] = .init(name: .deno, path: prefix.appendingPathComponent("bin/deno"), resolvedPath: prefix.appendingPathComponent("Cellar/deno/2.9.8/bin/deno"), version: "deno 2.9.8", homebrewOwned: true, architecture: "arm64", homebrewPrefix: prefix)

        let stdoutWithPreamble = """
        ==> Downloading Homebrew API data
        {
          "formulae": [
            {"name": "deno", "installed_versions": ["2.9.8"], "current_version": "2.9.9", "pinned": false, "pinned_version": null},
            {"name": "ffmpeg", "installed_versions": ["9.0.2_1"], "current_version": "9.1", "pinned": true, "pinned_version": "9.0.2_1"},
            {"name": "yt-dlp", "installed_versions": ["2026.10.26"], "current_version": "2026.12.6", "pinned": false, "pinned_version": null}
          ],
          "casks": []
        }
        """
        let runner = ScriptedRunner(ProcessResult(status: 1, stdout: Data(stdoutWithPreamble.utf8), stderr: Data(), truncated: false))
        let manager = HomebrewManager(runner: runner)
        let updates = try await manager.checkOutdated(snapshot: snapshot)
        #expect(updates == [
            ToolUpdate(formula: "yt-dlp", installedVersion: "2026.10.26", availableVersion: "2026.12.6"),
            ToolUpdate(formula: "deno", installedVersion: "2.9.8", availableVersion: "2.9.9")
        ])
        let request = try #require(runner.requests.first)
        #expect(request.arguments == ["outdated", "--formula", "--json=v2", "deno", "ffmpeg", "yt-dlp"])
        #expect(request.environment["HOMEBREW_NO_AUTO_UPDATE"] == "1")
        #expect(request.environment["HOMEBREW_FORCE_API_AUTO_UPDATE"] == "1")
        #expect(request.environment["HOMEBREW_API_AUTO_UPDATE_SECS"] == "0")
        #expect(request.environment["NONINTERACTIVE"] == "1")
        #expect(request.environment["HOMEBREW_NO_ANALYTICS"] == "1")

        runner.setResult(ProcessResult(status: 0, stdout: Data("{\"formulae\":[],\"casks\":[]}".utf8), stderr: Data(), truncated: false))
        #expect(try await manager.checkOutdated(snapshot: snapshot).isEmpty)

        runner.setResult(ProcessResult(status: 2, stdout: Data(), stderr: Data("fatal: unable to access network".utf8), truncated: false))
        await #expect(throws: AppFailure.self) { _ = try await manager.checkOutdated(snapshot: snapshot) }
    }
    @Test func youtubeChallengeFailureSuggestsToolUpdate() {
        let stderr = """
        WARNING: [youtube] [jsc] Error solving n challenge request using "deno" provider: Error running deno process (returncode: 1): \u{001B}[0m\u{001B}[1m\u{001B}[31merror\u{001B}[0m: Uncaught (in promise) TypeError: a.addOnDisposeCallback is not a function
        WARNING: [youtube] wRJ30Ae80M0: n challenge solving failed: Some formats may be missing. For more details, refer to https://github.com/yt-dlp/yt-dlp/wiki/EJS
        ERROR: [youtube] wRJ30Ae80M0: This video is not available
        """
        let failed = ProcessResult(status: 1, stdout: Data(), stderr: Data(stderr.utf8), truncated: false)
        do {
            _ = try YtDlpAdapter.checked(failed)
            Issue.record("Expected outdatedTool failure")
        } catch let AppFailure.outdatedTool(message) {
            #expect(YtDlpAdapter.suggestsToolUpdate(message))
            #expect(!message.contains("\u{001B}["))
            #expect(!message.contains("github.com"))
            #expect(message.contains("Settings → Tools"))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
        let generic = ProcessResult(status: 1, stdout: Data(), stderr: Data("ERROR: [youtube] abc: Private video".utf8), truncated: false)
        do {
            _ = try YtDlpAdapter.checked(generic)
            Issue.record("Expected generic process failure")
        } catch let AppFailure.process(message) {
            #expect(!YtDlpAdapter.suggestsToolUpdate(message))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
    @Test func publicOnlyAccessAndFutureStore() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("cookies.txt"); let bytes = Data("# Netscape HTTP Cookie File\n".utf8); try bytes.write(to: original)
        #expect(throws: AppFailure.self) { try PublicAccess.require(.cookies(original)) }
        #expect(throws: AppFailure.self) { try PublicAccess.require(.browser("chrome")) }
        try PublicAccess.require(.none)
        #expect(!EngineOptions.yt(.init(), .none).contains("--cookies-from-browser"))
        #expect(!EngineOptions.yt(.init(), .none).contains("--cookies"))
        #expect(try Data(contentsOf: original) == bytes)
        let file = root.appendingPathComponent("future.json"); try Data("{\"version\":99,\"jobs\":[]}".utf8).write(to: file)
        await #expect(throws: AppFailure.self) { try await JobStore(file: file).load() }
        #expect(FileManager.default.fileExists(atPath: file.path))
    }
    @Test func brokenOverrideIsNotPersistedCellarIdentity() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let broken = root.appendingPathComponent("ffmpeg"); try FileManager.default.createSymbolicLink(at: broken, withDestinationURL: root.appendingPathComponent("gone"))
        let snapshot = await ToolchainResolver(runner: ProcessRunner()).resolve(.init(overrides: [.ffmpeg: broken]))
        #expect(snapshot.tools[.ffmpeg]?.path != broken)
        if let ff = snapshot.tools[.ffmpeg] { #expect(!ff.path.path.contains("/Cellar/")); #expect(ff.resolvedPath != ff.path) }
    }
}

@Suite struct InstalledGalleryContractTests {
    @Test func realGalleryOfflineMixedExtraction() async throws {
        let runner = ProcessRunner(), tools = await ToolchainResolver(runner: runner).resolve(.init())
        guard let prefix = tools.tools[.galleryDl]?.homebrewPrefix else { Issue.record("Homebrew gallery-dl is required to verify the real Instagram schema."); return }
        let python = prefix.appendingPathComponent("opt/gallery-dl/libexec/bin/python")
        let result = try await runner.run(.init(python, ["-I", fixture("gallery-offline", "py").path], timeout: 15), output: nil).checked()
        let c = try GalleryDlAdapter.normalize(result.stdout, source: URL(string: "https://instagram.com/p/fixture/")!)
        #expect(c.items.map(\.kind) == [.image, .video, .image])
        #expect(c.items.map(\.index) == [1,2,3]); #expect(c.completenessVerified)
        #expect(c.engine == .galleryDl)
    }
}

@Suite struct RealFFmpegCancellationTests {
    @Test func ownedFFmpegChildDiesOnQuit() async throws {
        let runner = ProcessRunner(), capture = Capture()
        let tools = await ToolchainResolver(runner: runner).resolve(.init())
        let ff = try #require(tools.tools[.ffmpeg]?.path)
        let parent = Task { try await runner.run(.init(URL(fileURLWithPath: "/usr/bin/python3"), [fixture("process-helper", "py").path, "ffmpeg-tree", ff.path], timeout: 10), output: { channel, data in if channel == .stdout { capture.add(data) } }) }
        for _ in 0..<100 where !capture.text.contains("\n") { try await Task.sleep(for: .milliseconds(20)) }
        let pids = capture.text.split(whereSeparator: \.isWhitespace).compactMap { Int32($0) }
        #expect(pids.count == 2)
        await runner.cancelAll()
        do { _ = try await parent.value; Issue.record("Quit did not cancel") } catch is CancellationError {} catch { Issue.record(error) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(runner.activeCount == 0)
        for pid in pids { #expect(kill(pid, 0) != 0) }
    }
}

@Suite struct PostprocessProgressTests {
    @Test func structuredMergeStageReplacesNetworkPercentage() {
        let stages = StageCapture()
        let parser = MachineProgressParser(stage: { stages.add($0) }, receive: { _ in })
        let bytes = Data("MD_POSTPROCESS {\"status\":\"started\",\"postprocessor\":\"Merger\"}\n".utf8)
        for byte in bytes { parser.accept(.stdout, Data([byte])) }
        #expect(stages.values == [.merging])
    }
}
private final class StageCapture: @unchecked Sendable {
    let lock = NSLock(); var values: [JobStage] = []
    func add(_ stage: JobStage) { lock.withLock { values.append(stage) } }
}
