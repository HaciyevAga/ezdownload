import Foundation
import Observation

protocol Downloading: Sendable {
    var installedVersion: String? { get }
    func latest() async throws -> Release
    func install(_ release: Release, progress: @escaping @Sendable (Double) -> Void) async throws
    func download(_ link: VideoLink, options: Options, into folder: URL,
                  onLine: @escaping @Sendable (OutputLine) -> Void) async throws -> [SavedFile]
}

extension Engine: Downloading {}

/// The list of downloads. Runs one at a time and keeps yt-dlp installed and current.
@MainActor @Observable final class Downloads {
    enum State: Equatable { case waiting, running(Double), done([URL], note: String?), failed(DownloadError) }
    enum News { case saved, failed }
    enum Setup: Equatable { case ready, installing(Double), failed(DownloadError) }

    struct Item: Identifiable {
        let id = UUID()
        let link: VideoLink
        let format: Format
        var title: String?
        var state = State.waiting
        fileprivate(set) var useLogin = false

        var isRunning: Bool { if case .running = state { true } else { false } }
        var isPending: Bool { isRunning || state == .waiting }
    }

    private(set) var items: [Item] = []
    /// The running download, then the waiting ones in order, then the finished ones, newest first.
    var listed: [Item] {
        items.filter(\.isRunning) + items.filter { $0.state == .waiting } + items.filter { !$0.isPending }.reversed()
    }
    private(set) var setup: Setup
    /// How the latest download ended, until the window is opened.
    var news: News?

    private let engine: any Downloading
    private let defaults: UserDefaults
    private let downloadsFolder: URL
    private let workFolder: URL
    private let lame: URL
    private var current: (id: UUID, task: Task<Void, Never>)?
    private var update: Task<Bool, Never>?
    /// The unfinished copy while a video moves to its folder.
    private var partial: URL?

    init(engine: any Downloading, defaults: UserDefaults = .standard, downloadsFolder: URL = .downloadsDirectory,
         workFolder: URL = .temporaryDirectory.appending(path: "EzDownload"),
         lame: URL = Bundle.main.bundleURL.appending(path: "Contents/Helpers/lame")) {
        (self.engine, self.defaults, self.downloadsFolder, self.workFolder, self.lame) = (engine, defaults, downloadsFolder, workFolder, lame)
        setup = engine.installedVersion == nil ? .installing(0) : .ready
    }

    var engineVersion: String? { engine.installedVersion }
    var isRunning: Bool { current != nil }
    var isBusy: Bool { current != nil || update != nil || (setup == .ready && items.contains { $0.state == .waiting }) }

    /// Installs yt-dlp when it is missing. Also the action behind "Retry" when that failed.
    func start() async {
        if current == nil { try? FileManager.default.removeItem(at: workFolder) }  // leftovers from a crash
        if engine.installedVersion == nil {
            setup = .installing(0)
            do {
                try await engine.install(try await engine.latest()) { value in
                    Task { @MainActor in if case .installing = self.setup { self.setup = .installing(value) } }
                }
                defaults.set(Date.now, forKey: "engineChecked")
            } catch {
                setup = .failed(Self.describe(error))
                return
            }
        }
        setup = .ready
        runNext()
    }

    /// Returns a message when the text holds nothing to download.
    func add(_ text: String, as format: Format = .mp4) -> String? {
        switch findLink(in: text) {
        case .none:
            return "No link from a supported site found."
        case .notAVideo(let site):
            let kind = site.isSoundOnly ? "track" : site == .twitch || site == .kick ? "clip" : "video"
            return "That \(site.rawValue) link isn't a single \(kind). Open the \(kind) and copy its link."
        case .video(let link):
            let format = link.site.isSoundOnly && !format.isSound ? .mp3 : format
            if items.contains(where: { $0.link == link && $0.format == format && $0.isPending }) { return "That video is already in the list." }
            items.append(Item(link: link, format: format))
            runNext()
            return nil
        }
    }

    func cancel(_ id: UUID) {
        if current?.id == id { current?.task.cancel() }
        items.removeAll { $0.id == id }
    }

    func retry(_ id: UUID, useLogin: Bool) {
        change(id) { item in
            guard case .failed = item.state else { return }
            item.state = .waiting
            item.useLogin = useLogin
        }
        runNext()
    }

    /// Stops yt-dlp and removes partial files right away, for when the app quits.
    func stopAll() {
        current?.task.cancel()
        try? FileManager.default.removeItem(at: workFolder)
        if let partial { try? FileManager.default.removeItem(at: partial) }
    }

    // MARK: - Running

    private func runNext() {
        guard setup == .ready, current == nil, let next = items.first(where: { $0.state == .waiting }) else { return }
        change(next.id) { $0.state = .running(0) }
        current = (next.id, Task {
            let state = await run(next)
            if !Task.isCancelled {
                change(next.id) { $0.state = state }
                if case .done = state { news = .saved } else { news = .failed }
            }
            current = nil
            updateIfDue()
            runNext()
        })
    }

    private func run(_ item: Item) async -> State {
        do {
            do {
                return try await save(item)
            } catch let error where Self.mayNeedUpdate(error) {
                guard await updateEngine().value else { throw error }
                return try await save(item)
            }
        } catch {
            return .failed(Self.describe(error))
        }
    }

    private func save(_ item: Item) async throws -> State {
        let files = FileManager.default, work = workFolder.appending(path: UUID().uuidString)
        try files.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: work) }

        let login = item.useLogin ? defaults.string(forKey: "login").flatMap(Browser.init) : nil
        let quality = defaults.integer(forKey: "quality")
        var saved = try await engine.download(item.link, options: Options(quality: quality > 0 ? quality : 1080, login: login, format: item.format), into: work) { line in
            Task { @MainActor in self.show(line, for: item.id) }
        }
        if item.link.site.isSplit, saved.count == 2, saved[0].id == saved[1].id {  // the picture, then the sound
            let video = saved[0], joined = work.appending(path: "joined.mp4")
            try await join(video: video.url, sound: saved[1].url, to: joined)
            saved = [SavedFile(url: joined, title: video.title, id: video.id, hasVideo: true)]
        }
        var notes: [String] = [], converted: [SavedFile] = []
        for file in saved {
            do {
                let (url, note) = try await convert(file.url, to: item.format, lame: lame)
                converted.append(SavedFile(url: url, title: file.title, id: file.id, hasVideo: file.hasVideo))
                if let note, !notes.contains(note) { notes.append(note) }
            } catch DownloadError.noSound where saved.count > 1 {
                continue  // other videos in the post may have sound
            }
        }
        guard !converted.isEmpty else { throw DownloadError.noSound }
        try Task.checkCancellation()
        let (folder, folderNote) = destination()
        if let folderNote { notes.append(folderNote) }
        var urls: [URL] = []
        for file in converted {
            // Moving to another disk is a slow copy, so the file stays hidden until it is whole.
            let part = folder.appending(path: ".EzDownload-\(UUID().uuidString)").appendingPathExtension(file.url.pathExtension)
            partial = part
            defer { try? files.removeItem(at: part); partial = nil }
            try await move(file.url, to: part)
            try Task.checkCancellation()
            urls.append(try moveWithoutOverwriting(part, to: folder, name: fileName(title: file.title, site: item.link.site, id: file.id)))
        }
        return .done(urls, note: notes.isEmpty ? nil : notes.joined(separator: " "))
    }

    private func destination() -> (URL, note: String?) {
        guard let path = defaults.string(forKey: "folder"), !path.isEmpty else { return (downloadsFolder, nil) }
        let folder = URL(filePath: path, directoryHint: .isDirectory)
        if FileManager.default.isWritableFile(atPath: path) { return (folder, nil) }
        return (downloadsFolder, "Saved to Downloads, because “\(folder.lastPathComponent)” isn't available.")
    }

    private func show(_ line: OutputLine, for id: UUID) {
        change(id) { item in
            guard case .running(let shown) = item.state else { return }
            switch line {
            case .title(let title): item.title = title
            case .progress(let value): item.state = .running(max(shown, value))
            case .file: break
            }
        }
    }

    private func change(_ id: UUID, _ edit: (inout Item) -> Void) {
        if let index = items.firstIndex(where: { $0.id == id }) { edit(&items[index]) }
    }

    // MARK: - Keeping yt-dlp current

    /// Sites change often, and an old yt-dlp is the usual reason for these two errors.
    private static func mayNeedUpdate(_ error: any Error) -> Bool {
        switch error as? DownloadError {
        case .blocked, .other: true
        default: false
        }
    }

    private func updateIfDue() {
        let checked = defaults.object(forKey: "engineChecked") as? Date ?? .distantPast
        if Date.now.timeIntervalSince(checked) > 24 * 3600 { updateEngine() }
    }

    /// True when a newer version was installed. Calls made during an update share it.
    @discardableResult private func updateEngine() -> Task<Bool, Never> {
        if let update { return update }
        defaults.set(Date.now, forKey: "engineChecked")
        let task = Task {
            defer { update = nil }
            guard let release = try? await engine.latest(), release.version > engine.installedVersion ?? "" else { return false }
            return (try? await engine.install(release) { _ in }) != nil
        }
        update = task
        return task
    }

    private static func describe(_ error: any Error) -> DownloadError {
        switch error {
        case let error as DownloadError: error
        case let error as URLError where error.code != .badServerResponse && error.code != .cannotParseResponse: .offline
        default: .other(error.localizedDescription)
        }
    }
}
