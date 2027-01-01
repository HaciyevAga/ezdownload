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
    @AppStorage("format") private var lastFormat = Format.mp4
    @AppStorage("addedFormats") private var added = ""

    private var formats: [Format] { Format.shown(added: added) }
    /// The last choice, unless it was turned off in Settings since.
    private var format: Format { formats.contains(lastFormat) ? lastFormat : .mp4 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Paste link…", text: $text)
                .textFieldStyle(.roundedBorder)
                .onSubmit { if add(text) { text = "" } }

            Picker("Save as", selection: Binding(get: { format }, set: { lastFormat = $0 })) {
                ForEach(formats, id: \.self) { Text($0.name) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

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
                            RowView(item: item, login: Browser(rawValue: login), openSettings: openSettings,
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
        message = downloads.add(text, as: format)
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
    let openSettings: () -> Void
    let cancel: () -> Void
    let retry: (_ useLogin: Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(item.title ?? item.link.short).lineLimit(1).truncationMode(.middle)
                Text(item.format.name).font(.caption2).foregroundStyle(.secondary)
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
                ProgressView(value: value) { Text(Self.progress(value)).font(.caption).monospacedDigit() }
            case .done(_, let note):
                Text(note ?? "Done").font(.caption).foregroundStyle(.secondary)
            case .failed(let error):
                if error == .loginBlocked, let login {
                    AllowLoginView(browser: login, lastStep: "Come back and press Retry.") { retry(true) }
                } else {
                    Text(error.message(login: login, usedLogin: item.useLogin)).font(.caption).foregroundStyle(.warning).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Button("Retry") { retry(item.useLogin) }
                    if error == .needsLogin, !item.useLogin {
                        if login == nil { Button("Choose a browser", action: openSettings) } else { Button("Retry with my login") { retry(true) } }
                    }
                }
                .controlSize(.small)
            }
        }
        .accessibilityElement(children: .contain)
    }

    static func progress(_ value: Double) -> String {
        switch value {
        case 0: "Starting…"
        case 1...: "Finishing…"  // joining or converting
        default: value.formatted(.percent.precision(.fractionLength(0)))
        }
    }
}

extension DownloadError {
    func message(login: Browser?, usedLogin: Bool = false) -> String {
        let browser = login?.name ?? "your browser"
        return switch self {
        case .offline: "No internet connection."
        case .needsLogin where login == nil: "This post needs a login. Choose the browser where you are logged in."
        case .needsLogin where usedLogin: "Your \(browser) login can't open this post. Open the post in \(browser) to check that you are logged in and can see it."
        case .needsLogin: "This post needs a login."
        case .noVideo: "There's no video in this post."
        case .noSound: "This video has no sound."
        case .blocked: "The site refused this download. Try again later."
        case .live: "Live streams can't be downloaded."
        case .loginUnreadable: "There's no \(browser) login on this Mac. Choose another browser in Settings."
        case .loginBlocked: "macOS is blocking the login. Choose a browser in Settings."
        case .badShareLink: "This share link didn't lead to a video. Open the post in your browser and copy its address."
        case .other(let text): text
        }
    }
}

extension Browser {
    var name: String { rawValue.capitalized }

    func steps(last: String) -> String {
        let allow = self == .safari
            ? ["Turn on EzDownload. Already on? Turn it off and on."]
            : ["Find EzDownload in the list, not \(name). Click the arrow beside it.", "Turn on \(name). Already on? Turn it off and on."]
        let steps = ["Press Open System Settings."] + allow + [last]
        return steps.enumerated().map { "\($0 + 1). \($1)" }.joined(separator: "\n")
    }
}

/// Lets the user allow EzDownload to read the browser's login. Choosing the folder in an open panel counts
/// as permission for macOS. System Settings is the way out if that is not enough.
struct AllowLoginView: View {
    let browser: Browser
    let lastStep: String
    let allowed: () -> Void
    @AppStorage("needsSystemSettings") private var needsSystemSettings = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("macOS is blocking EzDownload from your \(browser.name) login. " + (needsSystemSettings
                ? "To allow it:\n" + browser.steps(last: lastStep)
                : "Press the button, then press Allow in the window that opens."))
                .font(.caption).foregroundStyle(.warning).fixedSize(horizontal: false, vertical: true)
            if needsSystemSettings {
                Button("Open System Settings", action: openSystemSettings)
            } else {
                Button("Allow \(browser.name) login…", action: choose)
            }
        }
        .controlSize(.small)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.directoryURL = browser.folder(home: .homeDirectory)
        panel.message = "Press Allow to let EzDownload use your \(browser.name) login for private posts."
        panel.prompt = "Allow"
        NSApp.activate()
        guard panel.runModal() == .OK else { return }
        if browser.access() == .blocked { needsSystemSettings = true } else { allowed() }
    }

    private func openSystemSettings() {
        // Safari is only covered by Full Disk Access.
        let page = browser == .safari ? "Privacy_AllFiles" : "Privacy_FilesAndFolders"
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(page)")!)
    }
}

// MARK: - Settings

struct SettingsView: View {
    let engineVersion: String?
    let close: () -> Void
    @AppStorage("quality") private var quality = 1080
    @AppStorage("addedFormats") private var added = ""
    @AppStorage("folder") private var folder = ""
    @AppStorage("login") private var login = ""
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var problem: String?
    @State private var access = Browser.Access.allowed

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
            row("More formats") {
                let names = Format.extras.filter(Format.shown(added: added).contains).map(\.name)
                Menu(names.isEmpty ? "None" : names.joined(separator: ", ")) {
                    ForEach(Format.extras, id: \.self) { format in
                        Toggle(format.detail, isOn: Binding(
                            get: { Format.shown(added: added).contains(format) },
                            set: { added = Format.setting(format, on: $0, in: added) }))
                    }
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
            if let browser = Browser(rawValue: login) {
                switch access {
                case .allowed:
                    note("✓ EzDownload can read your \(browser.name) login.")
                case .missing:
                    warning("There's no \(browser.name) login on this Mac. Choose another browser.")
                case .blocked:
                    AllowLoginView(browser: browser, lastStep: "Come back here to see if it worked.", allowed: checkAccess)
                }
                note(Self.advice(for: browser))
            }
            if let problem { note(problem) }
            Divider()
            Text(engineVersion.map { "yt-dlp \($0)" } ?? "yt-dlp is not installed yet").font(.caption).foregroundStyle(.secondary)
        }
        .onChange(of: login, initial: true) { checkAccess() }
        // Also when coming back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in checkAccess() }
    }

    private func row(_ label: String, @ViewBuilder control: () -> some View) -> some View {
        HStack {
            Text(label).accessibilityHidden(true)
            Spacer()
            control().labelsHidden().fixedSize().accessibilityLabel(label)
        }
    }

    static func advice(for browser: Browser) -> String {
        let password = browser == .chrome ? " macOS will ask for your Mac password to unlock Chrome's logins." : ""
        return "Used only when you press “Retry with my login”. Opens posts your account can already see. Sites can ban accounts used this way.\(password)"
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func warning(_ text: String) -> some View {
        Text(text).font(.caption).foregroundStyle(.warning).fixedSize(horizontal: false, vertical: true)
    }

    private func checkAccess() { access = Browser(rawValue: login)?.access() ?? .allowed }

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
