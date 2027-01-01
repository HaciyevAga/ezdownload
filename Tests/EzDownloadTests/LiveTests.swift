import AVFoundation
import Foundation
import Testing
@testable import EzDownload

/// Real downloads. Run with: EZ_LIVE=1 EZ_QJS=/path/to/qjs swift test --filter LiveTests
/// EZ_ENGINE can point at a folder with an installed yt-dlp, like ~/Library/Application Support/EzDownload/yt-dlp.
/// Without it each run downloads 53 MB first, which counts toward the time limit.
private let environment = ProcessInfo.processInfo.environment

@Suite(.enabled(if: environment["EZ_LIVE"] == "1")) struct LiveTests {
    private static let engine = Task {
        let qjs = environment["EZ_QJS"].map { URL(filePath: $0) }
        if let root = environment["EZ_ENGINE"] { return Engine(root: URL(filePath: root), qjs: qjs) }
        let engine = Engine(root: try temporaryFolder(), qjs: qjs)
        try await engine.install(try await engine.latest()) { _ in }
        return engine
    }

    @Test(.timeLimit(.minutes(5)), arguments: [
        "https://www.youtube.com/watch?v=jNQXAC9IVRw",
        "https://www.tiktok.com/@patroxofficial/video/6742501081818877190",
        "https://www.instagram.com/reels/Cop84x6u7CP",
        "https://x.com/TopHeroes_/status/2001950365332455490",
    ])
    func savesVideoWithSound(text: String) async throws {
        guard case .video(let link) = findLink(in: text) else { fatalError() }
        let engine = try await Self.engine.value, folder = try temporaryFolder()
        let files = try await engine.download(link, options: Options(), into: folder) { _ in }
        var result = try #require(files.first { $0.hasVideo }?.url)
        if let sound = files.first(where: { !$0.hasVideo })?.url {
            let joined = folder.appending(path: "joined.mp4")
            try await join(video: result, sound: sound, to: joined)
            result = joined
        }
        let asset = AVURLAsset(url: result)
        #expect(try await asset.loadTracks(withMediaType: .video).count == 1)
        #expect(try await asset.loadTracks(withMediaType: .audio).count == 1)
    }

    @Test(.timeLimit(.minutes(5)), .enabled(if: hasLame), arguments: [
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
