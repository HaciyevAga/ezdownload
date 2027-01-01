import AVFoundation
import Foundation
import Testing
@testable import EzDownload

/// Real downloads. Run with: EZ_LIVE=1 EZ_QJS=/path/to/qjs swift test --filter LiveTests
/// EZ_ZIP can point at an already downloaded yt-dlp_macos.zip of the latest version.
private let environment = ProcessInfo.processInfo.environment

@Suite(.enabled(if: environment["EZ_LIVE"] == "1")) struct LiveTests {
    private static let engine = Task {
        let engine = Engine(root: try temporaryFolder(), qjs: environment["EZ_QJS"].map { URL(filePath: $0) })
        let latest = try await engine.latest()
        let source = environment["EZ_ZIP"].map { URL(filePath: $0) } ?? latest.url
        try await engine.install(Release(version: latest.version, url: source, sha256: latest.sha256)) { _ in }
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
}
