import AppKit
import UniformTypeIdentifiers
import ViewerCore

@MainActor
final class ViewerController: NSWindowController, NSMenuItemValidation, NSWindowDelegate {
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
    private var currentMetadata: PhotoMetadata?

    private let status = NSTextField(labelWithString: L10n.string(.statusNoPhotoSelected))
    private let count = NSTextField(labelWithString: "—")
    private var openButton: NSButton!
    private var revealInFinderButton: NSButton!
    private var previousButton: NSButton!
    private var nextButton: NSButton!
    private var infoButton: NSButton!
    private var fullScreenButton: NSButton!
    private var settingsButton: NSButton!

    private let toolbarContainer = NSVisualEffectView(frame: .zero)
    private var canvasBottomToBarConstraint: NSLayoutConstraint!
    private var canvasBottomToContentConstraint: NSLayoutConstraint!

    private let zoomOverlay = ZoomOverlayView(frame: .zero)
    private let minimap = MinimapView(frame: .zero)
    private let infoOverlay = InfoOverlayView(frame: .zero)
    private let loadingIndicator = LoadingIndicatorView(frame: .zero)

    nonisolated(unsafe) private var mouseMonitor: Any?
    nonisolated(unsafe) private var screenObservers: [NSObjectProtocol] = []
    nonisolated(unsafe) private var toolbarHideTimer: Timer?
    private var copyStatusTimer: Timer?
    private var lastMouseLocation: CGPoint?
    private var toolbarAutoHideActive = false
    private var isFullScreen = false
    private var lastNavigationDirection = 1
    private var shouldAutoHideToolbar: Bool { ViewerSettings.shared.autoHideToolbar && isFullScreen }

    init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Clearpane"
        window.minSize = NSSize(width: 540, height: 360)
        window.backgroundColor = NSColor(calibratedWhite: 0.055, alpha: 1)
        window.appearance = NSAppearance(named: .darkAqua)
        window.collectionBehavior = [.fullScreenPrimary]
        window.isReleasedWhenClosed = false
        window.acceptsMouseMovedEvents = true
        super.init(window: window)
        window.delegate = self
        buildContent()
        setupCanvasCallbacks()
        setupMouseMonitor()
        setupScreenObservers()
        canvas.hdrDisplayEnabled = ViewerSettings.shared.hdrDisplayEnabled
        ViewerSettings.shared.onSettingsChanged = { [weak self] in
            self?.handleSettingsChanged()
        }
        applyToolbarAutoHideMode(initial: true)
        updateInfoOverlay()
        window.center()
        window.makeFirstResponder(canvas)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unsupported") }

    deinit {
        if let mouseMonitor { NSEvent.removeMonitor(mouseMonitor) }
        for obs in screenObservers { NotificationCenter.default.removeObserver(obs) }
        toolbarHideTimer?.invalidate()
    }

    func windowWillClose(_ notification: Notification) {
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
        for obs in screenObservers { NotificationCenter.default.removeObserver(obs) }
        screenObservers.removeAll()
        toolbarHideTimer?.invalidate()
        toolbarHideTimer = nil
        copyStatusTimer?.invalidate()
        copyStatusTimer = nil
    }

    func windowWillEnterFullScreen(_ notification: Notification) {
        isFullScreen = true
        applyToolbarAutoHideMode(initial: false)
    }

    func windowDidEnterFullScreen(_ notification: Notification) {
        isFullScreen = true
        applyToolbarAutoHideMode(initial: false)
    }

    func windowWillExitFullScreen(_ notification: Notification) {
        isFullScreen = false
        applyToolbarAutoHideMode(initial: false)
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        isFullScreen = false
        applyToolbarAutoHideMode(initial: false)
    }

    private func setupCanvasCallbacks() {
        canvas.onOpen = { [weak self] in self?.open($0) }
        canvas.onNavigate = { [weak self] in self?.navigate($0) }
        canvas.onFullScreen = { [weak self] in self?.toggleFullScreen() }
        canvas.onZoomChanged = { [weak self] in self?.zoomChanged($0) }
        canvas.onViewportChanged = { [weak self] in self?.updateZoomUI() }
        canvas.onDefaultZoomScale = { ViewerSettings.shared.defaultZoomScale }
        canvas.onToggleInfoOverlay = { [weak self] in self?.toggleInfoOverlay() }
        canvas.onCopyImage = { [weak self] in self?.copyImage() }
        canvas.onRevealInFinder = { [weak self] in self?.revealInFinder() }
        canvas.isInfoOverlayVisible = { ViewerSettings.shared.infoOverlayVisible }
        zoomOverlay.onZoomIn = { [weak self] in self?.zoomIn() }
        zoomOverlay.onZoomOut = { [weak self] in self?.zoomOut() }
        zoomOverlay.onResetZoom = { [weak self] in self?.resetZoom() }
        minimap.onPanToNormalizedCenter = { [weak self] in self?.canvas.panToNormalizedCenter($0) }
    }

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
        revealInFinderButton = button("arrow.up.forward.square", L10n.string(.toolbarRevealInFinderTooltip), #selector(revealInFinder))
        previousButton = button("chevron.left", L10n.string(.toolbarPreviousPhotoTooltip), #selector(previousPhoto))
        nextButton = button("chevron.right", L10n.string(.toolbarNextPhotoTooltip), #selector(nextPhoto))

        infoButton = button("info.circle", L10n.string(.toolbarInfoOverlayTooltip), #selector(toggleInfoOverlay))
        infoButton.setButtonType(.toggle)
        infoButton.state = ViewerSettings.shared.infoOverlayVisible ? .on : .off

        fullScreenButton = button("arrow.up.left.and.arrow.down.right", L10n.string(.toolbarFullScreenTooltip), #selector(toggleFullScreen))
        settingsButton = button("gearshape", L10n.string(.toolbarSettingsTooltip), #selector(openSettings))

        status.font = .systemFont(ofSize: 11)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingMiddle
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentHuggingPriority(.init(1), for: .horizontal)

        count.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        count.textColor = .secondaryLabelColor
        count.setContentCompressionResistancePriority(.required, for: .horizontal)

        let bar = NSStackView(views: [
            openButton,
            revealInFinderButton,
            previousButton,
            nextButton,
            count,
            status,
            infoButton,
            fullScreenButton,
            settingsButton,
        ])
        bar.orientation = .horizontal
        bar.alignment = .centerY
        bar.spacing = 10
        bar.translatesAutoresizingMaskIntoConstraints = false

        toolbarContainer.material = .windowBackground
        toolbarContainer.blendingMode = .withinWindow
        toolbarContainer.state = .active
        toolbarContainer.wantsLayer = true
        toolbarContainer.addSubview(bar)

        zoomOverlay.isHidden = true
        minimap.isHidden = true
        infoOverlay.isHidden = true

        [canvas, infoOverlay, loadingIndicator, zoomOverlay, minimap, toolbarContainer].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview($0)
        }

        canvasBottomToBarConstraint = canvas.bottomAnchor.constraint(equalTo: toolbarContainer.topAnchor)
        canvasBottomToContentConstraint = canvas.bottomAnchor.constraint(equalTo: content.bottomAnchor)

        NSLayoutConstraint.activate([
            canvas.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            canvas.topAnchor.constraint(equalTo: content.topAnchor),
            canvasBottomToBarConstraint,

            infoOverlay.topAnchor.constraint(equalTo: canvas.topAnchor, constant: 16),
            infoOverlay.leadingAnchor.constraint(equalTo: canvas.leadingAnchor, constant: 16),

            loadingIndicator.centerXAnchor.constraint(equalTo: canvas.centerXAnchor),
            loadingIndicator.centerYAnchor.constraint(equalTo: canvas.centerYAnchor),

            zoomOverlay.centerXAnchor.constraint(equalTo: canvas.centerXAnchor),
            zoomOverlay.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -18),

            minimap.trailingAnchor.constraint(equalTo: canvas.trailingAnchor, constant: -16),
            minimap.bottomAnchor.constraint(equalTo: canvas.bottomAnchor, constant: -16),
            minimap.widthAnchor.constraint(equalToConstant: 160),
            minimap.heightAnchor.constraint(equalToConstant: 116),

            toolbarContainer.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            toolbarContainer.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            toolbarContainer.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            toolbarContainer.heightAnchor.constraint(equalToConstant: 44),

            bar.leadingAnchor.constraint(equalTo: toolbarContainer.leadingAnchor, constant: 14),
            bar.trailingAnchor.constraint(equalTo: toolbarContainer.trailingAnchor, constant: -14),
            bar.centerYAnchor.constraint(equalTo: toolbarContainer.centerYAnchor),
            bar.heightAnchor.constraint(equalToConstant: 28),
        ])

        updateControls()
    }

    // MARK: - Settings & Toolbar Auto-Hide

    private func handleSettingsChanged() {
        schedulePreload()
        updateInfoOverlay()
        applyToolbarAutoHideMode(initial: false)
        canvas.hdrDisplayEnabled = ViewerSettings.shared.hdrDisplayEnabled
        if ViewerSettings.shared.photoTransition == .none {
            canvas.stopAnimation()
        }
    }

    private func setupScreenObservers() {
        guard let window else { return }
        let center = NotificationCenter.default
        screenObservers.append(
            center.addObserver(forName: NSWindow.didChangeScreenNotification, object: window, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.canvas.updateDynamicRange()
                    self?.canvas.needsDisplay = true
                }
            }
        )
        screenObservers.append(
            center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.canvas.updateDynamicRange()
                    self?.canvas.needsDisplay = true
                }
            }
        )
    }

    private func setupMouseMonitor() {
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] event in
            guard let self, let window = self.window, event.window === window else { return event }
            let loc = event.locationInWindow
            let moved: Bool
            if let last = self.lastMouseLocation {
                moved = hypot(loc.x - last.x, loc.y - last.y) >= 2.0
            } else {
                moved = true
            }
            if moved {
                self.lastMouseLocation = loc
                if self.shouldAutoHideToolbar {
                    self.revealToolbarTemporarily()
                }
            }
            return event
        }
    }

    private func applyToolbarAutoHideMode(initial: Bool) {
        let autoHide = shouldAutoHideToolbar
        guard initial || autoHide != toolbarAutoHideActive else { return }
        toolbarAutoHideActive = autoHide

        if autoHide {
            canvasBottomToBarConstraint.isActive = false
            canvasBottomToContentConstraint.isActive = true
            toolbarContainer.material = .hudWindow
            toolbarContainer.layer?.borderWidth = 0.5
            toolbarContainer.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
            if initial {
                toolbarContainer.alphaValue = 0
                toolbarContainer.isHidden = true
            } else {
                revealToolbarTemporarily()
            }
        } else {
            toolbarHideTimer?.invalidate()
            toolbarHideTimer = nil
            canvasBottomToContentConstraint.isActive = false
            canvasBottomToBarConstraint.isActive = true
            toolbarContainer.material = .windowBackground
            toolbarContainer.layer?.borderWidth = 0
            toolbarContainer.isHidden = false
            toolbarContainer.alphaValue = 1
        }
    }

    private func revealToolbarTemporarily() {
        guard shouldAutoHideToolbar else { return }
        toolbarHideTimer?.invalidate()
        toolbarContainer.isHidden = false
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion {
            toolbarContainer.alphaValue = 1
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                toolbarContainer.animator().alphaValue = 1
            }
        }
        scheduleToolbarHide()
    }

    private func scheduleToolbarHide() {
        toolbarHideTimer?.invalidate()
        let timer = Timer(timeInterval: 2.2, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.hideToolbarIfAppropriate()
            }
        }
        toolbarHideTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func hideToolbarIfAppropriate() {
        guard shouldAutoHideToolbar, let window else { return }
        let locInWindow = window.mouseLocationOutsideOfEventStream
        let locInBar = toolbarContainer.convert(locInWindow, from: nil)
        if toolbarContainer.bounds.contains(locInBar) {
            scheduleToolbarHide()
            return
        }
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduceMotion {
            toolbarContainer.alphaValue = 0
            toolbarContainer.isHidden = true
        } else {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                toolbarContainer.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.shouldAutoHideToolbar, self.toolbarContainer.alphaValue == 0 else { return }
                    self.toolbarContainer.isHidden = true
                }
            })
        }
    }

    // MARK: - Loading & Navigation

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
        lastNavigationDirection = 1
        let request = generation
        queue.cancelAllOperations()
        preloadOperations.removeAll()
        preloadCache.removeAll()
        canvas.prepareForLoading()
        loadingIndicator.startLoading()
        currentMetadata = nil
        updateInfoOverlay()
        index = nil; updateControls(); status.stringValue = L10n.string(.statusReadingFolder)
        queue.addOperation { [weak self] in
            let result = Result { try FolderIndex(opening: url) }
            Task { @MainActor [weak self] in
                guard let self, self.generation == request else { return }
                switch result {
                case .success(let folder):
                    self.index = folder
                    self.load()
                case .failure(let error):
                    self.loadingIndicator.stopLoading()
                    self.canvas.showError(error.localizedDescription)
                    self.status.stringValue = L10n.string(.statusCannotOpenFolder)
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
        lastNavigationDirection = offset >= 0 ? 1 : -1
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
        loadingIndicator.startLoading()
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
                    self.loadingIndicator.stopLoading()
                    self.currentMetadata = nil
                    self.updateInfoOverlay()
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
        loadingIndicator.stopLoading()
        let transition: PhotoTransition = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? .none
            : ViewerSettings.shared.photoTransition
        canvas.show(
            decoded.image,
            originalSize: CGSize(width: decoded.originalWidth, height: decoded.originalHeight),
            isHDR: decoded.isHDR,
            contentHeadroom: decoded.contentHeadroom,
            transition: transition,
            direction: lastNavigationDirection
        )
        canvas.setAccessibilityLabel(url.lastPathComponent)
        currentMetadata = decoded.metadata
        updateInfoOverlay()
        let hdrTag = decoded.isHDR ? "  ·  HDR" : ""
        photoStatus = "\(url.lastPathComponent)  ·  \(decoded.originalWidth) × \(decoded.originalHeight)\(hdrTag)"
        status.stringValue = photoStatus
        updateZoomUI()
        window?.makeFirstResponder(canvas)
    }

    private func updateInfoOverlay() {
        let visible = ViewerSettings.shared.infoOverlayVisible
        infoButton.state = visible ? .on : .off
        if visible, let metadata = currentMetadata {
            infoOverlay.update(lines: metadata.lines(for: ViewerSettings.shared.overlaySlots))
        } else {
            infoOverlay.update(lines: [])
        }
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
        let hasPhoto = index?.current != nil
        revealInFinderButton.isEnabled = hasPhoto
        previousButton.isEnabled = (index?.position ?? 0) > 0
        nextButton.isEnabled = index.map { $0.position < $0.files.count - 1 } ?? false
        count.stringValue = index.map { "\($0.position + 1) / \($0.files.count)" } ?? "—"
    }

    // MARK: - Actions & Menu Validation

    @objc func previousPhoto() { navigate(-1) }
    @objc func nextPhoto() { navigate(1) }
    @objc func toggleFullScreen() { window?.toggleFullScreen(nil) }

    @objc func toggleFade() {
        let next: PhotoTransition = ViewerSettings.shared.photoTransition == .none ? .fade : .none
        ViewerSettings.shared.photoTransition = next
        if next == .none { canvas.stopAnimation() }
        settingsController?.syncFromSettings()
    }

    @objc func toggleInfoOverlay() {
        ViewerSettings.shared.infoOverlayVisible.toggle()
        updateInfoOverlay()
        settingsController?.syncFromSettings()
    }

    @objc func copyImage() {
        guard let sourceImage = canvas.copyableImage else { return }
        let cgImage: CGImage
        let isFloatOrHDR = sourceImage.bitmapInfo.contains(.floatComponents)
            || (sourceImage.colorSpace.map { CGColorSpaceUsesITUR_2100TF($0) || CGColorSpaceUsesExtendedRange($0) } ?? false)
        if isFloatOrHDR,
           let p3 = CGColorSpace(name: CGColorSpace.displayP3),
           let ctx = CGContext(
               data: nil,
               width: sourceImage.width,
               height: sourceImage.height,
               bitsPerComponent: 16,
               bytesPerRow: sourceImage.width * 8,
               space: p3,
               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
           ) {
            _ = ctx.setEDRTargetHeadroom(1.0)
            let rect = CGRect(x: 0, y: 0, width: sourceImage.width, height: sourceImage.height)
            if !ctx.draw(sourceImage, in: rect, by: .default, options: nil) {
                ctx.draw(sourceImage, in: rect)
            }
            cgImage = ctx.makeImage() ?? sourceImage
        } else {
            cgImage = sourceImage
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        let pb = NSPasteboard.general
        pb.clearContents()
        var wrote = false
        if let pngData = rep.representation(using: .png, properties: [:]) {
            pb.setData(pngData, forType: .png)
            wrote = true
        }
        if let tiffData = rep.representation(using: .tiff, properties: [:]) {
            pb.setData(tiffData, forType: .tiff)
            wrote = true
        }
        guard wrote else { return }

        copyStatusTimer?.invalidate()
        status.stringValue = L10n.string(.statusCopiedToClipboard)
        let timer = Timer(timeInterval: 1.5, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateZoomUI()
            }
        }
        copyStatusTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc func revealInFinder() {
        guard let url = index?.current else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc func openSettings() {
        if settingsController == nil {
            settingsController = SettingsWindowController()
        }
        settingsController?.showSettings()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(copyImage):
            return canvas.copyableImage != nil
        case #selector(revealInFinder):
            return index?.current != nil
        case #selector(toggleInfoOverlay):
            menuItem.state = ViewerSettings.shared.infoOverlayVisible ? .on : .off
            return true
        case #selector(toggleFade):
            menuItem.state = ViewerSettings.shared.photoTransition != .none ? .on : .off
            return true
        default:
            return true
        }
    }

    func applyLocalization() {
        let buttonMappings: [(NSButton, L10n.Key)] = [
            (openButton, .toolbarOpenPhotoTooltip),
            (revealInFinderButton, .toolbarRevealInFinderTooltip),
            (previousButton, .toolbarPreviousPhotoTooltip),
            (nextButton, .toolbarNextPhotoTooltip),
            (infoButton, .toolbarInfoOverlayTooltip),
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
