import AppKit
import ServiceManagement
import SwiftUI

struct MainView: View {
    let downloads: Downloads
    @State private var showsSettings = false

    var body: some View {
        Group {
            if showsSettings {
                SettingsView(engineVersion: downloads.engineVersion) { showsSettings = false }
            } else {
                DownloadsView(downloads: downloads) { showsSettings = true }
            }
        }
        .padding(12)
        .frame(width: 320)
    }
}

extension ShapeStyle where Self == Color {
    /// The system orange is too pale to read on a light window.
    static var warning: Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .systemOrange : NSColor(srgbRed: 0.66, green: 0.28, blue: 0, alpha: 1)
        })
    }
}

// MARK: - Downloads

struct DownloadsView: View {
    let downloads: Downloads
    let openSettings: () -> Void
    @State private var text = ""
    @State private var message: String?
    @State private var clipboard = Clipboard.empty
    @AppStorage("login") private var login = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Paste link…", text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit { if add(text) { text = "" } }

            VStack(alignment: .leading, spacing: 4) {
                Text(clipboard.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Button(action: addFromClipboard) {
                    Text("Download from clipboard").frame(maxWidth: .infinity)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
            }
            if let message { Text(message).font(.caption).foregroundStyle(.warning).fixedSize(horizontal: false, vertical: true) }

            SetupView(setup: downloads.setup) { Task { await downloads.start() } }

            if !downloads.items.isEmpty {
                Divider()
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(downloads.listed) { item in
                            RowView(item: item, login: Browser(rawValue: login),
                                    cancel: { downloads.cancel(item.id) },
                                    retry: { downloads.retry(item.id, useLogin: $0) })
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 260)
                .fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            HStack {
                Button("Settings", systemImage: "gearshape", action: openSettings)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
            }
            .buttonStyle(.borderless)
        }
        .task { await opened() }
        // The clipboard is looked at only when the window opens, never in the background.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in Task { await opened() } }
    }

    private func opened() async {
        downloads.news = nil
        clipboard = await Clipboard.look()
    }

    private func addFromClipboard() {
        if let text = NSPasteboard.general.string(forType: .string) {
            add(text)
        } else if NSPasteboard.general.accessBehavior == .alwaysDeny {
            message = "EzDownload isn't allowed to read the clipboard. Paste the link above instead."
        } else {
            message = "The clipboard has no text."
        }
    }

    @discardableResult private func add(_ text: String) -> Bool {
        message = downloads.add(text)
        return message == nil
    }
}

enum Clipboard: Equatable {
    case empty, someLink, link(String)

    var summary: String {
        switch self {
        case .empty: "No link on the clipboard"
        case .someLink: "Link on the clipboard"
        case .link(let text): "Clipboard: \(text)"
        }
    }

    /// Reads the clipboard only if the user always allows it. Otherwise asks macOS whether it holds a link, which shows no prompt.
    @MainActor static func look() async -> Clipboard {
        let board = NSPasteboard.general
        if board.accessBehavior == .alwaysAllow {
            guard case .video(let link) = findLink(in: board.string(forType: .string) ?? "") else { return .empty }
            return .link(link.short)
        }
        let found = try? await board.detectedPatterns(for: [\.probableWebURL])
        return found?.isEmpty == false ? .someLink : .empty
    }
}

extension VideoLink {
    /// The address without "https://www." and tracking details.
    var short: String { (url.host() ?? "").replacing(/^www\./, with: "") + url.path() }
}

struct SetupView: View {
    let setup: Downloads.Setup
    let retry: () -> Void

    var body: some View {
        switch setup {
        case .ready:
            EmptyView()
        case .installing(let value):
            ProgressView(value: value) { Text(value < 1 ? "Getting ready: downloading yt-dlp…" : "Getting ready: almost done…").font(.caption) }
        case .failed(let error):
            HStack {
                Text("Couldn't get yt-dlp. \(error.message(login: nil))").font(.caption).foregroundStyle(.warning)
                Spacer()
                Button("Retry", action: retry)
            }
        }
    }
}

struct RowView: View {
    let item: Downloads.Item
    let login: Browser?
    let cancel: () -> Void
    let retry: (_ useLogin: Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.title ?? item.link.short).lineLimit(1).truncationMode(.middle)
                Spacer()
                if case .done(let files, _) = item.state {
                    Button("Show") { NSWorkspace.shared.activateFileViewerSelecting(files) }.buttonStyle(.link)
                }
                Button(item.isPending ? "Cancel" : "Remove from list", systemImage: "xmark", action: cancel)
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
            }
            switch item.state {
            case .waiting:
                Text("Waiting").font(.caption).foregroundStyle(.secondary)
            case .running(let value):
                ProgressView(value: value) { Text(value > 0 ? value.formatted(.percent.precision(.fractionLength(0))) : "Starting…").font(.caption).monospacedDigit() }
            case .done(_, let note):
                Text(note ?? "Done").font(.caption).foregroundStyle(.secondary)
            case .failed(let error):
                Text(error.message(login: login)).font(.caption).foregroundStyle(.warning).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Retry") { retry(false) }
                    if error == .needsLogin, login != nil { Button("Retry with my login") { retry(true) } }
                }
                .controlSize(.small)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

extension DownloadError {
    func message(login: Browser?) -> String {
        switch self {
        case .offline: "No internet connection."
        case .needsLogin where login == nil: "This post needs a login. Choose a browser in Settings to use yours."
        case .needsLogin: "This post needs a login."
        case .noVideo: "There's no video in this post."
        case .blocked: "The site refused this download. Try again later."
        case .live: "Live streams can't be downloaded."
        case .loginUnreadable: "Couldn't read the login from \(login?.rawValue.capitalized ?? "your browser"). Check the note in Settings."
        case .other(let text): text
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    let engineVersion: String?
    let close: () -> Void
    @AppStorage("quality") private var quality = 1080
    @AppStorage("folder") private var folder = ""
    @AppStorage("login") private var login = ""
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button("Back", systemImage: "chevron.left", action: close).buttonStyle(.borderless).keyboardShortcut(.cancelAction)
                Spacer()
                Text("Settings").font(.headline)
            }
            Divider()
            row("Quality") {
                Picker("Quality", selection: $quality) {
                    ForEach([1080, 720, 480], id: \.self) { Text("\(String($0))p").tag($0) }
                }
            }
            row("Save to") {
                Menu(folder.isEmpty ? "Downloads" : URL(filePath: folder).lastPathComponent) {
                    Button("Downloads") { folder = "" }
                    Button("Choose folder…", action: chooseFolder)
                }
            }
            row("Open at login") {
                Toggle("Open at login", isOn: $opensAtLogin).toggleStyle(.switch).controlSize(.small)
                    .onChange(of: opensAtLogin) { _, on in setOpensAtLogin(on) }
            }
            row("Login for private posts") {
                Picker("Login for private posts", selection: $login) {
                    Text("Off").tag("")
                    ForEach(Browser.allCases, id: \.rawValue) { Text($0.rawValue.capitalized).tag($0.rawValue) }
                }
            }
            if let browser = Browser(rawValue: login) { note(Self.advice(for: browser)) }
            if let problem { note(problem) }
            Divider()
            Text(engineVersion.map { "yt-dlp \($0)" } ?? "yt-dlp is not installed yet").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func row(_ label: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(label).accessibilityHidden(true)
            Spacer()
            control().labelsHidden().fixedSize().accessibilityLabel(label)
        }
    }

    static func advice(for browser: Browser) -> String {
        let access = switch browser {
        case .firefox: ""
        case .chrome: " macOS will ask for your Mac password to unlock Chrome's logins."
        case .safari: " Safari needs Full Disk Access for EzDownload in System Settings, under Privacy & Security."
        }
        return "Used only when you press “Retry with my login”. Opens posts your account can already see. Sites can ban accounts used this way.\(access)"
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url { folder = url.path }
    }

    private func setOpensAtLogin(_ on: Bool) {
        guard on != (SMAppService.mainApp.status == .enabled) else { return }
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            problem = nil
        } catch {
            problem = "Couldn't change “Open at login”. \(error.localizedDescription)"
            opensAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
