import CryptoKit
import Foundation

enum Browser: String, CaseIterable, Sendable {
    case firefox, chrome, safari

    enum Access { case allowed, blocked, missing }

    /// Where the browser keeps its logins.
    func folder(home: URL) -> URL {
        let path = switch self {
        case .firefox: "Library/Application Support/Firefox"
        case .chrome: "Library/Application Support/Google/Chrome"
        case .safari: "Library/Containers/com.apple.Safari/Data/Library/Cookies"
        }
        return home.appending(path: path)
    }

    /// Since macOS 27 these folders are closed to other apps until the user allows it, and macOS does not ask.
    func access(home: URL = .homeDirectory) -> Access {
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: folder(home: home).path)
            return .allowed
        } catch CocoaError.fileReadNoPermission {
            return .blocked
        } catch {
            return .missing
        }
    }
}

struct Options: Equatable, Sendable {
    var quality = 1080
    var login: Browser?
    var format = Format.mp4
}

struct SavedFile: Equatable, Sendable {
    let url: URL
    let title: String?
    let id: String
    let hasVideo: Bool
}

enum DownloadError: Error, Equatable {
    case offline, needsLogin, noVideo, noSound, blocked, live, loginUnreadable, loginBlocked, badShareLink, other(String)
}

enum OutputLine: Equatable, Sendable {
    case title(String), progress(Double), file(SavedFile)
}

struct Release: Equatable, Sendable {
    let version: String
    let url: URL
    let sha256: String
}

// MARK: - Talking to yt-dlp

func arguments(for link: VideoLink, options: Options, qjs: URL?, folder: URL) -> [String] {
    let soundOnly = link.site.isSoundOnly || options.format.isSound && link.site.isSplit
    var list = [
        "--ignore-config", "--no-plugin-dirs", "--no-playlist", "--playlist-items", "1:20", "--match-filters", "!is_live",
        "--socket-timeout", "20", "--no-warnings", "--no-quiet", "--progress", "--newline", "--progress-delta", "0.5",
        "--progress-template", "download:EZP %(progress.downloaded_bytes)s %(progress.total_bytes)s %(progress.total_bytes_estimate)s %(info.playlist_index)s %(info.n_entries)s \(soundOnly ? "sound" : "%(info.vcodec)s")",
        "--print", "before_dl:EZT %(title)j",
        "--print", "after_move:EZF %(.{filepath,title,id,vcodec})j",
        "-P", folder.path, "-o", "%(autonumber)s.%(ext)s",
        // A tweet without a video can hold a link to any website; "generic" is what would follow it there.
        "--use-extractors", "default,-generic",
    ]
    if let qjs { list += ["--no-js-runtimes", "--js-runtimes", "quickjs:\(qjs.path)"] }
    // YouTube and the other split sites keep video and sound apart; the comma asks for both as separate files.
    // If nothing matches after the comma, yt-dlp still reports success, so any sound is accepted there.
    let picture = "bv[vcodec^=avc1][ext=mp4]/b[ext=mp4]", sound = "ba[ext=m4a][audio_channels<=?2]/b[ext=mp4]"
    let choice = switch options.format {
    case .mp3 where link.site.isSoundOnly: "ba[ext=mp3]/ba[ext=m4a]/ba"  // an MP3 is kept as it is
    case _ where link.site.isSoundOnly: "ba[ext=m4a]/ba[ext=mp3]/ba"
    case _ where link.site == .loom: "b[ext=mp4][height>0]/b"  // the one without a size is empty
    case _ where !link.site.isSplit: "b[vcodec^=h264]/b[ext=mp4]/b"
    case .mp4: "\(picture),\(sound)/ba"
    case .gif: picture
    case .mp3, .m4a, .wav: sound
    }
    list += ["-f", choice]
    // Instagram does not say how big its ready-made files are, so sorting by size would pick at random.
    // Elsewhere a plain file ("proto") comes before a stream in pieces, which is slow and has to be repacked.
    if link.site != .instagram { list += ["-S", "\(link.site == .youtube ? "" : "proto,")res:\(options.format == .gif ? 480 : options.quality)"] }
    if let browser = options.login { list += ["--cookies-from-browser", browser.rawValue] }
    return list + ["--", link.url.absoluteString]
}

func parse(line: String) -> OutputLine? {
    guard line.hasPrefix("EZ"), let space = line.firstIndex(of: " ") else { return nil }
    let rest = line[line.index(after: space)...]
    switch line[..<space] {
    case "EZT":
        return (try? JSONDecoder().decode(String.self, from: Data(rest.utf8))).map(OutputLine.title)
    case "EZP":
        let parts = rest.split(separator: " ")
        // The sound that comes with a video is skipped: it is small, and would send the bar back to zero.
        guard parts.count == 6, parts[5] != "none", let done = Double(parts[0]),
              let total = Double(parts[1]) ?? Double(parts[2]), total > 0 else { return nil }
        let index = Double(parts[3]) ?? 1, count = Double(parts[4]) ?? 1
        return .progress(min(max((index - 1 + done / total) / max(count, 1), 0), 1))
    case "EZF":
        struct File: Decodable { let filepath: String; let title: String?; let id: String; let vcodec: String? }
        guard let file = try? JSONDecoder().decode(File.self, from: Data(rest.utf8)) else { return nil }
        return .file(SavedFile(url: URL(filePath: file.filepath), title: file.title, id: file.id, hasVideo: file.vcodec != "none"))
    default:
        return nil
    }
}

func explain(_ errorText: String) -> DownloadError {
    let last = errorText.split(separator: "\n").last { $0.hasPrefix("ERROR:") }.map(String.init) ?? errorText
    func has(_ words: String...) -> Bool { words.contains { last.localizedCaseInsensitiveContains($0) } }

    if has("cookies database", "Cookies.binarycookies", "Operation not permitted") { return .loginUnreadable }
    if has("Failed to resolve", "nodename nor servname", "Network is unreachable", "timed out", "Connection refused") { return .offline }
    if has("IP address is blocked", "HTTP Error 403", "HTTP Error 429") { return .blocked }
    if has("No video could be found", "There is no video", "No video formats found", "No suitable extractor") { return .noVideo }
    if has("live event", "live broadcast", "livestream") { return .live }
    if has("logged-in", "log in", "login", "sign in", "not authorized", "requires authentication", "--cookies") { return .needsLogin }
    if has("Requested format is not available") { return .other("This video isn't offered in a format EzDownload can save.") }
    let message = last.replacing(/; please report this issue.*/, with: "").replacing(/^ERROR: (\[[^\]]+\] [^:\s]+: )?/, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
    return .other(String(message.prefix(200)))
}

// MARK: - Installing and running yt-dlp

/// Keeps one version of yt-dlp in `root/<version>/`. The unpacked build is used because the
/// single-file build unpacks itself on every start, which took 17 seconds.
struct Engine: Sendable {
    let root: URL
    let qjs: URL?
    var home = URL.homeDirectory
    /// Where a share link ends up.
    var follow: @Sendable (URL) async throws -> URL = { url in
        let session = URLSession(configuration: .ephemeral)  // leaves no cookies behind
        defer { session.invalidateAndCancel() }
        return try await session.bytes(from: url).1.url ?? url  // only the address matters, so the page itself is not loaded
    }

    private static let program = "yt-dlp_macos"

    var installedVersion: String? { installedVersions.max() }

    private var installedVersions: [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return names.filter { Self.isVersion($0) && FileManager.default.isExecutableFile(atPath: program(in: $0).path) }
    }

    func latest() async throws -> Release {
        struct Answer: Decodable {
            struct Asset: Decodable { let name: String; let browser_download_url: URL; let digest: String? }
            let tag_name: String
            let assets: [Asset]
        }
        let (data, response) = try await URLSession.shared.data(from: URL(string: "https://api.github.com/repos/yt-dlp/yt-dlp/releases/latest")!)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        guard let asset = answer.assets.first(where: { $0.name == "yt-dlp_macos.zip" }),
              let digest = asset.digest, digest.hasPrefix("sha256:") else { throw URLError(.cannotParseResponse) }
        return Release(version: answer.tag_name, url: asset.browser_download_url, sha256: String(digest.dropFirst(7)))
    }

    /// Nothing is run before its checksum matches, and the old version stays until the new one has started once.
    func install(_ release: Release, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard Self.isVersion(release.version) else { throw DownloadError.other("Unexpected yt-dlp version name") }
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        for name in try files.contentsOfDirectory(atPath: root.path) where name.hasPrefix(".new-") {
            try? files.removeItem(at: root.appending(path: name))  // from an install cut short by quitting
        }
        let fresh = root.appending(path: ".new-\(UUID().uuidString)"), zip = fresh.appendingPathExtension("zip")
        defer { for leftover in [fresh, zip] { try? files.removeItem(at: leftover) } }

        try await Fetcher.fetch(release.url, to: zip, progress: progress)
        let digest = SHA256.hash(data: try Data(contentsOf: zip, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard digest == release.sha256 else { throw DownloadError.other("The yt-dlp download was damaged") }

        guard try await run(URL(filePath: "/usr/bin/ditto"), ["-x", "-k", zip.path, fresh.path]).status == 0 else { throw CocoaError(.fileReadCorruptFile) }
        // macOS checks a new program on its first start, which takes about 10 seconds. Better here than in the first download.
        let test = try await run(fresh.appending(path: Self.program), ["--ignore-config", "--version"])
        guard test.output.trimmingCharacters(in: .whitespacesAndNewlines) == release.version else { throw DownloadError.other("The new yt-dlp does not start") }

        let home = root.appending(path: release.version)
        try? files.removeItem(at: home)
        try files.moveItem(at: fresh, to: home)
    }

    func download(_ link: VideoLink, options: Options, into folder: URL,
                  onLine: @escaping @Sendable (OutputLine) -> Void) async throws -> [SavedFile] {
        let versions = installedVersions  // read once: an update may add a newer one at any moment
        guard let version = versions.max() else { throw DownloadError.other("yt-dlp is not installed") }
        let link = link.isShare ? try link.post(at: await follow(link.url)) : link
        // Downloads run one at a time, so nothing uses an older version any more.
        for name in versions where name != version { try? FileManager.default.removeItem(at: root.appending(path: name)) }
        var files: [SavedFile] = []
        let result = try await run(program(in: version), arguments(for: link, options: options, qjs: qjs, folder: folder)) { text in
            if let line = parse(line: text) { onLine(line) }
        }
        for line in result.output.split(separator: "\n") {
            guard case .file(let file) = parse(line: String(line)) else { continue }
            // Only the name is used. A title could contain a fake line, and it must not reach files outside this folder.
            files.append(SavedFile(url: folder.appending(path: file.url.lastPathComponent), title: file.title, id: file.id, hasVideo: file.hasVideo))
        }
        if result.output.contains("does not pass filter (!is_live)") { throw DownloadError.live }
        // A post mixing photos and videos reports an error for each photo, so saved videos count.
        // On YouTube and the other split sites an error can mean the sound is missing, so there it always counts.
        if result.status != 0, files.isEmpty || link.site.isSplit {
            let problem = explain(result.errors)
            // yt-dlp says "could not find" for a blocked folder too.
            if problem == .loginUnreadable, options.login?.access(home: home) == .blocked { throw DownloadError.loginBlocked }
            throw problem
        }
        guard files.contains(where: { $0.hasVideo || options.format.isSound }) else { throw DownloadError.noVideo }
        return files
    }

    private func program(in version: String) -> URL { root.appending(path: version).appending(path: Self.program) }
    private static func isVersion(_ name: String) -> Bool { name.wholeMatch(of: /\d+(\.\d+)+/) != nil }
}

/// Runs a program to its end. Cancelling the task stops it and everything it started.
func run(_ program: URL, _ arguments: [String],
                 onLine: @escaping @Sendable (String) -> Void = { _ in }) async throws -> (status: Int32, output: String, errors: String) {
    try Task.checkCancellation()
    let process = Process(), output = Pipe(), errors = Pipe()
    process.executableURL = program
    process.arguments = arguments
    // A fixed environment, so settings on the user's Mac cannot change results.
    process.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin", "TMPDIR": NSTemporaryDirectory(), "LANG": "en_US.UTF-8"]
    process.standardInput = FileHandle.nullDevice
    process.standardOutput = output
    process.standardError = errors
    let (ended, end) = AsyncStream<Int32>.makeStream()
    process.terminationHandler = { end.yield($0.terminationStatus); end.finish() }
    try process.run()

    let group = -process.processIdentifier  // Process starts each child in its own group
    return try await withTaskCancellationHandler {
        async let errorText = collect(errors.fileHandleForReading) { _ in }
        let outputText = await collect(output.fileHandleForReading, onLine: onLine)
        let allErrors = await errorText
        var status: Int32 = -1
        for await code in ended { status = code }
        try Task.checkCancellation()
        return (status, outputText, allErrors)
    } onCancel: {
        kill(group, SIGTERM)
    }
}

/// Reads on its own thread, so cancelling never leaves the pipe half read.
private func collect(_ handle: FileHandle, onLine: @escaping @Sendable (String) -> Void) async -> String {
    await withCheckedContinuation { done in
        DispatchQueue.global(qos: .utility).async {
            var all = Data(), lineStart = 0
            while case let chunk = handle.availableData, !chunk.isEmpty {
                all.append(chunk)
                while let end = all[lineStart...].firstIndex(of: UInt8(ascii: "\n")) {
                    onLine(String(decoding: all[lineStart..<end], as: UTF8.self))
                    lineStart = end + 1
                }
            }
            done.resume(returning: String(decoding: all, as: UTF8.self))
        }
    }
}

/// Downloads one file with progress, continuing where it stopped up to three times.
private final class Fetcher: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let target: URL, progress: @Sendable (Double) -> Void
    private var done: CheckedContinuation<Void, any Error>?
    private var problem: (any Error)?

    private init(target: URL, progress: @escaping @Sendable (Double) -> Void) {
        (self.target, self.progress) = (target, progress)
    }

    static func fetch(_ url: URL, to target: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        var resume: Data?
        for attempt in 1...3 {
            let fetcher = Fetcher(target: target, progress: progress)
            let session = URLSession(configuration: .ephemeral, delegate: fetcher, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            do {
                return try await withCheckedThrowingContinuation { done in
                    fetcher.done = done
                    (resume.map(session.downloadTask(withResumeData:)) ?? session.downloadTask(with: url)).resume()
                }
            } catch {
                resume = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data
                if attempt == 3 || resume == nil { throw error }
            }
        }
    }

    func urlSession(_: URLSession, downloadTask _: URLSessionDownloadTask, didWriteData _: Int64, totalBytesWritten done: Int64, totalBytesExpectedToWrite total: Int64) {
        if total > 0 { progress(Double(done) / Double(total)) }
    }

    func urlSession(_: URLSession, downloadTask task: URLSessionDownloadTask, didFinishDownloadingTo file: URL) {
        do {
            if let status = (task.response as? HTTPURLResponse)?.statusCode, !(200...299).contains(status) { throw URLError(.badServerResponse) }
            try FileManager.default.moveItem(at: file, to: target)
        } catch { problem = error }
    }

    func urlSession(_: URLSession, task _: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let error = error ?? problem { done?.resume(throwing: error) } else { done?.resume() }
        done = nil
    }
}
