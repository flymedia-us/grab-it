import Foundation
import Testing
@testable import DownloaderCore

@Suite struct StorageEstimateTests {
    let url = URL(string: "https://example.invalid/media")!

    @Test func usesSelectedFormatsAndAudioSize() throws {
        let data = Data("""
        {"id":"media","title":"Example","duration":60,"formats":[
          {"format_id":"720","width":1280,"height":720,"vcodec":"h264","acodec":"none","filesize":10000000},
          {"format_id":"1080","width":1920,"height":1080,"vcodec":"h264","acodec":"none","filesize_approx":20000000},
          {"format_id":"audio","vcodec":"none","acodec":"aac","tbr":128}
        ]}
        """.utf8)
        let item = try #require(YtDlpAdapter.normalize(data, source: url).items.first)
        #expect(StorageEstimate.bytes(for: item, preferences: prefs(720)) == 10_960_000)
        #expect(StorageEstimate.bytes(for: item, preferences: prefs(1080)) == 20_960_000)
        #expect(StorageEstimate.bytes(for: item, preferences: prefs(mode: .audio)) == 960_000)
    }

    @Test func fallbackAndSelectedCollectionSize() {
        let image = MediaItem(id: "image", index: 1, kind: .image, title: "Photo", sourceURL: url)
        let video = MediaItem(id: "video", index: 2, kind: .video, title: "Video", sourceURL: url, duration: 60)
        #expect(StorageEstimate.bytes(for: image, preferences: prefs()) == 5_000_000)
        #expect(StorageEstimate.bytes(for: video, preferences: prefs(720)) == 22_500_000)
        let collection = MediaCollection(sourceURL: url, id: "post", title: "Post", site: "Fixture", items: [image, video], completenessVerified: true)
        let job = JobRecord(collection: collection, preferences: prefs(720), selected: ["video"])
        #expect(job.estimatedBytes == 22_500_000)
        #expect(job.savedBytes == 0)
    }

    @Test func legacyQueueRecordsStillDecode() throws {
        let item = MediaItem(id: "video", index: 1, kind: .video, title: "Video", sourceURL: url)
        let collection = MediaCollection(sourceURL: url, id: "post", title: "Post", site: "Fixture", items: [item], completenessVerified: true)
        let job = JobRecord(collection: collection, preferences: prefs(), selected: ["video"])
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(job)) as? [String: Any])
        json.removeValue(forKey: "selectionPending")
        for key in ["site", "thumbnail", "mediaKind", "startedAt", "completedAt", "elapsedSeconds"] { json.removeValue(forKey: key) }
        var children = try #require(json["children"] as? [[String: Any]])
        children[0].removeValue(forKey: "estimatedBytes")
        json["children"] = children
        let decoded = try JSONDecoder().decode(JobRecord.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.selectionPending == nil)
        #expect(decoded.estimatedBytes == nil)
        #expect(decoded.children[0].id == "video")
        #expect(decoded.thumbnail == nil)
        #expect(decoded.completedAt == nil)
        #expect(decoded.elapsedSeconds == nil)
    }
}
