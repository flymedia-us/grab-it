import Foundation
import Testing
@testable import DownloaderCore

@Suite struct FileNamingTests {
    @Test func unsafeCharactersAndReservedNames() {
        let name = Workspace.safeName(" .Title /\\:%*?\"<>|\u{0}\u{7}\u{202E}\u{200B} . ")
        #expect(!name.unicodeScalars.contains { CharacterSet(charactersIn: "/\\:%*?\"<>|\u{0}\u{7}\u{202E}\u{200B}").contains($0) })
        #expect(!name.hasPrefix(".")); #expect(!name.hasSuffix(".")); #expect(!name.hasSuffix(" "))
        #expect(Workspace.safeName(" .. ") == "Media")
        #expect(Workspace.safeName("nul") == "_nul")
        #expect(Workspace.safeName("COM1.txt") == "_COM1.txt")
        #expect(Workspace.safeName("CON", characterLimit: 3, byteLimit: 3) == "_CO")
    }

    @Test func unicodeAndDisplayTitles() {
        let family = "Family 👨‍👩‍👧‍👦 café"
        #expect(Workspace.safeName(family) == family)
        #expect(Workspace.displayTitle(family) == family)
        #expect(Workspace.safeName("cafe\u{301}") == "café")
        #expect(Workspace.displayTitle("  Hello\n\tworld\u{202E}.mp4\u{0}  ") == "Hello world.mp4")
        #expect(Workspace.displayTitle("\u{0}\u{202E}") == "Media")
    }

    @Test func longIdentitiesAndExtensionsStayWithinFilenameLimits() {
        let text = String(repeating: "Family 👨‍👩‍👧‍👦 雪", count: 100)
        let name = Workspace.outputFilename(title: text, sourceID: text, index: 100, extension: "mp4/../../")
        #expect(name.utf8.count <= 184)
        #expect(name.hasSuffix("]-100.mp4"))
        #expect(!name.contains("/"))
        #expect(Workspace.outputFilename(title: "Example", sourceID: "post", index: 1, extension: "").hasSuffix(".bin"))
        let single = Workspace.outputFilename(title: "Example Video", sourceID: "abc123", index: nil, extension: "mp4")
        #expect(single == "Example Video [abc123].mp4")
        let multi = Workspace.outputFilename(title: "Example Album", sourceID: "abc123", index: 1, extension: "jpg")
        #expect(multi == "Example Album [abc123]-01.jpg")
    }

    @Test func finalizerSanitizesTheActualExportName() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source"), destination = root.appendingPathComponent("exports")
        try Data("fixture".utf8).write(to: source)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let output = try await FileFinalizer().save(source, to: destination, filename: "../../Bad?name*.mp4")
        #expect(output.lastPathComponent == "Bad_name_.mp4")
        #expect(output.deletingLastPathComponent().path == destination.path)
        #expect(try Data(contentsOf: output) == Data("fixture".utf8))
    }
}
