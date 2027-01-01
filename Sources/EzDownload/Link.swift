import Foundation

enum Site: String, Sendable {
    case youtube = "YouTube", tiktok = "TikTok", instagram = "Instagram", twitter = "Twitter"
    case facebook = "Facebook", reddit = "Reddit", pinterest = "Pinterest", bluesky = "Bluesky", linkedin = "LinkedIn", telegram = "Telegram"
    case twitch = "Twitch", kick = "Kick", dailymotion = "Dailymotion", bilibili = "Bilibili", odysee = "Odysee"
    case streamable = "Streamable", imgur = "Imgur", loom = "Loom", ted = "TED"
    case soundcloud = "SoundCloud", bandcamp = "Bandcamp", mixcloud = "Mixcloud", applePodcasts = "Apple Podcasts"

    /// These keep picture and sound apart, so both are downloaded and joined here.
    var isSplit: Bool { self == .youtube || self == .reddit || self == .bilibili }
    var isSoundOnly: Bool { [.soundcloud, .bandcamp, .mixcloud, .applePodcasts].contains(self) }
}

struct VideoLink: Equatable, Sendable {
    let url: URL
    let site: Site
    /// A short link, as apps copy them. It only leads to the post, and yt-dlp does not know it.
    var isShare = false

    /// The post behind a share link, given the address the link led to.
    func post(at address: URL) throws -> VideoLink {
        guard let (link, isPost) = check(address), isPost, link.site == site, !link.isShare else { throw DownloadError.badShareLink }
        return link
    }
}

enum LinkResult: Equatable {
    case video(VideoLink)
    case notAVideo(Site)
    case none
}

/// Finds the first link to a single post on a supported site, always as https.
func findLink(in text: String) -> LinkResult {
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return .none }
    var fallback = LinkResult.none
    for match in detector.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
        guard let found = match.url, let (link, isPost) = check(found) else { continue }
        if isPost { return .video(link) }
        if fallback == .none { fallback = .notAVideo(link.site) }
    }
    return fallback
}

private func check(_ found: URL) -> (VideoLink, isPost: Bool)? {
    guard var parts = URLComponents(url: found, resolvingAgainstBaseURL: false),
          parts.scheme == "https" || parts.scheme == "http",
          parts.user == nil, parts.password == nil, parts.port == nil,
          let host = parts.host?.lowercased() else { return nil }
    let path = parts.path.split(separator: "/").map(String.init)
    func query(_ name: String) -> Bool { parts.queryItems?.contains { $0.name == name && $0.value?.isEmpty == false } ?? false }
    let site: Site
    let isPost: Bool
    var isShare = false

    // Hosts are matched whole, so look-alikes such as youtube.com.evil.com never pass.
    switch host {
    case "youtu.be":
        (site, isPost) = (.youtube, path.count == 1)
    case "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com":
        (site, isPost) = (.youtube, path == ["watch"] ? query("v") : path.count == 2 && ["shorts", "live", "embed"].contains(path[0]))
    case "vm.tiktok.com", "vt.tiktok.com":
        (site, isPost) = (.tiktok, path.count == 1)
    case "tiktok.com", "www.tiktok.com", "m.tiktok.com":
        (site, isPost) = (.tiktok, path.count == 2 && path[0] == "t" || path.count == 3 && path[1] == "video")
    case "instagram.com", "www.instagram.com":
        // Both /reel/ID and /username/reel/ID are in use.
        let kind = path.dropLast().last ?? ""
        (site, isPost) = (.instagram, (2...3).contains(path.count) && ["p", "reel", "reels", "tv"].contains(kind))
    case "x.com", "www.x.com", "mobile.x.com", "twitter.com", "www.twitter.com", "mobile.twitter.com":
        (site, isPost) = (.twitter, path.count >= 3 && path.dropFirst().contains("status"))
    case "facebook.com", "www.facebook.com", "m.facebook.com", "web.facebook.com":
        isShare = path.count >= 2 && path[0] == "share"
        (site, isPost) = (.facebook, isShare || path.count >= 2 && path[0] == "reel"
            || path.count >= 3 && (path[1] == "videos" || path[1] == "posts")
            || path.count >= 4 && path[0] == "groups" && (path[2] == "posts" || path[2] == "permalink")
            || (path == ["watch"] || path == ["video.php"]) && query("v")
            || (path == ["story.php"] || path == ["permalink.php"]) && query("story_fbid"))
    case "fb.watch":
        (site, isPost, isShare) = (.facebook, path.count == 1, true)
    case "reddit.com", "www.reddit.com", "old.reddit.com", "new.reddit.com", "m.reddit.com":
        isShare = path.count == 4 && path[2] == "s"
        (site, isPost) = (.reddit, isShare || path.dropLast().contains("comments"))
    case "redd.it":
        (site, isPost, isShare) = (.reddit, path.count == 1, true)
    // Pinterest has an address for each country: ru.pinterest.com, pinterest.fr, pinterest.co.uk.
    case _ where host.wholeMatch(of: /([a-z]{2,3}\.)?pinterest\.(com|(com?\.)?[a-z]{2})/) != nil:
        (site, isPost) = (.pinterest, path.count >= 2 && path[0] == "pin")
    case "pin.it":
        (site, isPost, isShare) = (.pinterest, path.count == 1, true)
    case "bsky.app":
        (site, isPost) = (.bluesky, path.count == 4 && path[2] == "post")
    case "linkedin.com", "www.linkedin.com":
        (site, isPost) = (.linkedin, path.count == 2 && path[0] == "posts" || path.count == 3 && path[2].hasPrefix("urn:li:activity:"))
    case "t.me":
        (site, isPost) = (.telegram, path.count == 2 && Int(path[1]) != nil)
    case "clips.twitch.tv":
        (site, isPost) = (.twitch, path.count == 1)
    case "twitch.tv", "www.twitch.tv", "m.twitch.tv":
        (site, isPost) = (.twitch, path.count >= 2 && path.dropLast().last == "clip")
    case "kick.com", "www.kick.com":
        (site, isPost) = (.kick, path.count == 1 && query("clip") || path.count == 3 && path[1] == "clips")
    case "dailymotion.com", "www.dailymotion.com":
        (site, isPost) = (.dailymotion, path.count == 2 && path[0] == "video")
    case "dai.ly":
        (site, isPost) = (.dailymotion, path.count == 1)
    case "www.bilibili.com":
        (site, isPost) = (.bilibili, path.count == 2 && path[0] == "video")
    case "b23.tv":
        (site, isPost, isShare) = (.bilibili, path.count == 1, true)
    case "odysee.com":
        (site, isPost) = (.odysee, (1...2).contains(path.count) && path.last?.hasPrefix("@") == false && path[0].first != "$")
    case "streamable.com":
        (site, isPost) = (.streamable, path.count == 1 || path.count >= 2 && ["e", "s"].contains(path[0]))
    case "imgur.com", "i.imgur.com":
        (site, isPost) = (.imgur, path.count == 1 || path.count == 2 && ["a", "gallery"].contains(path[0]) || path.count == 3 && path[0] == "t")
    case "loom.com", "www.loom.com":
        (site, isPost) = (.loom, path.count == 2 && ["share", "embed"].contains(path[0]))
    case "www.ted.com":
        (site, isPost) = (.ted, path.count == 2 && path[0] == "talks")
    case "soundcloud.com", "www.soundcloud.com", "m.soundcloud.com":
        let lists = ["sets", "tracks", "albums", "popular-tracks", "reposts", "likes", "spotlight", "comments"]
        (site, isPost) = (.soundcloud, (2...3).contains(path.count) && !lists.contains(path[1]))
    case "on.soundcloud.com":
        (site, isPost, isShare) = (.soundcloud, path.count == 1, true)
    case _ where host.wholeMatch(of: /[a-z0-9-]+\.bandcamp\.com/) != nil:
        (site, isPost) = (.bandcamp, path.count == 2 && path[0] == "track")
    case "mixcloud.com", "www.mixcloud.com", "m.mixcloud.com":
        (site, isPost) = (.mixcloud, path.count == 2 && !["stream", "uploads", "favorites", "listens", "playlists"].contains(path[1]))
    case "podcasts.apple.com":
        (site, isPost) = (.applePodcasts, query("i"))
    default:
        return nil
    }
    parts.scheme = "https"
    guard let url = parts.url else { return nil }
    return (VideoLink(url: url, site: site, isShare: isShare && isPost), isPost)
}
