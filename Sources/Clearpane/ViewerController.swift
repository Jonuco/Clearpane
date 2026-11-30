import AppKit
import UniformTypeIdentifiers
import ViewerCore

@MainActor
final class ViewerController: NSWindowController {
    let canvas = PhotoCanvas(frame: .zero)
    private var index: FolderIndex?
    private let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        queue.name = "Clearpane.CPUDecoder"
        return queue
    }()
    private var generation = 0
    private var detailRequest = 0
    private var detailOperation: Operation?
    private var preloadCache: [URL: DecodedImage] = [:]
    private var preloadOperations: [URL: Operation] = [:]
    private var settingsController: SettingsWindowController?
    private var photoStatus = ""
    private let status = NSTextField(labelWithString: L10n.string(.statusNoPhotoSelected))
    private let count = NSTextField(labelWithString: "—")
    private var openButton: NSButton!
    private var previousButton: NSButton!
    private var nextButton: NSButton!
    private var fadeButton: NSButton!
    private var fullScreenButton: NSButton!
    private var settingsButton: NSButton!
    private let zoomOverlay = ZoomOverlayView(frame: .zero)
    private let minimap = MinimapView(frame: .zero)
    private var fadeEnabled: Bool {
        get { !UserDefaults.standard.bool(forKey: "disableFade") }
        set { UserDefaults.standard.set(!newValue, forKey: "disableFade") }
    }
    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Clearpane"
        window.minSize = NSSize(width: 540, height: 360)
        window.backgroundColor = NSColor(calibratedWhite: 0.055, alpha: 1)
        window.appearance = NSAppearance(named: .darkAqua)
        window.collectionBehavior = [.fullScreenPrimary]
        window.isReleasedWhenClosed = false
        super.init(window: window)
        buildContent()
        canvas.onOpen = { [weak self] in self?.open($0) }
        canvas.onNavigate = { [weak self] in self?.navigate($0) }
        canvas.onFullScreen = { [weak self] in self?.toggleFullScreen() }
        canvas.onZoomChanged = { [weak self] in self?.zoomChanged($0) }
        canvas.onViewportChanged = { [weak self] in self?.updateZoomUI() }
        canvas.onDefaultZoomScale = { ViewerSettings.shared.defaultZoomScale }
        zoomOverlay.onZoomIn = { [weak self] in self?.zoomIn() }
        zoomOverlay.onZoomOut = { [weak self] in self?.zoomOut() }
        zoomOverlay.onResetZoom = { [weak self] in self?.resetZoom() }
        minimap.onPanToNormalizedCenter = { [weak self] in self?.canvas.panToNormalizedCenter($0) }
        ViewerSettings.shared.onSettingsChanged = { [weak self] in self?.schedulePreload() }
        window.center()
        window.makeFirstResponder(canvas)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unsupported") }
    private func button(_ symbol: String, _ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: title)!, target: self, action: action)
        button.bezelStyle = .texturedRounded
        button.toolTip = title
        button.setAccessibilityLabel(title)
        return button
    }
    private func buildContent() {
        guard let content = window?.contentView else { return }
        openButton = button("folder", L10n.string(.toolbarOpenPhotoTooltip), #selector(openPanel))
        previousButton = button("chevron.left", L10n.string(.toolbarPreviousPhotoTooltip), #selector(previousPhoto))
        nextButton = button("chevron.right", L10n.string(.toolbarNextPhotoTooltip), #selector(nextPhoto))
        fadeButton = button("circle.lefthalf.filled", L10n.string(.toolbarToggleFadeTooltip), #selector(toggleFade))
        fadeButton.setButtonType(.toggle)
        fadeButton.state = fadeEnabled ? .on : .off
        fullScreenButton = button("arrow.up.left.and.arrow.down.right", L10n.string(.toolbarFullScreenTooltip), #selector(toggleFullScreen))
        settingsButton = button("gearshape", L10n.string(.toolbarSettingsTooltip), #selector(openSettings))
        status.font = .systemFont(ofSize: 11)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingMiddle
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        count.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        count.textColor = .secondaryLabelColor
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        let bar = NSStackView(views: [openButton, previousButton, nextButton, count, status, fadeButton, fullScreenButton, settingsButton])
        bar.orientation = .horizontal; bar.spacing = 10
        zoomOverlay.isHidden = true
        minimap.isHidden = true
        [canvas, zoomOverlay, minimap, bar].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; content.addSubview($0) }
        NSLayoutConstraint.activate([
            canvas.leadingAnchor.constraint(equalTo: content.leadingAnchor), canvas.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            canvas.topAnchor.constraint(equalTo: content.topAnchor), canvas.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -8),
            zoomOverlay.centerXAnchor.constraint(equalTo: canvas.centerXAnchor),
            zoomOverlay.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -18),
            minimap.trailingAnchor.constraint(equalTo: canvas.trailingAnchor, constant: -16),
            minimap.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -16),
            minimap.widthAnchor.constraint(equalToConstant: 160),
            minimap.heightAnchor.constraint(equalToConstant: 116),
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 14),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -14),
            bar.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10), bar.heightAnchor.constraint(equalToConstant: 28)
        ])
        updateControls()
    }
    @objc func openPanel() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        panel.allowedContentTypes = FolderIndex.extensions.compactMap { UTType(filenameExtension: $0) }
        panel.message = L10n.string(.openPanelMessage)
        if let url = index?.current { panel.directoryURL = url.deletingLastPathComponent() }
        panel.beginSheetModal(for: window!) { [weak self] response in
            if response == .OK, let url = panel.url { self?.open(url) }
        }
    }
    func open(_ url: URL) {
        showWindow(nil); window?.makeKeyAndOrderFront(nil)
        generation += 1
        let request = generation
        queue.cancelAllOperations()
        preloadOperations.removeAll()
        preloadCache.removeAll()
        canvas.prepareForLoading()
        index = nil; updateControls(); status.stringValue = L10n.string(.statusReadingFolder)
        queue.addOperation { [weak self] in
            let result = Result { try FolderIndex(opening: url) }
            Task { @MainActor [weak self] in
                guard let self, self.generation == request else { return }
                switch result {
                case .success(let folder): self.index = folder; self.load()
                case .failure(let error): self.canvas.showError(error.localizedDescription); self.status.stringValue = L10n.string(.statusCannotOpenFolder)
                }
                self.updateControls()
            }
        }
    }
    func navigate(_ offset: Int) {
        guard var folder = index else { return }
        let old = folder.position
        folder.move(offset)
        guard old != folder.position else { return }
        index = folder; load()
    }
    private func load() {
        guard let folder = index else { return }
        generation += 1
        let request = generation, url = folder.current
        queue.cancelAllOperations()
        preloadOperations.removeAll()
        canvas.prepareForLoading()
        updateControls()
        window?.title = "\(url.lastPathComponent) — Clearpane"
        window?.representedURL = url
        if let cached = preloadCache.removeValue(forKey: url) {
            presentDecoded(cached, url: url)
            schedulePreload()
            return
        }
        status.stringValue = L10n.format(.statusLoadingFileFormat, url.lastPathComponent)
        let op = BlockOperation { [weak self] in
            let result = autoreleasepool { Result { try ImageDecoder.decode(url) } }
            Task { @MainActor [weak self] in
                guard let self, self.generation == request else { return }
                switch result {
                case .success(let decoded):
                    self.presentDecoded(decoded, url: url)
                    self.schedulePreload()
                case .failure(let error):
                    self.canvas.showError("\(url.lastPathComponent)\n\(error.localizedDescription)")
                    self.status.stringValue = L10n.format(.statusCannotDecodeFileFormat, url.lastPathComponent)
                }
                self.window?.makeFirstResponder(self.canvas)
            }
        }
        op.queuePriority = .veryHigh
        queue.addOperation(op)
    }
    private func presentDecoded(_ decoded: DecodedImage, url: URL) {
        let fade = fadeEnabled && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        canvas.show(decoded.image, originalSize: CGSize(width: decoded.originalWidth, height: decoded.originalHeight), fade: fade)
        canvas.setAccessibilityLabel(url.lastPathComponent)
        photoStatus = "\(url.lastPathComponent)  ·  \(decoded.originalWidth) × \(decoded.originalHeight)"
        status.stringValue = photoStatus
        updateZoomUI()
        window?.makeFirstResponder(canvas)
    }
    private func preloadWindowURLs() -> [URL] {
        guard let folder = index else { return [] }
        let count = ViewerSettings.shared.preloadCount
        let start = folder.position + 1
        let end = min(folder.files.count, start + count)
        guard start < end else { return [] }
        return Array(folder.files[start..<end])
    }
    private func schedulePreload() {
        let targets = preloadWindowURLs()
        let targetSet = Set(targets)
        preloadCache = preloadCache.filter { targetSet.contains($0.key) }
        for (url, op) in preloadOperations where !targetSet.contains(url) {
            op.cancel()
            preloadOperations.removeValue(forKey: url)
        }
        let currentGen = generation
        for targetURL in targets where preloadCache[targetURL] == nil && preloadOperations[targetURL] == nil {
            let op = BlockOperation()
            op.queuePriority = .low
            op.addExecutionBlock { [weak self, weak op] in
                guard op?.isCancelled == false else { return }
                let decoded = autoreleasepool { try? ImageDecoder.decode(targetURL) }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.preloadOperations.removeValue(forKey: targetURL)
                    guard self.generation == currentGen,
                          let decoded,
                          self.preloadWindowURLs().contains(targetURL) else { return }
                    self.preloadCache[targetURL] = decoded
                }
            }
            preloadOperations[targetURL] = op
            queue.addOperation(op)
        }
    }
    private func updateZoomUI() {
        let zoomed = canvas.isZoomed
        zoomOverlay.isHidden = !zoomed
        minimap.isHidden = !zoomed || canvas.displayImage == nil
        if zoomed {
            let pct = Int((canvas.zoomScale * 100).rounded())
            let suffix = detailOperation != nil ? L10n.format(.statusDetailLoadingSuffixFormat, pct) : "\(pct)%"
            status.stringValue = photoStatus + "  ·  " + suffix
            zoomOverlay.update(zoomScale: canvas.zoomScale, canZoomOut: canvas.canZoomOut, canZoomIn: canvas.canZoomIn)
            minimap.update(image: canvas.displayImage, visibleRect: canvas.normalizedVisibleRect)
        } else {
            status.stringValue = photoStatus.isEmpty ? status.stringValue : photoStatus
        }
    }
    private func zoomChanged(_ zoomed: Bool) {
        detailRequest += 1
        detailOperation?.cancel()
        detailOperation = nil
        updateZoomUI()
        guard zoomed, canvas.needsFullResolution, let url = index?.current else { return }
        let request = detailRequest, imageRequest = generation
        updateZoomUI()
        let operation = BlockOperation { [weak self] in
            let result = autoreleasepool { Result { try ImageDecoder.decode(url, maximumDimension: nil) } }
            Task { @MainActor [weak self] in
                guard let self, self.generation == imageRequest, self.detailRequest == request else { return }
                self.detailOperation = nil
                switch result {
                case .success(let decoded):
                    if self.canvas.showDetail(decoded.image) {
                        self.updateZoomUI()
                    } else {
                        self.canvas.resetZoom()
                        self.status.stringValue = L10n.string(.statusPhotoChangedDetailError)
                    }
                case .failure(let error):
                    self.canvas.resetZoom()
                    self.status.stringValue = L10n.format(.statusCannotLoadDetailFormat, error.localizedDescription)
                }
            }
        }
        operation.queuePriority = .veryHigh
        detailOperation = operation
        queue.addOperation(operation)
    }
    private func updateControls() {
        previousButton.isEnabled = (index?.position ?? 0) > 0
        nextButton.isEnabled = index.map { $0.position < $0.files.count - 1 } ?? false
        count.stringValue = index.map { "\($0.position + 1) / \($0.files.count)" } ?? "—"
    }
    @objc func previousPhoto() { navigate(-1) }
    @objc func nextPhoto() { navigate(1) }
    @objc func toggleFullScreen() { window?.toggleFullScreen(nil) }
    @objc func toggleFade() {
        fadeEnabled.toggle()
        fadeButton.state = fadeEnabled ? .on : .off
        if !fadeEnabled { canvas.stopAnimation() }
    }
    @objc func openSettings() {
        if settingsController == nil {
            settingsController = SettingsWindowController()
        }
        settingsController?.showSettings()
    }
    func applyLocalization() {
        let buttonMappings: [(NSButton, L10n.Key)] = [
            (openButton, .toolbarOpenPhotoTooltip),
            (previousButton, .toolbarPreviousPhotoTooltip),
            (nextButton, .toolbarNextPhotoTooltip),
            (fadeButton, .toolbarToggleFadeTooltip),
            (fullScreenButton, .toolbarFullScreenTooltip),
            (settingsButton, .toolbarSettingsTooltip),
        ]
        for (btn, key) in buttonMappings {
            let title = L10n.string(key)
            btn.toolTip = title
            btn.setAccessibilityLabel(title)
        }
        if index == nil && photoStatus.isEmpty {
            status.stringValue = L10n.string(.statusNoPhotoSelected)
        } else {
            updateZoomUI()
        }
        canvas.applyLocalization()
        zoomOverlay.applyLocalization()
        minimap.applyLocalization()
        settingsController?.applyLocalization()
    }
    @objc func zoomIn() { canvas.zoomIn() }
    @objc func zoomOut() { canvas.zoomOut() }
    @objc func resetZoom() { canvas.resetZoom() }
    @objc func zoomActualSize() { canvas.setZoom(scale: 1.0) }
    @objc func zoomDefaultLevel() { canvas.setZoom(scale: ViewerSettings.shared.defaultZoomScale) }
}
