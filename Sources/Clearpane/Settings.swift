import AppKit
import ViewerCore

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
    var onLanguageChanged: (() -> Void)?

    var languageOverride: AppLanguage? {
        get { AppLanguage.fromStoredCode(UserDefaults.standard.string(forKey: L10n.defaultsKey)) }
        set {
            if let newValue {
                UserDefaults.standard.set(newValue.rawValue, forKey: L10n.defaultsKey)
            } else {
                UserDefaults.standard.set("system", forKey: L10n.defaultsKey)
            }
            onLanguageChanged?()
        }
    }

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
    private let languageLabel = NSTextField(labelWithString: "")
    private let languagePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let languageHint = NSTextField(labelWithString: "")

    private let preloadLabel = NSTextField(labelWithString: "")
    private let preloadPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let preloadHint = NSTextField(labelWithString: "")

    private let zoomLabel = NSTextField(labelWithString: "")
    private let zoomPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let zoomHint = NSTextField(labelWithString: "")

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 275),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(calibratedWhite: 0.11, alpha: 1)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildUI()
        applyLocalization()
        syncFromSettings()
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unsupported") }

    func showSettings() {
        applyLocalization()
        syncFromSettings()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func applyLocalization() {
        window?.title = L10n.string(.settingsTitle)

        languageLabel.stringValue = L10n.string(.settingsLanguageLabel)
        languageHint.stringValue = L10n.string(.settingsLanguageHint)
        rebuildLanguageMenu()

        preloadLabel.stringValue = L10n.string(.settingsPreloadLabel)
        preloadHint.stringValue = L10n.string(.settingsPreloadHint)
        rebuildPreloadMenu()

        zoomLabel.stringValue = L10n.string(.settingsDefaultZoomLabel)
        zoomHint.stringValue = L10n.string(.settingsDefaultZoomHint)

        syncFromSettings()
    }

    private func buildUI() {
        guard let content = window?.contentView else { return }

        languageLabel.font = .systemFont(ofSize: 13)
        languageLabel.alignment = .right
        languagePopup.target = self
        languagePopup.action = #selector(languageChanged)

        languageHint.font = .systemFont(ofSize: 11)
        languageHint.textColor = .secondaryLabelColor
        languageHint.lineBreakMode = .byWordWrapping
        languageHint.maximumNumberOfLines = 2

        preloadLabel.font = .systemFont(ofSize: 13)
        preloadLabel.alignment = .right
        preloadPopup.target = self
        preloadPopup.action = #selector(preloadChanged)

        preloadHint.font = .systemFont(ofSize: 11)
        preloadHint.textColor = .secondaryLabelColor
        preloadHint.lineBreakMode = .byWordWrapping
        preloadHint.maximumNumberOfLines = 2

        zoomLabel.font = .systemFont(ofSize: 13)
        zoomLabel.alignment = .right

        for (index, option) in ViewerSettings.zoomLevelOptions.enumerated() {
            zoomPopup.addItem(withTitle: option.title)
            zoomPopup.lastItem?.tag = index
        }
        zoomPopup.target = self
        zoomPopup.action = #selector(defaultZoomChanged)

        zoomHint.font = .systemFont(ofSize: 11)
        zoomHint.textColor = .secondaryLabelColor
        zoomHint.lineBreakMode = .byWordWrapping
        zoomHint.maximumNumberOfLines = 2

        let grid = NSGridView(views: [
            [languageLabel, languagePopup],
            [NSView(), languageHint],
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
            languagePopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 180),
            preloadPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 180),
            zoomPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 180),
        ])
    }

    private func rebuildLanguageMenu() {
        languagePopup.removeAllItems()
        let resolvedSystem = AppLanguage.resolve()
        let systemTitle = L10n.format(.settingsLanguageSystemFormat, resolvedSystem.code)
        languagePopup.addItem(withTitle: systemTitle)
        languagePopup.lastItem?.representedObject = "system"

        languagePopup.menu?.addItem(.separator())

        for lang in AppLanguage.allCases {
            languagePopup.addItem(withTitle: lang.displayName)
            languagePopup.lastItem?.representedObject = lang.rawValue
        }
    }

    private func rebuildPreloadMenu() {
        preloadPopup.removeAllItems()
        for count in ViewerSettings.preloadRange {
            preloadPopup.addItem(withTitle: L10n.preloadPhotosCount(count))
            preloadPopup.lastItem?.tag = count
        }
    }

    private func syncFromSettings() {
        let settings = ViewerSettings.shared
        let targetCode = settings.languageOverride?.rawValue ?? "system"
        if let idx = languagePopup.itemArray.firstIndex(where: { ($0.representedObject as? String) == targetCode }) {
            languagePopup.selectItem(at: idx)
        } else {
            languagePopup.selectItem(at: 0)
        }

        preloadPopup.selectItem(withTag: settings.preloadCount)
        if let idx = ViewerSettings.zoomLevelOptions.firstIndex(where: { abs($0.scale - settings.defaultZoomScale) < 0.01 }) {
            zoomPopup.selectItem(at: idx)
        } else {
            zoomPopup.selectItem(withTag: 0)
        }
    }

    @objc private func languageChanged() {
        guard let item = languagePopup.selectedItem,
              let code = item.representedObject as? String else { return }
        ViewerSettings.shared.languageOverride = AppLanguage.fromStoredCode(code)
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
