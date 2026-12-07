import AppKit
import ViewerCore

@MainActor
final class ViewerSettings {
    static let shared = ViewerSettings()

    private enum Keys {
        static let preloadCount = "preloadCount"
        static let defaultZoomLevel = "defaultZoomLevel"
        static let disableFade = "disableFade"
        static let photoTransition = "photoTransition"
        static let autoHideToolbar = "autoHideToolbar"
        static let hdrDisplayEnabled = "hdrDisplayEnabled"
        static let infoOverlayVisible = "infoOverlayVisible"
        static let overlaySlots = "overlaySlots"
    }

    static let preloadRange = 0...10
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
            guard UserDefaults.standard.object(forKey: Keys.preloadCount) != nil else { return 3 }
            let stored = UserDefaults.standard.integer(forKey: Keys.preloadCount)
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

    var photoTransition: PhotoTransition {
        get {
            if let raw = UserDefaults.standard.string(forKey: Keys.photoTransition),
               let parsed = PhotoTransition(rawValue: raw) {
                return parsed
            }
            return UserDefaults.standard.bool(forKey: Keys.disableFade) ? .none : .fade
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: Keys.photoTransition)
            UserDefaults.standard.set(newValue == .none, forKey: Keys.disableFade)
            onSettingsChanged?()
        }
    }

    var autoHideToolbar: Bool {
        get { UserDefaults.standard.bool(forKey: Keys.autoHideToolbar) }
        set {
            UserDefaults.standard.set(newValue, forKey: Keys.autoHideToolbar)
            onSettingsChanged?()
        }
    }

    var hdrDisplayEnabled: Bool {
        get {
            guard UserDefaults.standard.object(forKey: Keys.hdrDisplayEnabled) != nil else { return true }
            return UserDefaults.standard.bool(forKey: Keys.hdrDisplayEnabled)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Keys.hdrDisplayEnabled)
            onSettingsChanged?()
        }
    }

    var infoOverlayVisible: Bool {
        get { UserDefaults.standard.bool(forKey: Keys.infoOverlayVisible) }
        set {
            UserDefaults.standard.set(newValue, forKey: Keys.infoOverlayVisible)
            onSettingsChanged?()
        }
    }

    var overlaySlots: [OverlayField] {
        get {
            guard let raw = UserDefaults.standard.stringArray(forKey: Keys.overlaySlots), !raw.isEmpty else {
                return OverlayField.defaultSlots
            }
            var parsed = raw.prefix(3).map { OverlayField(rawValue: $0) ?? .none }
            while parsed.count < 3 { parsed.append(.none) }
            return parsed
        }
        set {
            var normalized = Array(newValue.prefix(3))
            while normalized.count < 3 { normalized.append(.none) }
            UserDefaults.standard.set(normalized.map(\.rawValue), forKey: Keys.overlaySlots)
            onSettingsChanged?()
        }
    }

    private init() {}
}

@MainActor
final class SettingsWindowController: NSWindowController, NSToolbarDelegate {
    private enum TabID {
        static let general = NSToolbarItem.Identifier("general")
        static let overlay = NSToolbarItem.Identifier("overlay")
    }

    private let tabView = NSTabView()
    private let toolbar = NSToolbar(identifier: "ClearpaneSettingsToolbar")
    private var generalToolbarItem: NSToolbarItem?
    private var overlayToolbarItem: NSToolbarItem?

    // General tab controls
    private let languageLabel = NSTextField(labelWithString: "")
    private let languagePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let languageHint = NSTextField(labelWithString: "")

    private let preloadLabel = NSTextField(labelWithString: "")
    private let preloadPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let preloadHint = NSTextField(labelWithString: "")

    private let zoomLabel = NSTextField(labelWithString: "")
    private let zoomPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let zoomHint = NSTextField(labelWithString: "")

    private let transitionLabel = NSTextField(labelWithString: "")
    private let transitionPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let transitionHint = NSTextField(labelWithString: "")

    private let autoHideCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let autoHideHint = NSTextField(labelWithString: "")

    private let hdrDisplayCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)
    private let hdrDisplayHint = NSTextField(labelWithString: "")

    // Info Overlay tab controls
    private let overlayHint = NSTextField(labelWithString: "")
    private let lineLabels = [
        NSTextField(labelWithString: ""),
        NSTextField(labelWithString: ""),
        NSTextField(labelWithString: ""),
    ]
    private let linePopups = [
        NSPopUpButton(frame: .zero, pullsDown: false),
        NSPopUpButton(frame: .zero, pullsDown: false),
        NSPopUpButton(frame: .zero, pullsDown: false),
    ]
    private let previewTitleLabel = NSTextField(labelWithString: "")
    private let previewBox = NSView()
    private let previewLines = [
        NSTextField(labelWithString: ""),
        NSTextField(labelWithString: ""),
        NSTextField(labelWithString: ""),
    ]

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 510, height: 440),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(calibratedWhite: 0.11, alpha: 1)
        window.toolbarStyle = .preference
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
        generalToolbarItem?.label = L10n.string(.settingsTabGeneral)
        overlayToolbarItem?.label = L10n.string(.settingsTabOverlay)

        languageLabel.stringValue = L10n.string(.settingsLanguageLabel)
        languageHint.stringValue = L10n.string(.settingsLanguageHint)
        rebuildLanguageMenu()

        preloadLabel.stringValue = L10n.string(.settingsPreloadLabel)
        preloadHint.stringValue = L10n.string(.settingsPreloadHint)
        rebuildPreloadMenu()

        zoomLabel.stringValue = L10n.string(.settingsDefaultZoomLabel)
        zoomHint.stringValue = L10n.string(.settingsDefaultZoomHint)

        transitionLabel.stringValue = L10n.string(.settingsTransitionLabel)
        transitionHint.stringValue = L10n.string(.settingsTransitionHint)
        rebuildTransitionMenu()

        autoHideCheckbox.title = L10n.string(.settingsAutoHideToolbarLabel)
        autoHideHint.stringValue = L10n.string(.settingsAutoHideToolbarHint)

        hdrDisplayCheckbox.title = L10n.string(.settingsHDRDisplayLabel)
        hdrDisplayHint.stringValue = L10n.string(.settingsHDRDisplayHint)

        overlayHint.stringValue = L10n.string(.settingsOverlayHint)
        lineLabels[0].stringValue = L10n.string(.settingsOverlayLine1Label)
        lineLabels[1].stringValue = L10n.string(.settingsOverlayLine2Label)
        lineLabels[2].stringValue = L10n.string(.settingsOverlayLine3Label)
        previewTitleLabel.stringValue = L10n.string(.settingsOverlayPreviewLabel)
        rebuildOverlayMenus()

        syncFromSettings()
    }

    func syncFromSettings() {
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

        if let idx = transitionPopup.itemArray.firstIndex(where: { ($0.representedObject as? String) == settings.photoTransition.rawValue }) {
            transitionPopup.selectItem(at: idx)
        } else {
            transitionPopup.selectItem(at: 0)
        }
        autoHideCheckbox.state = settings.autoHideToolbar ? .on : .off
        hdrDisplayCheckbox.state = settings.hdrDisplayEnabled ? .on : .off

        let slots = settings.overlaySlots
        for (idx, popup) in linePopups.enumerated() {
            let field = idx < slots.count ? slots[idx] : .none
            if let itemIdx = popup.itemArray.firstIndex(where: { ($0.representedObject as? String) == field.rawValue }) {
                popup.selectItem(at: itemIdx)
            } else {
                popup.selectItem(at: 0)
            }
        }
        updateOverlayPreview()
    }

    // MARK: - Toolbar

    private func configureToolbar() {
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        toolbar.allowsUserCustomization = false
        toolbar.autosavesConfiguration = false
        toolbar.selectedItemIdentifier = TabID.general
        window?.toolbar = toolbar
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [TabID.general, TabID.overlay]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [TabID.general, TabID.overlay]
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [TabID.general, TabID.overlay]
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.target = self
        item.action = #selector(toolbarTabSelected(_:))
        switch itemIdentifier {
        case TabID.general:
            item.label = L10n.string(.settingsTabGeneral)
            item.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: item.label)
            generalToolbarItem = item
        case TabID.overlay:
            item.label = L10n.string(.settingsTabOverlay)
            item.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: item.label)
            overlayToolbarItem = item
        default:
            return nil
        }
        return item
    }

    @objc private func toolbarTabSelected(_ sender: NSToolbarItem) {
        tabView.selectTabViewItem(withIdentifier: sender.itemIdentifier.rawValue)
    }

    // MARK: - UI Construction

    private func buildUI() {
        guard let content = window?.contentView else { return }
        configureToolbar()

        tabView.tabViewType = .noTabsNoBorder
        tabView.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(tabView)
        NSLayoutConstraint.activate([
            tabView.topAnchor.constraint(equalTo: content.topAnchor),
            tabView.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            tabView.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            tabView.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])

        let generalItem = NSTabViewItem(identifier: TabID.general.rawValue)
        generalItem.view = buildGeneralTabView()
        tabView.addTabViewItem(generalItem)

        let overlayItem = NSTabViewItem(identifier: TabID.overlay.rawValue)
        overlayItem.view = buildOverlayTabView()
        tabView.addTabViewItem(overlayItem)
    }

    private func configureHintLabel(_ label: NSTextField) {
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.lineBreakMode = .byWordWrapping
        label.maximumNumberOfLines = 2
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    private func configureRowLabel(_ label: NSTextField) {
        label.font = .systemFont(ofSize: 13)
        label.alignment = .right
    }

    private func buildGeneralTabView() -> NSView {
        let container = NSView()

        configureRowLabel(languageLabel)
        languagePopup.target = self
        languagePopup.action = #selector(languageChanged)
        configureHintLabel(languageHint)

        configureRowLabel(preloadLabel)
        preloadPopup.target = self
        preloadPopup.action = #selector(preloadChanged)
        configureHintLabel(preloadHint)

        configureRowLabel(zoomLabel)
        for (index, option) in ViewerSettings.zoomLevelOptions.enumerated() {
            zoomPopup.addItem(withTitle: option.title)
            zoomPopup.lastItem?.tag = index
        }
        zoomPopup.target = self
        zoomPopup.action = #selector(defaultZoomChanged)
        configureHintLabel(zoomHint)

        configureRowLabel(transitionLabel)
        transitionPopup.target = self
        transitionPopup.action = #selector(transitionChanged)
        configureHintLabel(transitionHint)

        autoHideCheckbox.font = .systemFont(ofSize: 13)
        autoHideCheckbox.target = self
        autoHideCheckbox.action = #selector(autoHideChanged)
        configureHintLabel(autoHideHint)

        hdrDisplayCheckbox.font = .systemFont(ofSize: 13)
        hdrDisplayCheckbox.target = self
        hdrDisplayCheckbox.action = #selector(hdrDisplayChanged)
        configureHintLabel(hdrDisplayHint)

        let grid = NSGridView(views: [
            [languageLabel, languagePopup],
            [NSView(), languageHint],
            [preloadLabel, preloadPopup],
            [NSView(), preloadHint],
            [zoomLabel, zoomPopup],
            [NSView(), zoomHint],
            [transitionLabel, transitionPopup],
            [NSView(), transitionHint],
            [NSView(), autoHideCheckbox],
            [NSView(), autoHideHint],
            [NSView(), hdrDisplayCheckbox],
            [NSView(), hdrDisplayHint],
        ])
        grid.rowSpacing = 6
        grid.columnSpacing = 12
        grid.setContentHuggingPriority(.required, for: .vertical)
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        grid.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            grid.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            grid.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            grid.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -20),
            languagePopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 190),
            preloadPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 190),
            zoomPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 190),
            transitionPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 190),
        ])
        return container
    }

    private func buildOverlayTabView() -> NSView {
        let container = NSView()

        overlayHint.font = .systemFont(ofSize: 12)
        overlayHint.textColor = .secondaryLabelColor
        overlayHint.lineBreakMode = .byWordWrapping
        overlayHint.maximumNumberOfLines = 2
        overlayHint.translatesAutoresizingMaskIntoConstraints = false

        for (index, popup) in linePopups.enumerated() {
            configureRowLabel(lineLabels[index])
            popup.tag = index
            popup.target = self
            popup.action = #selector(overlaySlotChanged(_:))
        }

        configureRowLabel(previewTitleLabel)

        previewBox.wantsLayer = true
        previewBox.layer?.cornerRadius = 10
        previewBox.layer?.backgroundColor = NSColor(calibratedWhite: 0.06, alpha: 0.92).cgColor
        previewBox.layer?.borderWidth = 1
        previewBox.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
        previewBox.translatesAutoresizingMaskIntoConstraints = false

        previewLines[0].font = .systemFont(ofSize: 12.5, weight: .semibold)
        previewLines[0].textColor = .white
        for idx in 1..<3 {
            previewLines[idx].font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
            previewLines[idx].textColor = NSColor.white.withAlphaComponent(0.82)
        }
        for line in previewLines {
            line.lineBreakMode = .byTruncatingTail
        }

        let previewStack = NSStackView(views: previewLines)
        previewStack.orientation = .vertical
        previewStack.alignment = .leading
        previewStack.spacing = 3
        previewStack.translatesAutoresizingMaskIntoConstraints = false
        previewBox.addSubview(previewStack)
        NSLayoutConstraint.activate([
            previewStack.topAnchor.constraint(equalTo: previewBox.topAnchor, constant: 10),
            previewStack.bottomAnchor.constraint(equalTo: previewBox.bottomAnchor, constant: -10),
            previewStack.leadingAnchor.constraint(equalTo: previewBox.leadingAnchor, constant: 12),
            previewStack.trailingAnchor.constraint(equalTo: previewBox.trailingAnchor, constant: -12),
            previewBox.widthAnchor.constraint(greaterThanOrEqualToConstant: 260),
        ])

        let grid = NSGridView(views: [
            [lineLabels[0], linePopups[0]],
            [lineLabels[1], linePopups[1]],
            [lineLabels[2], linePopups[2]],
            [previewTitleLabel, previewBox],
        ])
        grid.rowSpacing = 12
        grid.columnSpacing = 12
        grid.setContentHuggingPriority(.required, for: .vertical)
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).xPlacement = .leading
        grid.row(at: 3).yPlacement = .top
        grid.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(overlayHint)
        container.addSubview(grid)
        NSLayoutConstraint.activate([
            overlayHint.topAnchor.constraint(equalTo: container.topAnchor, constant: 20),
            overlayHint.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            overlayHint.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),

            grid.topAnchor.constraint(equalTo: overlayHint.bottomAnchor, constant: 16),
            grid.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 24),
            grid.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -24),
            grid.bottomAnchor.constraint(lessThanOrEqualTo: container.bottomAnchor, constant: -20),

            linePopups[0].widthAnchor.constraint(greaterThanOrEqualToConstant: 210),
            linePopups[1].widthAnchor.constraint(greaterThanOrEqualToConstant: 210),
            linePopups[2].widthAnchor.constraint(greaterThanOrEqualToConstant: 210),
        ])
        return container
    }

    // MARK: - Menu Builders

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

    private func rebuildTransitionMenu() {
        transitionPopup.removeAllItems()
        for transition in PhotoTransition.allCases {
            transitionPopup.addItem(withTitle: L10n.string(transition.localizedTitleKey))
            transitionPopup.lastItem?.representedObject = transition.rawValue
        }
    }

    private func rebuildOverlayMenus() {
        for popup in linePopups {
            popup.removeAllItems()
            for field in OverlayField.allCases {
                popup.addItem(withTitle: L10n.string(field.localizedTitleKey))
                popup.lastItem?.representedObject = field.rawValue
            }
        }
    }

    private func updateOverlayPreview() {
        let lines = PhotoMetadata.sample.lines(for: ViewerSettings.shared.overlaySlots)
        for (idx, label) in previewLines.enumerated() {
            if idx < lines.count {
                label.stringValue = lines[idx]
                label.isHidden = false
            } else {
                label.stringValue = ""
                label.isHidden = true
            }
        }
        previewBox.isHidden = lines.isEmpty
    }

    // MARK: - Actions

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

    @objc private func transitionChanged() {
        guard let raw = transitionPopup.selectedItem?.representedObject as? String,
              let transition = PhotoTransition(rawValue: raw) else { return }
        ViewerSettings.shared.photoTransition = transition
    }

    @objc private func autoHideChanged() {
        ViewerSettings.shared.autoHideToolbar = autoHideCheckbox.state == .on
    }

    @objc private func hdrDisplayChanged() {
        ViewerSettings.shared.hdrDisplayEnabled = hdrDisplayCheckbox.state == .on
    }

    @objc private func overlaySlotChanged(_ sender: NSPopUpButton) {
        let idx = sender.tag
        guard idx >= 0, idx < 3,
              let raw = sender.selectedItem?.representedObject as? String,
              let field = OverlayField(rawValue: raw) else { return }
        var slots = ViewerSettings.shared.overlaySlots
        slots[idx] = field
        ViewerSettings.shared.overlaySlots = slots
        updateOverlayPreview()
    }
}
