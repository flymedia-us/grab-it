import Foundation
import Testing
@testable import DownloaderCore

@Suite struct MediaPresentationTests {
    let url = URL(string: "https://instagram.com/p/fixture/")!
    func collection() -> MediaCollection {
        let items = [
            MediaItem(id: "photo", index: 1, kind: .image, title: "Photo", sourceURL: url),
            MediaItem(id: "video", index: 2, kind: .video, title: "Video", sourceURL: url, duration: 60),
            MediaItem(id: "audio", index: 3, kind: .audio, title: "Audio", sourceURL: url, duration: 30)
        ]
        return MediaCollection(sourceURL: url, id: "post", title: "Post", site: "Instagram", items: items, completenessVerified: true)
    }
    @Test func carouselIdentityIsIndependentOfTheSelectedCount() {
        let job = JobRecord(collection: collection(), preferences: prefs(), selected: ["video"])
        #expect(job.children.count == 1)
        #expect(job.isAlbum)
        #expect(job.contentType == "Carousel")
        #expect(job.mediaDuration == 60)
    }
    @Test func lengthsExcludePhotosAndPreferMeasuredOutputs() {
        var job = JobRecord(collection: collection(), preferences: prefs(), selected: ["photo", "video", "audio"])
        #expect(job.mediaDuration == 90)
        job.children[1].manifest = OutputManifest(url: url, size: 1, sha256: "fixture", properties: ProbeResult(streams: [], duration: 61, size: 1, container: "mp4"), imageType: nil)
        #expect(job.mediaDuration == 91)
        #expect(job.children[0].duration == nil)
    }
    @Test func legacyRecordsAndInvalidDurations() throws {
        let job = JobRecord(collection: collection(), preferences: prefs(), selected: ["photo", "video"])
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(job)) as? [String: Any])
        json.removeValue(forKey: "collectionItemCount")
        json.removeValue(forKey: "metadataState")
        var children = try #require(json["children"] as? [[String: Any]])
        for index in children.indices { children[index].removeValue(forKey: "duration") }
        json["children"] = children
        var legacy = try JSONDecoder().decode(JobRecord.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(legacy.contentType == "Carousel")
        #expect(legacy.mediaDuration == nil)
        legacy.children[0].duration = .infinity; legacy.children[1].duration = -1
        #expect(legacy.mediaDuration == nil)
    }
}
