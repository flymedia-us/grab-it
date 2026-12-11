import AppKit
import SwiftUI
import DownloaderCore

/// Offline checks for inspection removal and a fixture window for exercising
/// the actual SwiftUI buttons without starting downloads or restoring history.
@main enum AppUIRegression {
    @MainActor static func inspection(_ title: String, source: URL? = nil, thumbnail: URL? = nil) -> Inspection {
        let url = source ?? URL(string: "https://example.invalid/\(title)")!
        let item = MediaItem(id: title, index: 1, kind: .video, title: title, sourceURL: url, thumbnail: thumbnail, duration: 60,
                             variants: [.init(id: "1080", width: 1920, height: 1080, videoCodec: "h264", audioCodec: "aac")], hasAudio: true)
        let collection = MediaCollection(sourceURL: url, id: title, title: title, site: "Offline fixture", items: [item], completenessVerified: true)
        return Inspection(collection: collection, selected: [item.id])
    }

    @MainActor static func preview(_ name: String, color: NSColor) -> URL {
        let image = NSImage(size: NSSize(width: 480, height: 300), flipped: false) { rect in
            NSGradient(starting: color, ending: .systemIndigo)!.draw(in: rect, angle: 30)
            NSColor.white.withAlphaComponent(0.2).setFill()
            NSBezierPath(ovalIn: NSRect(x: 240, y: 90, width: 280, height: 280)).fill()
            NSBezierPath(ovalIn: NSRect(x: -60, y: -120, width: 340, height: 340)).fill()
            NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 32, weight: .bold), .foregroundColor: NSColor.white]).draw(at: NSPoint(x: 30, y: 35))
            return true
        }
        let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
        let url = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("preview-\(name).png")
        try! bitmap.representation(using: .png, properties: [:])!.write(to: url)
        return url
    }

    @MainActor static func main() {
        let suite = "us.flymedia.GrabIt.Tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let model = AppModel(defaults: defaults)
        precondition(model.colorMode == .system && model.colorMode.scheme == nil)
        for mode in ColorMode.allCases {
            model.colorMode = mode; model.persistSettings()
            let restored = AppModel(defaults: defaults)
            precondition(restored.colorMode == mode)
            precondition(restored.colorMode.scheme == mode.scheme)
        }
        defaults.set("Unknown", forKey: "colorMode")
        precondition(AppModel(defaults: defaults).colorMode == .system)
        model.colorMode = .system
        precondition(model.audioFormat == .m4a)
        for format in AudioFormat.allCases {
            model.audioFormat = format; model.persistSettings()
            precondition(AppModel(defaults: defaults).audioFormat == format)
        }
        defaults.set("Unknown", forKey: "audioFormat")
        precondition(AppModel(defaults: defaults).audioFormat == .m4a)
        model.audioFormat = .m4a
        print("PASS: System is the default; Light, Dark, and System plus M4A/MP3 audio formats persist and reload correctly.")
        let first = inspection("First"), middle = inspection("Middle"), last = inspection("Last")
        model.inspections = [first, middle, last]
        let firstBinding = Bindable(first).projectedValue.selected
        let middleBinding = Bindable(middle).projectedValue.selected
        let lastBinding = Bindable(last).projectedValue.selected

        model.dismissInspection(middle.id)
        precondition(model.inspections.map(\.id) == [first.id, last.id])
        // Removed rows can still read/write during SwiftUI teardown. They must
        // not access an array index or accidentally mutate a surviving row.
        middleBinding.wrappedValue = []
        precondition(firstBinding.wrappedValue == ["First"])
        precondition(lastBinding.wrappedValue == ["Last"])
        model.dismissInspection(first.id)
        firstBinding.wrappedValue = []
        precondition(model.inspections.map(\.id) == [last.id])
        model.dismissInspection(last.id)
        model.dismissInspection(last.id)
        precondition(model.inspections.isEmpty)
        precondition(lastBinding.wrappedValue == ["Last"])
        print("PASS: dismiss middle, first, last, and repeated dismissal; removed-row bindings remain safe.")

        // Reflexive Video/Audio toggle checks
        model.input = ""
        precondition(model.intakeControlsMode == .idle && !model.showsOutputModeToggle)
        model.input = "https://instagram.com/p/C123456/"
        precondition(model.intakeControlsMode == .instagramPost && !model.showsOutputModeToggle)
        model.mode = .audio
        precondition(model.effectivePreferences(for: URL(string: "https://instagram.com/p/C123456/")!).mode == .video)
        model.input = "https://instagram.com/reel/C123456/"
        precondition(model.intakeControlsMode == .videoCapable && model.showsOutputModeToggle)
        model.input = "https://youtube.com/watch?v=abc123"
        precondition(model.intakeControlsMode == .videoCapable && model.showsOutputModeToggle)
        model.input = "https://www.tiktok.com/@creator/photo/123"
        precondition(model.intakeControlsMode == .photoOnly && !model.showsOutputModeToggle)
        // Photo-only inspected collection hides toggle and stays eligible even if default mode is Audio Only.
        let photoURL = URL(string: "https://instagram.com/p/photoOnly/")!
        let photoItem = MediaItem(id: "img1", index: 1, kind: .image, title: "Photo", sourceURL: photoURL, hasAudio: false)
        let photoCollection = MediaCollection(sourceURL: photoURL, id: "photoOnly", title: "Photo", site: "Instagram", items: [photoItem], completenessVerified: true)
        model.input = photoURL.absoluteString
        model.inspections = [Inspection(collection: photoCollection, selected: ["img1"])]
        precondition(model.intakeControlsMode == .photoOnly && !model.showsOutputModeToggle)
        precondition(model.eligible(photoItem, in: photoCollection))
        // Inspected Instagram /p/ post containing a video reveals the Video/Audio toggle.
        let igVideoURL = URL(string: "https://instagram.com/p/hasVideo/")!
        let igVideo = inspection("Reel in Post", source: igVideoURL)
        model.input = igVideoURL.absoluteString
        model.inspections = [igVideo]
        precondition(model.intakeControlsMode == .videoCapable && model.showsOutputModeToggle)
        model.inspections = []
        model.input = ""
        model.mode = .video
        print("PASS: Reflexive Video/Audio toggle hides for idle, Instagram /p/ posts, and photo-only media, and reveals for video content.")

        // Automatic tool update banner and per-tool mapping checks
        let brewPrefix = URL(fileURLWithPath: "/opt/homebrew")
        var toolSnapshot = ToolchainSnapshot()
        toolSnapshot.tools[.brew] = ToolInfo(name: .brew, path: brewPrefix.appendingPathComponent("bin/brew"), resolvedPath: brewPrefix.appendingPathComponent("bin/brew"), version: "Homebrew 7.0.7", homebrewOwned: false, architecture: "arm64")
        toolSnapshot.tools[.ytDlp] = ToolInfo(name: .ytDlp, path: brewPrefix.appendingPathComponent("bin/yt-dlp"), resolvedPath: brewPrefix.appendingPathComponent("Cellar/yt-dlp/2026.10.26/bin/yt-dlp"), version: "2026.10.26", homebrewOwned: true, architecture: "arm64", homebrewPrefix: brewPrefix)
        toolSnapshot.tools[.ffmpeg] = ToolInfo(name: .ffmpeg, path: brewPrefix.appendingPathComponent("bin/ffmpeg"), resolvedPath: brewPrefix.appendingPathComponent("Cellar/ffmpeg/9.0.2_1/bin/ffmpeg"), version: "ffmpeg version 9.0.2", homebrewOwned: true, architecture: "arm64", homebrewPrefix: brewPrefix)
        toolSnapshot.tools[.ffprobe] = ToolInfo(name: .ffprobe, path: brewPrefix.appendingPathComponent("bin/ffprobe"), resolvedPath: brewPrefix.appendingPathComponent("Cellar/ffmpeg/9.0.2_1/bin/ffprobe"), version: "ffprobe version 9.0.2", homebrewOwned: true, architecture: "arm64", homebrewPrefix: brewPrefix)
        toolSnapshot.tools[.deno] = ToolInfo(name: .deno, path: URL(fileURLWithPath: "/custom/deno"), resolvedPath: URL(fileURLWithPath: "/custom/deno"), version: "deno 2.9.8", homebrewOwned: false, architecture: "arm64")
        model.tools = toolSnapshot
        model.availableToolUpdates = [
            ToolUpdate(formula: "yt-dlp", installedVersion: "2026.10.26", availableVersion: "2026.12.6"),
            ToolUpdate(formula: "ffmpeg", installedVersion: "9.0.2_1", availableVersion: "9.1"),
            ToolUpdate(formula: "deno", installedVersion: "2.9.8", availableVersion: "2.9.9")
        ]
        precondition(model.hasToolUpdates && model.showsToolUpdateBanner)
        precondition(model.availableUpdate(for: .ytDlp)?.availableVersion == "2026.12.6")
        precondition(model.availableUpdate(for: .ffprobe)?.formula == "ffmpeg")
        precondition(model.availableUpdate(for: .deno) == nil)
        precondition(model.toolUpdateBannerMessage.contains("yt-dlp 2026.12.6"))
        precondition(model.updateConfirmationMessage.contains("2026.10.26 → 2026.12.6"))
        model.dismissToolUpdateBanner()
        precondition(!model.showsToolUpdateBanner)
        model.availableToolUpdates = [ToolUpdate(formula: "yt-dlp", installedVersion: "2026.10.26", availableVersion: "2026.12.10")]
        precondition(model.showsToolUpdateBanner)
        model.availableToolUpdates = []
        model.dismissedUpdateSignature = nil
        model.tools = ToolchainSnapshot()
        print("PASS: Tool update banners, ffprobe→ffmpeg mapping, Homebrew-only filtering, and dismissal re-show on newer versions work correctly.")

        guard CommandLine.arguments.contains("--ui") || CommandLine.arguments.count == 1 else { return }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        model.mode = .video; model.resolutionCap = 1080; model.preset = .compatible
        let coast = preview("Coast", color: .systemTeal), music = preview("Music", color: .systemPink)
        model.inspections = [inspection("Coastal sunset", source: URL(string: "https://youtube.com/watch?v=fixture")!, thumbnail: coast)]
        let sources = ["https://youtube.com/watch?v=fixture", "https://tiktok.com/@fixture/video/1", "https://instagram.com/p/fixture/"]
        model.jobs = ["Coastal sunset", "Live session", "Weekend highlights"].enumerated().map { index, title in
            let thumbnail = index == 1 ? music : coast
            var job = JobRecord(collection: inspection(title, source: URL(string: sources[index])!, thumbnail: thumbnail).collection, preferences: model.preferences, selected: [title])
            job.stage = .completed
            job.children[0].stage = .completed; job.children[0].output = thumbnail
            let manifest: [String: Any] = ["url": thumbnail.absoluteString, "size": 12_000_000, "sha256": "offline-fixture", "imageType": "png"]
            job.children[0].manifest = try! JSONDecoder().decode(OutputManifest.self, from: JSONSerialization.data(withJSONObject: manifest))
            if index == 2 {
                job.collectionItemCount = 3
                var second = ChildRecord(id: "carousel-video", index: 2)
                second.stage = .completed; second.duration = 32; second.output = thumbnail; second.manifest = job.children[0].manifest
                job.children.append(second)
            }
            job.startedAt = Date().addingTimeInterval(-18); job.completedAt = Date(); job.elapsedSeconds = 18
            if index == 2 {
                job.stage = .waiting; job.selectionPending = true
                job.startedAt = nil; job.completedAt = nil; job.elapsedSeconds = nil
                for i in job.children.indices {
                    job.children[i].stage = .waiting; job.children[i].output = nil; job.children[i].manifest = nil; job.children[i].estimatedBytes = 12_000_000
                }
            }
            return job
        }
        var pending = JobRecord(sourceURL: URL(string: "https://youtube.com/watch?v=pending")!, preferences: model.preferences)
        pending.metadataState = .loading
        model.jobs.append(pending)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 900),
                              styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "Grab It UI Checks"
        window.contentView = NSHostingView(rootView: MainWindow(model: model).safeAreaInset(edge: .bottom) {
            Button("Open Test Settings") {
                let settings = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 630, height: 520),
                                        styleMask: [.titled, .closable], backing: .buffered, defer: false)
                settings.title = "Grab It Settings Checks"; settings.isReleasedWhenClosed = false
                settings.contentView = NSHostingView(rootView: SettingsView(model: model))
                settings.center(); settings.makeKeyAndOrderFront(nil)
            }.padding(6)
        })
        window.center(); window.makeKeyAndOrderFront(nil); app.activate()
        app.run()
    }
}
