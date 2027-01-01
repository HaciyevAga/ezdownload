import Foundation

enum Site: String, Sendable {
    case youtube = "YouTube", tiktok = "TikTok", instagram = "Instagram", twitter = "Twitter"
}

struct VideoLink: Equatable, Sendable {
    let url: URL
    let site: Site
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
    let site: Site
    let isPost: Bool

    // Hosts are matched whole, so look-alikes such as youtube.com.evil.com never pass.
    switch host {
    case "youtu.be":
        (site, isPost) = (.youtube, path.count == 1)
    case "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com":
        let hasID = parts.queryItems?.contains { $0.name == "v" && $0.value?.isEmpty == false } ?? false
        (site, isPost) = (.youtube, path == ["watch"] ? hasID : path.count == 2 && ["shorts", "live", "embed"].contains(path[0]))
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
    default:
        return nil
    }
    parts.scheme = "https"
    guard let url = parts.url else { return nil }
    return (VideoLink(url: url, site: site), isPost)
}
