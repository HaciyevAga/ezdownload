import AVFoundation
import Foundation
import Testing
@testable import EzDownload

/// Real downloads. Run with: EZ_LIVE=1 EZ_QJS=/path/to/qjs swift test --filter LiveTests
/// EZ_LIVE=kick runs only the links that contain "kick".
/// EZ_ENGINE can point at a folder with an installed yt-dlp, like ~/Library/Application Support/EzDownload/yt-dlp.
/// Without it each run downloads 53 MB first, which counts toward the time limit.
private let environment = ProcessInfo.processInfo.environment

private func chosen(_ links: [String]) -> [String] {
    guard let word = environment["EZ_LIVE"], word != "1" else { return links }
    return links.filter { $0.contains(word) }
}

/// One after the other, because together they slow each other down past the time limit.
@Suite(.serialized, .enabled(if: environment["EZ_LIVE"] != nil)) struct LiveTests {
    private static let engine = Task {
        let qjs = environment["EZ_QJS"].map { URL(filePath: $0) }
        if let root = environment["EZ_ENGINE"] { return Engine(root: URL(filePath: root), qjs: qjs) }
        let engine = Engine(root: try temporaryFolder(), qjs: qjs)
        try await engine.install(try await engine.latest()) { _ in }
        return engine
    }

    @Test(.timeLimit(.minutes(5)), arguments: chosen([
        "https://www.youtube.com/watch?v=jNQXAC9IVRw",
        "https://www.tiktok.com/@patroxofficial/video/6742501081818877190",
        "https://www.instagram.com/reels/Cop84x6u7CP",
        "https://x.com/TopHeroes_/status/2001950365332455490",
        "https://www.facebook.com/video.php?v=274175099429670",
        "https://clips.twitch.tv/FaintLightGullWholeWheat",
        "https://kick.com/destiny?clip=clip_01H9SKET879NE7N9RJRRDS98J3",
        "https://www.pinterest.com/pin/1084663891475263837/",
        "https://bsky.app/profile/bsky.app/post/3l3vgf77uco2g",
        "https://www.linkedin.com/posts/the-mathworks_2_what-is-mathworks-cloud-center-activity-7151241570371948544-4Gu7",
        "https://t.me/europa_press/613",
        "https://streamable.com/moo",
        "https://www.dailymotion.com/video/x5kesuj",
        "https://www.loom.com/share/c43a642f815f4378b6f80a889bb73d8d",
        "https://www.loom.com/share/43d05f362f734614a2e81b4694a3a523",
        "https://www.ted.com/talks/derek_sivers_how_to_start_a_movement",
        "https://odysee.com/@Mantega:1/First-day-LBRY:1",
        "https://www.bilibili.com/video/BV1bK411W797",
        // Share links
        "https://www.facebook.com/share/r/1Y37zYXLwJ/",
        "https://pin.it/1IDcxxi",
    ]))
    func savesVideoWithSound(text: String) async throws {
        guard case .video(let link) = findLink(in: text) else { fatalError() }
        let engine = try await Self.engine.value, folder = try temporaryFolder()
        let files = try await engine.download(link, options: Options(quality: 144), into: folder) { _ in }
        var result = try #require(files.first { $0.hasVideo }?.url)
        if let sound = files.first(where: { !$0.hasVideo })?.url {
            let joined = folder.appending(path: "joined.mp4")
            try await join(video: result, sound: sound, to: joined)
            result = joined
        }
        let asset = AVURLAsset(url: try await convert(result, to: .mp4, lame: lame).url)
        #expect(try await asset.load(.isPlayable))
        #expect(try await asset.loadTracks(withMediaType: .video).count == 1)
        #expect(try await asset.loadTracks(withMediaType: .audio).count == 1)
    }

    @Test(.timeLimit(.minutes(5)), .enabled(if: hasLame), arguments: chosen([
        "https://soundcloud.com/ethmusic/lostin-powers-she-so-heavy",
        "https://youtube-dl.bandcamp.com/track/youtube-dl-test-song",
        "https://www.mixcloud.com/dholbach/cryptkeeper/",
        "https://podcasts.apple.com/us/podcast/urbana-podcast-724-by-david-penn/id1531349107?i=1000748574256",
    ]))
    func savesSoundFromSoundSites(text: String) async throws {
        guard case .video(let link) = findLink(in: text) else { fatalError() }
        let files = try await Self.engine.value.download(link, options: Options(format: .mp3), into: try temporaryFolder()) { _ in }
        let result = try await convert(try #require(files.first?.url), to: .mp3, lame: lame)
        #expect(result.url.pathExtension == "mp3")
        #expect(try await AVURLAsset(url: result.url).load(.duration).seconds > 5)
    }

    @Test(.timeLimit(.minutes(5)), .enabled(if: hasLame && environment["EZ_LIVE"] == "1"), arguments: [
        ("https://www.youtube.com/watch?v=jNQXAC9IVRw", Format.mp3, 19.0),
        ("https://www.youtube.com/watch?v=jNQXAC9IVRw", .gif, 15),
        ("https://www.tiktok.com/@patroxofficial/video/6742501081818877190", .mp3, 27.4),
        ("https://www.instagram.com/reels/Cop84x6u7CP", .m4a, 19.0),
        ("https://x.com/TopHeroes_/status/2001950365332455490", .wav, 30.3),
    ])
    func savesOtherFormats(text: String, format: Format, seconds: Double) async throws {
        guard case .video(let link) = findLink(in: text) else { fatalError() }
        let files = try await Self.engine.value.download(link, options: Options(format: format), into: try temporaryFolder()) { _ in }
        #expect(files.count == 1)
        let source = try #require(files.first?.url), result = try await convert(source, to: format, lame: lame)
        #expect(result.url.pathExtension == format.rawValue)
        if format.isSound {
            #expect(abs(try await AVURLAsset(url: result.url).load(.duration).seconds - seconds) < 0.2)
        }
    }
}
