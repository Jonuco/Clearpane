import AppKit
import ViewerCore

@MainActor
final class ZoomOverlayView: NSVisualEffectView {
    var onZoomIn: (() -> Void)?
    var onZoomOut: (() -> Void)?
    var onResetZoom: (() -> Void)?

    private let zoomOutButton = NSButton()
    private let zoomInButton = NSButton()
    private let fitButton = NSButton()
    private let percentLabel = NSTextField(labelWithString: "100%")

    override init(frame: NSRect) {
        super.init(frame: frame)
        material = .hudWindow
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        buildUI()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unsupported") }

    private func buildUI() {
        configureIconButton(zoomOutButton, symbol: "minus", title: L10n.string(.zoomOutTooltip), action: #selector(handleZoomOut))
        configureIconButton(zoomInButton, symbol: "plus", title: L10n.string(.zoomInTooltip), action: #selector(handleZoomIn))

        percentLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        percentLabel.textColor = .labelColor
        percentLabel.alignment = .center
        percentLabel.setContentHuggingPriority(.required, for: .horizontal)

        fitButton.title = L10n.string(.zoomFitButton)
        fitButton.bezelStyle = .inline
        fitButton.isBordered = true
        fitButton.font = .systemFont(ofSize: 11, weight: .medium)
        fitButton.toolTip = L10n.string(.zoomFitTooltip)
        fitButton.target = self
        fitButton.action = #selector(handleResetZoom)

        let stack = NSStackView(views: [zoomOutButton, percentLabel, zoomInButton, fitButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
            percentLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 46),
            zoomOutButton.widthAnchor.constraint(equalToConstant: 24),
            zoomOutButton.heightAnchor.constraint(equalToConstant: 22),
            zoomInButton.widthAnchor.constraint(equalToConstant: 24),
            zoomInButton.heightAnchor.constraint(equalToConstant: 22),
        ])
    }

    private func configureIconButton(_ button: NSButton, symbol: String, title: String, action: Selector) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        button.bezelStyle = .texturedRounded
        button.isBordered = false
        button.contentTintColor = .labelColor
        button.toolTip = title
        button.setAccessibilityLabel(title)
        button.target = self
        button.action = action
    }

    func applyLocalization() {
        let outTitle = L10n.string(.zoomOutTooltip)
        zoomOutButton.toolTip = outTitle
        zoomOutButton.setAccessibilityLabel(outTitle)
        let inTitle = L10n.string(.zoomInTooltip)
        zoomInButton.toolTip = inTitle
        zoomInButton.setAccessibilityLabel(inTitle)
        fitButton.title = L10n.string(.zoomFitButton)
        fitButton.toolTip = L10n.string(.zoomFitTooltip)
    }

    func update(zoomScale: CGFloat, canZoomOut: Bool, canZoomIn: Bool) {
        let pct = Int((zoomScale * 100).rounded())
        percentLabel.stringValue = "\(pct)%"
        zoomOutButton.isEnabled = canZoomOut
        zoomInButton.isEnabled = canZoomIn
    }

    @objc private func handleZoomOut() { onZoomOut?() }
    @objc private func handleZoomIn() { onZoomIn?() }
    @objc private func handleResetZoom() { onResetZoom?() }
}

@MainActor
final class MinimapView: NSView {
    var onPanToNormalizedCenter: ((CGPoint) -> Void)?

    private var image: CGImage?
    private var normalizedVisibleRect = CGRect(x: 0, y: 0, width: 1, height: 1)
    private let padding: CGFloat = 6
    private var isDragging = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.masksToBounds = true
        layer?.backgroundColor = NSColor.black.withAlphaComponent(0.76).cgColor
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.18).cgColor
        applyLocalization()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unsupported") }

    func applyLocalization() {
        toolTip = L10n.string(.minimapTooltip)
    }

    func update(image: CGImage?, visibleRect: CGRect) {
        self.image = image
        self.normalizedVisibleRect = visibleRect
        needsDisplay = true
    }

    private var thumbnailRect: CGRect {
        guard let image else { return .zero }
        let available = bounds.insetBy(dx: padding, dy: padding)
        guard available.width > 0, available.height > 0 else { return .zero }
        let imgW = CGFloat(image.width), imgH = CGFloat(image.height)
        guard imgW > 0, imgH > 0 else { return .zero }
        let scale = min(available.width / imgW, available.height / imgH)
        let w = imgW * scale, h = imgH * scale
        return CGRect(x: available.midX - w / 2, y: available.midY - h / 2, width: w, height: h)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext, let image else { return }
        let thumb = thumbnailRect
        guard !thumb.isEmpty else { return }

        context.saveGState()
        context.interpolationQuality = .medium
        context.draw(image, in: thumb)

        let vis = CGRect(
            x: thumb.minX + normalizedVisibleRect.minX * thumb.width,
            y: thumb.minY + normalizedVisibleRect.minY * thumb.height,
            width: normalizedVisibleRect.width * thumb.width,
            height: normalizedVisibleRect.height * thumb.height
        )

        // Dim the area outside the visible viewport.
        let path = CGMutablePath()
        path.addRect(thumb)
        path.addRect(vis)
        context.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
        context.addPath(path)
        context.fillPath(using: .evenOdd)

        // Draw crisp outer dark stroke + inner white stroke for high contrast on any photo.
        context.setStrokeColor(NSColor.black.withAlphaComponent(0.65).cgColor)
        context.setLineWidth(2.5)
        context.stroke(vis)

        context.setStrokeColor(NSColor.white.withAlphaComponent(0.95).cgColor)
        context.setLineWidth(1.5)
        context.stroke(vis)
        context.restoreGState()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: isDragging ? .closedHand : .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        isDragging = true
        NSCursor.closedHand.set()
        panToEvent(event)
    }

    override func mouseDragged(with event: NSEvent) {
        panToEvent(event)
    }

    override func mouseUp(with event: NSEvent) {
        isDragging = false
        window?.invalidateCursorRects(for: self)
        NSCursor.openHand.set()
    }

    private func panToEvent(_ event: NSEvent) {
        let thumb = thumbnailRect
        guard thumb.width > 0, thumb.height > 0 else { return }
        let pt = convert(event.locationInWindow, from: nil)
        let u = min(1, max(0, (pt.x - thumb.minX) / thumb.width))
        let v = min(1, max(0, (pt.y - thumb.minY) / thumb.height))
        onPanToNormalizedCenter?(CGPoint(x: u, y: v))
    }
}
