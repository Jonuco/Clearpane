import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var viewer: ViewerController?
    private var pendingURL: URL?
    func applicationDidFinishLaunching(_ notification: Notification) {
        let viewer = ViewerController()
        self.viewer = viewer
        buildMenu(viewer)
        viewer.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let url = pendingURL { viewer.open(url); pendingURL = nil }
        else if let path = CommandLine.arguments.dropFirst().first(where: { !$0.hasPrefix("-") }) {
            viewer.open(URL(fileURLWithPath: path))
        }
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        if let viewer { viewer.open(url) } else { pendingURL = url }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        viewer?.showWindow(nil); return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    private func buildMenu(_ viewer: ViewerController) {
        let main = NSMenu()
        let appItem = NSMenuItem(); let appMenu = NSMenu(title: "Binoculars")
        appMenu.addItem(withTitle: "About Binoculars", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Binoculars", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu; main.addItem(appItem)
        let fileItem = NSMenuItem(); let file = NSMenu(title: "File")
        let open = file.addItem(withTitle: "Open Photo…", action: #selector(ViewerController.openPanel), keyEquivalent: "o"); open.target = viewer
        file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = file; main.addItem(fileItem)
        let viewItem = NSMenuItem(); let view = NSMenu(title: "View")
        let fade = view.addItem(withTitle: "Toggle Fade", action: #selector(ViewerController.toggleFade), keyEquivalent: "d"); fade.target = viewer
        let full = view.addItem(withTitle: "Toggle Full Screen", action: #selector(ViewerController.toggleFullScreen), keyEquivalent: "f")
        full.keyEquivalentModifierMask = [.control, .command]; full.target = viewer
        viewItem.submenu = view; main.addItem(viewItem)
        NSApp.mainMenu = main
    }
}
@main
struct BinocularsApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
