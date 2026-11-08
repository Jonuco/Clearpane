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
        queue.name = "Binoculars.CPUDecoder"
        return queue
    }()
    private var generation = 0
    private var detailRequest = 0
    private var detailOperation: Operation?
    private var photoStatus = ""
    private let status = NSTextField(labelWithString: "No photo selected")
    private let count = NSTextField(labelWithString: "—")
    private var previousButton: NSButton!
    private var nextButton: NSButton!
    private var fadeButton: NSButton!
    private var fadeEnabled: Bool {
        get { !UserDefaults.standard.bool(forKey: "disableFade") }
        set { UserDefaults.standard.set(!newValue, forKey: "disableFade") }
    }
    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 720),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Binoculars"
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
        let open = button("folder", "Open photo (⌘O)", #selector(openPanel))
        previousButton = button("chevron.left", "Previous photo (←)", #selector(previousPhoto))
        nextButton = button("chevron.right", "Next photo (→)", #selector(nextPhoto))
        fadeButton = button("circle.lefthalf.filled", "Toggle fade transition (⌘D)", #selector(toggleFade))
        fadeButton.setButtonType(.toggle)
        fadeButton.state = fadeEnabled ? .on : .off
        let full = button("arrow.up.left.and.arrow.down.right", "Full screen (⌃⌘F / double click)", #selector(toggleFullScreen))
        status.font = .systemFont(ofSize: 11)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingMiddle
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        count.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        count.textColor = .secondaryLabelColor
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        let bar = NSStackView(views: [open, previousButton, nextButton, count, status, fadeButton, full])
        bar.orientation = .horizontal; bar.spacing = 10
        [canvas, bar].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; content.addSubview($0) }
        NSLayoutConstraint.activate([
            canvas.leadingAnchor.constraint(equalTo: content.leadingAnchor), canvas.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            canvas.topAnchor.constraint(equalTo: content.topAnchor), canvas.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -8),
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
        panel.message = "Choose a photo. All supported photos in its folder will be available."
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
        canvas.prepareForLoading()
        index = nil; updateControls(); status.stringValue = "Reading folder…"
        queue.addOperation { [weak self] in
            let result = Result { try FolderIndex(opening: url) }
            Task { @MainActor [weak self] in
                guard let self, self.generation == request else { return }
                switch result {
                case .success(let folder): self.index = folder; self.load()
                case .failure(let error): self.canvas.showError(error.localizedDescription); self.status.stringValue = "Cannot open folder"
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
        canvas.prepareForLoading()
        updateControls()
        status.stringValue = "Loading \(url.lastPathComponent)…"
        window?.title = "\(url.lastPathComponent) — Binoculars"
        window?.representedURL = url
        queue.addOperation { [weak self] in
            let result = autoreleasepool { Result { try ImageDecoder.decode(url) } }
            Task { @MainActor [weak self] in
                guard let self, self.generation == request else { return }
                switch result {
                case .success(let decoded):
                    let fade = self.fadeEnabled && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                    self.canvas.show(decoded.image, originalSize: CGSize(width: decoded.originalWidth, height: decoded.originalHeight), fade: fade)
                    self.canvas.setAccessibilityLabel(url.lastPathComponent)
                    self.photoStatus = "\(url.lastPathComponent)  ·  \(decoded.originalWidth) × \(decoded.originalHeight)"
                    self.status.stringValue = self.photoStatus
                case .failure(let error):
                    self.canvas.showError("\(url.lastPathComponent)\n\(error.localizedDescription)")
                    self.status.stringValue = "Cannot decode \(url.lastPathComponent)"
                }
                self.window?.makeFirstResponder(self.canvas)
            }
        }
    }
    private func zoomChanged(_ zoomed: Bool) {
        detailRequest += 1
        detailOperation?.cancel()
        detailOperation = nil
        status.stringValue = photoStatus + (zoomed ? "  ·  100%" : "")
        guard zoomed, canvas.needsFullResolution, let url = index?.current else { return }
        let request = detailRequest, imageRequest = generation
        status.stringValue = photoStatus + "  ·  100% — loading detail…"
        let operation = BlockOperation { [weak self] in
            let result = autoreleasepool { Result { try ImageDecoder.decode(url, maximumDimension: nil) } }
            Task { @MainActor [weak self] in
                guard let self, self.generation == imageRequest, self.detailRequest == request else { return }
                self.detailOperation = nil
                switch result {
                case .success(let decoded):
                    if self.canvas.showDetail(decoded.image) {
                        self.status.stringValue = self.photoStatus + "  ·  100%"
                    } else {
                        self.canvas.resetZoom()
                        self.status.stringValue = "Photo changed — reopen it to inspect detail"
                    }
                case .failure(let error):
                    self.canvas.resetZoom()
                    self.status.stringValue = "Cannot load detail: \(error.localizedDescription)"
                }
            }
        }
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
}
