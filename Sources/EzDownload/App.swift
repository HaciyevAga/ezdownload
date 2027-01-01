import SwiftUI

@main
struct EzDownloadApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            MainView(downloads: delegate.downloads)
        } label: {
            MenuIcon(downloads: delegate.downloads)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuIcon: View {
    let downloads: Downloads

    var body: some View { Image(systemName: name).accessibilityLabel("EzDownload") }

    private var name: String {
        if downloads.isRunning { return "arrow.down.circle.dotted" }
        return switch downloads.news {
        case .saved: "checkmark.circle"
        case .failed: "exclamationmark.circle"
        case nil: "arrow.down.circle"
        }
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    let downloads = Downloads(engine: Engine(
        root: .applicationSupportDirectory.appending(path: "EzDownload/yt-dlp"),
        qjs: Bundle.main.bundleURL.appending(path: "Contents/Helpers/qjs")))

    func applicationDidFinishLaunching(_: Notification) { Task { await downloads.start() } }
    func applicationWillTerminate(_: Notification) { downloads.stopAll() }
}
