import AppKit

@MainActor
final class ViewerSettings {
    static let shared = ViewerSettings()

    private enum Keys {
        static let preloadCount = "preloadCount"
        static let defaultZoomLevel = "defaultZoomLevel"
    }

    static let preloadRange = 1...10
    static let zoomLevelOptions: [(title: String, scale: CGFloat)] = [
        ("100%", 1.0),
        ("150%", 1.5),
        ("200%", 2.0),
        ("300%", 3.0),
        ("400%", 4.0),
        ("500%", 5.0),
        ("800%", 8.0),
    ]

    var onSettingsChanged: (() -> Void)?

    var preloadCount: Int {
        get {
            let stored = UserDefaults.standard.integer(forKey: Keys.preloadCount)
            if stored == 0 { return 3 }
            return min(Self.preloadRange.upperBound, max(Self.preloadRange.lowerBound, stored))
        }
        set {
            let clamped = min(Self.preloadRange.upperBound, max(Self.preloadRange.lowerBound, newValue))
            UserDefaults.standard.set(clamped, forKey: Keys.preloadCount)
            onSettingsChanged?()
        }
    }

    var defaultZoomScale: CGFloat {
        get {
            let stored = UserDefaults.standard.double(forKey: Keys.defaultZoomLevel)
            if stored <= 0 { return 1.0 }
            return CGFloat(min(16.0, max(0.25, stored)))
        }
        set {
            let clamped = min(16.0, max(0.25, Double(newValue)))
            UserDefaults.standard.set(clamped, forKey: Keys.defaultZoomLevel)
            onSettingsChanged?()
        }
    }

    private init() {}
}

@MainActor
final class SettingsWindowController: NSWindowController {
    private let preloadPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let zoomPopup = NSPopUpButton(frame: .zero, pullsDown: false)

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 190),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Settings"
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(calibratedWhite: 0.11, alpha: 1)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildUI()
        syncFromSettings()
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unsupported") }

    func showSettings() {
        syncFromSettings()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }

        let preloadLabel = NSTextField(labelWithString: "Preload photos ahead:")
        preloadLabel.font = .systemFont(ofSize: 13)
        preloadLabel.alignment = .right

        for count in ViewerSettings.preloadRange {
            let title = count == 1 ? "1 photo" : "\(count) photos"
            preloadPopup.addItem(withTitle: title)
            preloadPopup.lastItem?.tag = count
        }
        preloadPopup.target = self
        preloadPopup.action = #selector(preloadChanged)

        let preloadHint = NSTextField(labelWithString: "Preloads upcoming photos in the folder for faster switching (1–10).")
        preloadHint.font = .systemFont(ofSize: 11)
        preloadHint.textColor = .secondaryLabelColor
        preloadHint.lineBreakMode = .byWordWrapping
        preloadHint.maximumNumberOfLines = 2

        let zoomLabel = NSTextField(labelWithString: "Default zoom level:")
        zoomLabel.font = .systemFont(ofSize: 13)
        zoomLabel.alignment = .right

        for (index, option) in ViewerSettings.zoomLevelOptions.enumerated() {
            zoomPopup.addItem(withTitle: option.title)
            zoomPopup.lastItem?.tag = index
        }
        zoomPopup.target = self
        zoomPopup.action = #selector(defaultZoomChanged)

        let zoomHint = NSTextField(labelWithString: "Target zoom used when clicking a photo to inspect detail.")
        zoomHint.font = .systemFont(ofSize: 11)
        zoomHint.textColor = .secondaryLabelColor
        zoomHint.lineBreakMode = .byWordWrapping
        zoomHint.maximumNumberOfLines = 2

        let grid = NSGridView(views: [
            [preloadLabel, preloadPopup],
            [NSView(), preloadHint],
            [zoomLabel, zoomPopup],
            [NSView(), zoomHint],
        ])
        grid.rowSpacing = 8
        grid.columnSpacing = 12
        grid.setContentHuggingPriority(.required, for: .vertical)
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        grid.translatesAutoresizingMaskIntoConstraints = false

        content.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: content.topAnchor, constant: 22),
            grid.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            grid.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            grid.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor, constant: -20),
            preloadPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 140),
            zoomPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 140),
        ])
    }

    private func syncFromSettings() {
        let settings = ViewerSettings.shared
        preloadPopup.selectItem(withTag: settings.preloadCount)
        if let idx = ViewerSettings.zoomLevelOptions.firstIndex(where: { abs($0.scale - settings.defaultZoomScale) < 0.01 }) {
            zoomPopup.selectItem(withTag: idx)
        } else {
            zoomPopup.selectItem(withTag: 0)
        }
    }

    @objc private func preloadChanged() {
        guard let item = preloadPopup.selectedItem else { return }
        ViewerSettings.shared.preloadCount = item.tag
    }

    @objc private func defaultZoomChanged() {
        guard let item = zoomPopup.selectedItem else { return }
        let idx = item.tag
        guard ViewerSettings.zoomLevelOptions.indices.contains(idx) else { return }
        ViewerSettings.shared.defaultZoomScale = ViewerSettings.zoomLevelOptions[idx].scale
    }
}
