import Foundation
import Testing
@testable import DownloaderCore

@Suite struct SourcePlatformTests {
    @Test func domainsAndShortLinks() {
        let cases: [(String, SourcePlatform)] = [
            ("https://youtu.be/example", .youtube), ("https://m.youtube.com/watch?v=example", .youtube),
            ("https://vm.tiktok.com/example", .tiktok), ("https://www.instagram.com/p/example", .instagram),
            ("https://twitter.com/example/status/1", .x), ("https://fb.watch/example", .facebook),
            ("https://player.vimeo.com/video/1", .vimeo), ("https://clips.twitch.tv/example", .twitch),
            ("https://redd.it/example", .reddit), ("https://youtube.com.example.invalid/video", .web)
        ]
        for (text, expected) in cases { #expect(SourcePlatform.identify(URL(string: text)!) == expected) }
        #expect(SourcePlatform.identify(URL(string: "https://example.invalid/video")!, site: "Youtube") == .youtube)
        #expect(SourcePlatform.identify(URL(string: "https://example.invalid/video")!, site: "ABC News") == .web)
    }
}
