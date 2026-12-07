import AppKit
import ViewerCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var viewer: ViewerController?
    private var pendingURL: URL?
    func applicationDidFinishLaunching(_ notification: Notification) {
        let viewer = ViewerController()
        self.viewer = viewer
        ViewerSettings.shared.onLanguageChanged = { [weak self, weak viewer] in
            guard let self, let viewer else { return }
            self.buildMenu(viewer)
            viewer.applyLocalization()
        }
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
        let appItem = NSMenuItem(); let appMenu = NSMenu(title: "Clearpane")
        appMenu.addItem(withTitle: L10n.string(.menuAbout), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settings = appMenu.addItem(withTitle: L10n.string(.menuSettings), action: #selector(ViewerController.openSettings), keyEquivalent: ",")
        settings.target = viewer
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.string(.menuQuit), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu; main.addItem(appItem)
        let fileItem = NSMenuItem(); let file = NSMenu(title: L10n.string(.menuFile))
        let open = file.addItem(withTitle: L10n.string(.menuOpenPhoto), action: #selector(ViewerController.openPanel), keyEquivalent: "o"); open.target = viewer
        let reveal = file.addItem(withTitle: L10n.string(.menuRevealInFinder), action: #selector(ViewerController.revealInFinder), keyEquivalent: "r")
        reveal.keyEquivalentModifierMask = [.command, .shift]; reveal.target = viewer
        file.addItem(.separator())
        file.addItem(withTitle: L10n.string(.menuCloseWindow), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = file; main.addItem(fileItem)
        let editItem = NSMenuItem(); let edit = NSMenu(title: L10n.string(.menuEdit))
        let copy = edit.addItem(withTitle: L10n.string(.menuCopyImage), action: #selector(ViewerController.copyImage), keyEquivalent: "c"); copy.target = viewer
        editItem.submenu = edit; main.addItem(editItem)
        let viewItem = NSMenuItem(); let view = NSMenu(title: L10n.string(.menuView))
        let zoomIn = view.addItem(withTitle: L10n.string(.menuZoomIn), action: #selector(ViewerController.zoomIn), keyEquivalent: "+"); zoomIn.target = viewer
        let zoomOut = view.addItem(withTitle: L10n.string(.menuZoomOut), action: #selector(ViewerController.zoomOut), keyEquivalent: "-"); zoomOut.target = viewer
        let fit = view.addItem(withTitle: L10n.string(.menuFitToWindow), action: #selector(ViewerController.resetZoom), keyEquivalent: "0"); fit.target = viewer
        let actual = view.addItem(withTitle: L10n.string(.menuActualSize), action: #selector(ViewerController.zoomActualSize), keyEquivalent: "1"); actual.target = viewer
        let defZoom = view.addItem(withTitle: L10n.string(.menuDefaultZoom), action: #selector(ViewerController.zoomDefaultLevel), keyEquivalent: "2"); defZoom.target = viewer
        view.addItem(.separator())
        let info = view.addItem(withTitle: L10n.string(.menuToggleInfoOverlay), action: #selector(ViewerController.toggleInfoOverlay), keyEquivalent: "i"); info.target = viewer
        let fade = view.addItem(withTitle: L10n.string(.menuToggleFade), action: #selector(ViewerController.toggleFade), keyEquivalent: "d"); fade.target = viewer
        let full = view.addItem(withTitle: L10n.string(.menuToggleFullScreen), action: #selector(ViewerController.toggleFullScreen), keyEquivalent: "f")
        full.keyEquivalentModifierMask = [.control, .command]; full.target = viewer
        viewItem.submenu = view; main.addItem(viewItem)
        NSApp.mainMenu = main
    }
}
@main
struct ClearpaneApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) { app.run() }
    }
}
