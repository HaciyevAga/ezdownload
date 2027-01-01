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
        ("https://www.facebook.com/reel/1195289147628387", .facebook),
        ("https://www.facebook.com/watch/?v=974159357849080&ref=sharing", .facebook),
        ("https://m.facebook.com/video.php?v=274175099429670", .facebook),
        ("https://www.facebook.com/radiokicksfm/videos/3676516585958356/", .facebook),
        ("https://www.facebook.com/a/videos/some-title/3676516585958356/", .facebook),
        ("https://www.facebook.com/maxlayn/posts/10153807558977570", .facebook),
        ("https://www.facebook.com/groups/1/posts/2/", .facebook),
        ("https://m.facebook.com/story.php?story_fbid=1&id=2", .facebook),
        ("https://clips.twitch.tv/FaintLightGullWholeWheat", .twitch),
        ("https://www.twitch.tv/sergeynixon/clip/StormyThankfulSproutFutureMan", .twitch),
        ("https://kick.com/mxddy?clip=clip_01GYXVB5Y8PWAPWCWMSBCFB05X", .kick),
        ("https://kick.com/mxddy/clips/clip_01GYXVB5Y8PWAPWCWMSBCFB05X", .kick),
        ("https://www.pinterest.com/pin/664281013778109217/", .pinterest),
        ("https://ru.pinterest.com/pin/664281013778109217/sent/?sender=1", .pinterest),
        ("https://www.pinterest.co.uk/pin/664281013778109217/", .pinterest),
        ("https://pinterest.fr/pin/664281013778109217/", .pinterest),
        ("https://bsky.app/profile/bsky.app/post/3l3vgf77uco2g", .bluesky),
        ("https://www.linkedin.com/posts/the-mathworks_2_what-activity-7151241570371948544-4Gu7?utm_source=share", .linkedin),
        ("https://www.linkedin.com/feed/update/urn:li:activity:7016901149999955968/", .linkedin),
        ("https://www.reddit.com/r/videos/comments/6rrwyj/that_small_heart_attack/", .reddit),
        ("https://old.reddit.com/r/videos/comments/6rrwyj/", .reddit),
        ("https://www.reddit.com/comments/124pp33", .reddit),
        ("https://streamable.com/moo", .streamable),
        ("https://streamable.com/e/dnd1", .streamable),
        ("https://imgur.com/A61SaA1", .imgur),
        ("https://i.imgur.com/crGpqCV.mp4", .imgur),
        ("https://imgur.com/gallery/A61SaA1", .imgur),
        ("https://t.me/europa_press/613", .telegram),
        ("https://www.dailymotion.com/video/x5kesuj", .dailymotion),
        ("https://dai.ly/x5kesuj", .dailymotion),
        ("https://www.loom.com/share/43d05f362f734614a2e81b4694a3a523?sid=1", .loom),
        ("https://www.ted.com/talks/candace_parker_how_to_break_down_barriers_and_not_accept_limits", .ted),
        ("https://odysee.com/@gardeningincanada:b/plants-i-will-never-grow-again.-the:e", .odysee),
        ("https://www.bilibili.com/video/BV13x41117TL", .bilibili),
        ("https://soundcloud.com/ethmusic/lostin-powers-she-so-heavy?si=x", .soundcloud),
        ("https://soundcloud.com/jaimemf/youtube-dl-test-video-a-y-baw/s-8Pjrp", .soundcloud),
        ("https://benprunty.bandcamp.com/track/lanius-battle", .bandcamp),
        ("https://www.mixcloud.com/dholbach/cryptkeeper/", .mixcloud),
        ("https://podcasts.apple.com/us/podcast/a-title/id1135137367?i=1000482637777", .applePodcasts),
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
        ("https://www.facebook.com/radiokicksfm", .facebook),
        ("https://www.facebook.com/watch/", .facebook),
        ("https://www.twitch.tv/riotgames", .twitch),
        ("https://www.twitch.tv/videos/6528877", .twitch),
        ("https://kick.com/xqc", .kick),
        ("https://www.pinterest.com/mashal0407/cool-diys/", .pinterest),
        ("https://bsky.app/profile/bsky.app", .bluesky),
        ("https://www.linkedin.com/in/name/", .linkedin),
        ("https://www.reddit.com/r/videos/", .reddit),
        ("https://t.me/europa_press", .telegram),
        ("https://www.ted.com/playlists/171/the_most_popular_talks_of_all", .ted),
        ("https://odysee.com/@gardeningincanada:b", .odysee),
        ("https://soundcloud.com/ethmusic", .soundcloud),
        ("https://soundcloud.com/ethmusic/sets/some-list", .soundcloud),
        ("https://soundcloud.com/ethmusic/tracks", .soundcloud),
        ("https://blazo.bandcamp.com/album/jazz-format-mixtape-vol-1", .bandcamp),
        ("https://www.mixcloud.com/dholbach/uploads/", .mixcloud),
        ("https://podcasts.apple.com/us/podcast/a-title/id1135137367", .applePodcasts),
    ])
    func explainsPagesThatAreNotOneVideo(text: String, site: Site) {
        #expect(findLink(in: text) == .notAVideo(site))
    }

    @Test(arguments: [
        "", "hello", "https://youtube.com.evil.com/watch?v=a",
        "https://evil.com/?u=https://x.com/a/status/1",
        "https://user@evil.com/x.com/a/status/1", "file:///etc/passwd",
        "https://pinterest.evil.com/pin/1", "https://pinterest.com.evil.com/pin/1", "https://evilpinterest.com/pin/1",
        "https://bandcamp.com.evil.com/track/a", "https://evilbandcamp.com/track/a", "https://a.b.bandcamp.com/track/a",
    ])
    func ignoresEverythingElse(text: String) {
        #expect(findLink(in: text) == .none)
    }

    /// Apps copy these instead of the post's own address, and yt-dlp does not know them.
    @Test(arguments: [
        ("https://fb.watch/B4Qtd0WLlk/", Site.facebook),
        ("https://www.facebook.com/share/r/15B1URzika/", .facebook),
        ("https://www.facebook.com/share/v/1FpGMmEqgE/", .facebook),
        ("https://www.facebook.com/share/18ZcXapHos/", .facebook),
        ("https://pin.it/1IDcxxi", .pinterest),
        ("https://www.reddit.com/r/videos/s/abcdefghij", .reddit),
        ("https://redd.it/6rrwyj", .reddit),
        ("https://on.soundcloud.com/abcdef", .soundcloud),
        ("https://b23.tv/BV13x41117TL", .bilibili),
    ])
    func knowsShareLinks(text: String, site: Site) {
        #expect(findLink(in: text) == .video(VideoLink(url: URL(string: text)!, site: site, isShare: true)))
    }

    @Test func aShareLinkLeadsToItsPost() throws {
        let share = VideoLink(url: URL(string: "https://fb.watch/abc/")!, site: .facebook, isShare: true)
        let post = try share.post(at: URL(string: "https://www.facebook.com/reel/1?rdid=x")!)
        #expect(post == VideoLink(url: URL(string: "https://www.facebook.com/reel/1?rdid=x")!, site: .facebook))
    }

    /// The address comes from the network, so it gets the same check as a pasted link, and must stay on the site.
    @Test(arguments: [
        "https://evil.com/reel/1", "https://x.com/a/status/1", "https://www.facebook.com/watch/",
        "https://www.facebook.com/login/?next=x", "https://fb.watch/abc/", "file:///etc/passwd",
    ])
    func aShareLinkLeadingElsewhereIsAnError(target: String) {
        let share = VideoLink(url: URL(string: "https://fb.watch/abc/")!, site: .facebook, isShare: true)
        #expect(throws: DownloadError.badShareLink) { try share.post(at: URL(string: target)!) }
    }
}
