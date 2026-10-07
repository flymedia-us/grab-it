import Foundation
import Testing
@testable import DownloaderCore

@Suite struct PublicAdapterTests {
    @Test func wholeThingCanonicalization() throws {
        #expect(try SourceURL.validated("https://www.instagram.com/p/fixture/?img_index=7&igsh=tracking#slide").absoluteString == "https://www.instagram.com/p/fixture/")
        #expect(try SourceURL.validated("https://x.com/fixture/status/123?s=20").query == nil)
        #expect(try SourceURL.validated("https://www.tiktok.com/@fixture/video/123?_t=tracking").query == nil)
        #expect(try SourceURL.validated("https://www.youtube.com/watch?v=fixture&list=other&index=3&t=70&si=tracking").query == "v=fixture")
        #expect(try SourceURL.validated("https://abcnews.com/US/example/story?id=12345&utm_source=tracking").query == "id=12345")
        #expect(try SourceURL.validated("https://cdn.example.invalid/image.jpg?signature=needed&expires=123").query == "signature=needed&expires=123")
    }
    @Test func publicMixedAlbumAndNoPosterSubstitution() throws {
        let images: [[String: Any]] = [["url": "https://cdn.example.invalid/original.jpg"], ["url": "https://cdn.example.invalid/preview.jpg"]]
        let photo: [String: Any] = ["pk": "101", "code": "photo", "media_type": 1, "image_versions2": ["candidates": images]]
        let video: [String: Any] = ["pk": "102", "code": "video", "media_type": 2, "has_audio": true, "image_versions2": ["candidates": images]]
        let product: [String: Any] = ["pk": "100", "code": "fixture", "media_type": 8, "carousel_media": [photo, video], "caption": ["text": "Synthetic public album"]]
        let videoEntry: [String: Any] = ["id": "video", "formats": [["format_id": "v", "width": 1080, "height": 1350, "vcodec": "vp9", "acodec": "none"], ["format_id": "a", "vcodec": "none", "acodec": "aac"]]]
        let photoEntry: [String: Any] = ["id": "photo", "formats": []]
        let metadata: [String: Any] = ["id": "fixture", "entries": [photoEntry, videoEntry]]
        let source = URL(string: "https://www.instagram.com/p/fixture/?img_index=2")!
        let bytes = try JSONSerialization.data(withJSONObject: product)
        let collection = try InstagramPublicAdapter.normalize(product: bytes, engineMetadata: JSONSerialization.data(withJSONObject: metadata), source: source)
        #expect(collection.items.map(\.kind) == [.image, .video]); #expect(collection.items.map(\.index) == [1, 2])
        #expect(collection.items[0].sourceURL.lastPathComponent == "original.jpg")
        #expect(collection.items[1].hasAudio == true); #expect(collection.completenessVerified)
        #expect(collection.sourceURL.query == nil)
        var unavailable = metadata; unavailable["entries"] = [photoEntry, ["id": "video", "formats": [], "thumbnail": "https://cdn.example.invalid/poster.jpg"]]
        #expect(throws: AppFailure.self) { try InstagramPublicAdapter.normalize(product: bytes, engineMetadata: JSONSerialization.data(withJSONObject: unavailable), source: source) }
        var incomplete = metadata; incomplete["entries"] = [photoEntry]
        #expect(throws: AppFailure.self) { try InstagramPublicAdapter.normalize(product: bytes, engineMetadata: JSONSerialization.data(withJSONObject: incomplete), source: source) }
        let declined: [[Any]] = [[-1, ["error": "AbortExtraction", "message": "Public login redirect"]], [2, ["post_id": "100", "count": 1]], [3, "https://cdn.example.invalid/photo.jpg", ["post_id": "100", "num": 1, "count": 1, "extension": "jpg"]]]
        #expect(throws: AppFailure.self) { try GalleryDlAdapter.normalize(JSONSerialization.data(withJSONObject: declined), source: source) }
    }
    @Test func declaredNewsMainVideoOnly() throws {
        let root: [String: Any] = ["page": ["content": ["story": ["story": ["featuredVideo": ["id": "12345"], "relatedVideos": [["id": "999"]], "description": "Braces } and escaped quotes \" are data."]]]]]
        let text = "<script>window['__abcnews__']=\(String(decoding: try JSONSerialization.data(withJSONObject: root), as: UTF8.self)); window.unrelated = {}; </script>"
        #expect(try NewsPageAdapter.featuredVideo(Data(text.utf8)).absoluteString == "https://abcnews.go.com/video/embed?id=12345")
        let noMain = "window['__abcnews__']={\"page\":{\"content\":{\"story\":{\"story\":{\"relatedVideos\":[{\"id\":\"999\"}]}}}}};"
        #expect(throws: AppFailure.self) { try NewsPageAdapter.featuredVideo(Data(noMain.utf8)) }
        let entry: [String: Any] = ["id": "main", "formats": [["format_id": "video", "vcodec": "h264", "acodec": "aac"]]]
        let playlist: [String: Any] = ["id": "article", "entries": [entry, ["id": "unrelated", "formats": []]]]
        let collection = try YtDlpAdapter.normalize(JSONSerialization.data(withJSONObject: playlist), source: URL(string: "https://news.example.invalid/article")!)
        #expect(collection.items.map(\.id) == ["main"])
    }
    @Test func audioWithUnknownCodecIsStillAudio() throws {
        let item = MediaItem(id: "video", index: 1, kind: .video, title: "Synthetic X video", sourceURL: URL(string: "https://x.com/fixture/status/1")!, variants: [.init(id: "audio", videoCodec: "none", bitrate: 128), .init(id: "video", width: 1920, height: 1080, videoCodec: "avc1", audioCodec: "none")], hasAudio: true)
        #expect(try SourcePlanner.choose(item, preferences: prefs()).selector == "video+audio")
        #expect(try SourcePlanner.choose(item, preferences: prefs(mode: .audio)).selector == "audio")
        let ranked = MediaItem(id: "ranked", index: 1, kind: .video, title: "Synthetic audio ranking", sourceURL: item.sourceURL, variants: [.init(id: "hls-low", videoCodec: "none"), .init(id: "aac", videoCodec: "none", audioCodec: "aac", bitrate: 129, preference: -1), .init(id: "opus", videoCodec: "none", audioCodec: "opus", bitrate: 97, preference: -1), .init(id: "video", width: 1920, height: 1080, videoCodec: "vp9", audioCodec: "none")], hasAudio: true)
        #expect(try SourcePlanner.choose(ranked, preferences: prefs(mode: .audio)).selector == "opus")
        #expect(try SourcePlanner.choose(ranked, preferences: prefs()).selector == "video+opus")
    }
    @Test func longUnicodeAlbumNamesPreserveOrderAndIdentity() async throws {
        let root = try tempDirectory(); defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source.bin"); try Data([1, 2, 3]).write(to: source)
        let title = String(repeating: "雪🌟", count: 200)
        let firstName = Workspace.outputFilename(title: title, sourceID: "post-identity", index: 1, extension: "jpeg")
        let secondName = Workspace.outputFilename(title: title, sourceID: "post-identity", index: 2, extension: "jpeg")
        let first = try await FileFinalizer().save(source, to: root, filename: firstName)
        let second = try await FileFinalizer().save(source, to: root, filename: secondName)
        #expect(first.lastPathComponent == firstName); #expect(second.lastPathComponent == secondName)
        #expect(firstName.hasSuffix("[post-identity]-01.jpeg")); #expect(secondName.hasSuffix("[post-identity]-02.jpeg"))
        #expect(firstName.utf8.count < 255)
    }
}
