import Foundation
import Testing
@testable import EzDownload

@Suite struct LinkTests {
    @Test(arguments: [
        ("https://www.youtube.com/watch?v=jNQXAC9IVRw&list=PL1", Site.youtube),
        ("https://youtu.be/jNQXAC9IVRw?si=x", .youtube),
        ("https://youtube.com/shorts/abc", .youtube),
        ("https://m.youtube.com/watch?v=a", .youtube),
        ("https://www.tiktok.com/@a.b/video/123?x=1", .tiktok),
        ("https://vm.tiktok.com/ZM1/", .tiktok),
        ("https://vt.tiktok.com/ZS1/", .tiktok),
        ("https://www.tiktok.com/t/ZT1/", .tiktok),
        ("https://www.instagram.com/reel/Cop84x6u7CP/?igsh=x", .instagram),
        ("https://instagram.com/p/abc", .instagram),
        ("https://www.instagram.com/user/reel/abc/", .instagram),
        ("https://x.com/a/status/1?s=20", .twitter),
        ("https://twitter.com/a/status/1", .twitter),
        ("https://x.com/i/status/1", .twitter),
    ])
    func acceptsPostLinks(text: String, site: Site) {
        #expect(findLink(in: text) == .video(VideoLink(url: URL(string: text)!, site: site)))
    }

    @Test(arguments: [
        ("look at this https://x.com/a/status/1 lol", "https://x.com/a/status/1"),
        ("tiktok.com/@a/video/1", "https://tiktok.com/@a/video/1"),
        ("http://x.com/a/status/1", "https://x.com/a/status/1"),
        ("https://example.com and https://youtu.be/abc", "https://youtu.be/abc"),
        ("https://x.com/name then https://x.com/name/status/2", "https://x.com/name/status/2"),
    ])
    func findsTheLinkAndUsesHTTPS(text: String, expected: String) {
        guard case .video(let link) = findLink(in: text) else {
            Issue.record("no link found in \(text)")
            return
        }
        #expect(link.url.absoluteString == expected)
    }

    @Test(arguments: [
        ("https://www.youtube.com/playlist?list=PL1", Site.youtube),
        ("https://www.youtube.com/@name", .youtube),
        ("https://www.tiktok.com/@name", .tiktok),
        ("https://www.instagram.com/name/", .instagram),
        ("https://x.com/name", .twitter),
    ])
    func explainsPagesThatAreNotOneVideo(text: String, site: Site) {
        #expect(findLink(in: text) == .notAVideo(site))
    }

    @Test(arguments: [
        "", "hello", "https://youtube.com.evil.com/watch?v=a",
        "https://evil.com/?u=https://x.com/a/status/1",
        "https://user@evil.com/x.com/a/status/1", "file:///etc/passwd",
    ])
    func ignoresEverythingElse(text: String) {
        #expect(findLink(in: text) == .none)
    }
}
