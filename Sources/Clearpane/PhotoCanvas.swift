import AppKit
import ViewerCore

@MainActor
final class PhotoCanvas: NSView {
    var onOpen: ((URL) -> Void)?
    var onNavigate: ((Int) -> Void)?
    var onFullScreen: (() -> Void)?
    var onZoomChanged: ((Bool) -> Void)?
    var onViewportChanged: (() -> Void)?
    var onDefaultZoomScale: (() -> CGFloat)?
    var onToggleInfoOverlay: (() -> Void)?
    var onCopyImage: (() -> Void)?
    var onRevealInFinder: (() -> Void)?
    var isInfoOverlayVisible: (() -> Bool)?
    private var viewport = PhotoViewport()
    var isZoomed: Bool { viewport.isZoomed }
    var zoomScale: CGFloat { viewport.zoomScale }
    var normalizedVisibleRect: CGRect { viewport.normalizedVisibleRect }
    var displayImage: CGImage? { current }
    var copyableImage: CGImage? { detail ?? current }
    var canZoomIn: Bool { current != nil && !loading && (!viewport.isZoomed || viewport.zoomScale < PhotoViewport.maxZoomScale - 0.01) }
    var canZoomOut: Bool { current != nil && !loading && (!viewport.isZoomed || viewport.zoomScale > PhotoViewport.minZoomScale + 0.01) }
    private var detail: CGImage?
    private var loading = false
    private var mouseStart: CGPoint?
    private var lastMouse: CGPoint?
    private var dragged = false
    private var doubleClick = false
    private var current: CGImage?
    private var previous: CGImage?
    private var currentIsHDR = false
    private var currentHeadroom: Float = 1.0
    private var previousIsHDR = false
    private var previousHeadroom: Float = 1.0
    private var activeHDRDisplay = false
    var hdrDisplayEnabled: Bool = true {
        didSet {
            guard oldValue != hdrDisplayEnabled else { return }
            updateDynamicRange()
            needsDisplay = true
        }
    }
    private var activeTransition: PhotoTransition = .none
    private var slideDirection: CGFloat = 1
    private var timer: Timer?
    private var started: TimeInterval = 0
    private var progress: CGFloat = 1
    private let duration: TimeInterval = 0.22
    private var showingError = false
    private var message = L10n.string(.canvasEmptyMessage)
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = false
        registerForDraggedTypes([.fileURL])
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        applyLocalization()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unsupported") }
    func applyLocalization() {
        setAccessibilityLabel(L10n.string(.canvasAccessibilityLabel))
        toolTip = L10n.string(.canvasTooltip)
        if current == nil && !showingError {
            message = L10n.string(.canvasEmptyMessage)
            needsDisplay = true
        }
    }
    func prepareForLoading() {
        loading = true
        resetZoom()
        stopAnimation()
    }
    var needsFullResolution: Bool {
        guard viewport.isZoomed, let current else { return false }
        return current.width != Int(viewport.imagePixels.width) || current.height != Int(viewport.imagePixels.height)
    }
    @discardableResult
    func showDetail(_ image: CGImage) -> Bool {
        guard viewport.isZoomed, !loading,
              image.width == Int(viewport.imagePixels.width), image.height == Int(viewport.imagePixels.height) else { return false }
        detail = image
        needsDisplay = true
        return true
    }
    func resetZoom() {
        let wasZoomed = viewport.isZoomed
        viewport.reset()
        detail = nil
        mouseStart = nil; lastMouse = nil; dragged = false
        if wasZoomed { onZoomChanged?(false) }
        else { onViewportChanged?() }
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }
    func zoomIn(step: CGFloat = 1.25) {
        guard current != nil, !loading else { return }
        stopAnimation()
        let wasZoomed = viewport.isZoomed
        let baseScale = wasZoomed ? viewport.zoomScale : viewport.fitZoomScale
        let targetScale = min(PhotoViewport.maxZoomScale, max(PhotoViewport.minZoomScale, baseScale * step))
        viewport.zoom(at: CGPoint(x: bounds.midX, y: bounds.midY), scale: targetScale)
        if !wasZoomed { onZoomChanged?(true) } else { onViewportChanged?() }
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }
    func zoomOut(step: CGFloat = 1.25) {
        guard current != nil, !loading else { return }
        stopAnimation()
        let wasZoomed = viewport.isZoomed
        let baseScale = wasZoomed ? viewport.zoomScale : viewport.fitZoomScale
        let targetScale = min(PhotoViewport.maxZoomScale, max(PhotoViewport.minZoomScale, baseScale / step))
        viewport.zoom(at: CGPoint(x: bounds.midX, y: bounds.midY), scale: targetScale)
        if !wasZoomed { onZoomChanged?(true) } else { onViewportChanged?() }
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }
    func setZoom(scale: CGFloat) {
        guard current != nil, !loading else { return }
        stopAnimation()
        let wasZoomed = viewport.isZoomed
        viewport.zoom(at: CGPoint(x: bounds.midX, y: bounds.midY), scale: scale)
        if !wasZoomed { onZoomChanged?(true) } else { onViewportChanged?() }
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }
    func panToNormalizedCenter(_ center: CGPoint) {
        guard viewport.isZoomed else { return }
        viewport.panToNormalizedCenter(center)
        onViewportChanged?()
        needsDisplay = true
    }
    func show(_ image: CGImage, originalSize: CGSize, isHDR: Bool, contentHeadroom: Float, transition: PhotoTransition, direction: Int) {
        resetZoom()
        loading = false
        viewport.setImage(pixels: originalSize)
        updateViewport()
        stopAnimation()
        let shouldAnimate = transition != .none && current != nil
        previous = shouldAnimate ? current : nil
        previousIsHDR = shouldAnimate ? currentIsHDR : false
        previousHeadroom = shouldAnimate ? currentHeadroom : 1.0
        activeTransition = shouldAnimate ? transition : .none
        slideDirection = direction < 0 ? -1 : 1
        current = image
        currentIsHDR = isHDR
        currentHeadroom = contentHeadroom
        showingError = false
        message = ""
        updateDynamicRange()
        progress = previous == nil ? 1 : 0
        if previous != nil {
            started = ProcessInfo.processInfo.systemUptime
            let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] timer in
                guard let self else { timer.invalidate(); return }
                MainActor.assumeIsolated {
                    let t = min(1, (ProcessInfo.processInfo.systemUptime - self.started) / self.duration)
                    self.progress = CGFloat(t * t * (3 - 2 * t))
                    if t >= 1 { self.stopAnimation() }
                    self.needsDisplay = true
                }
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        needsDisplay = true
    }
    func stopAnimation() {
        timer?.invalidate(); timer = nil
        previous = nil; previousIsHDR = false; previousHeadroom = 1.0
        activeTransition = .none; progress = 1
        updateDynamicRange()
        needsDisplay = true
    }
    func showError(_ text: String) {
        resetZoom(); loading = false
        stopAnimation(); current = nil; currentIsHDR = false; currentHeadroom = 1.0
        showingError = true; message = text
        updateDynamicRange()
        needsDisplay = true
    }
    func updateDynamicRange() {
        let screenSupportsEDR = (window?.screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1.0) > 1.0
        let activeHDR = (currentIsHDR || (previous != nil && previousIsHDR)) && hdrDisplayEnabled && screenSupportsEDR
        let activeHeadroom = max(currentIsHDR ? currentHeadroom : 1.0, (previous != nil && previousIsHDR) ? previousHeadroom : 1.0)
        activeHDRDisplay = activeHDR

        if activeHDR {
            wantsLayer = true
            layer?.contentsFormat = .RGBA16Float
            layer?.toneMapMode = .ifSupported
            if #available(macOS 26.0, *) {
                layer?.preferredDynamicRange = .high
                layer?.contentsHeadroom = CGFloat(max(1.0, activeHeadroom))
            } else {
                layer?.wantsExtendedDynamicRangeContent = true
            }
        } else {
            if let layer {
                layer.contentsFormat = .RGBA8Uint
                if #available(macOS 26.0, *) {
                    layer.preferredDynamicRange = .standard
                    layer.contentsHeadroom = 0
                } else {
                    layer.wantsExtendedDynamicRangeContent = false
                }
            }
            wantsLayer = false
        }
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        // A non-layer-backed view must explicitly clip oversized 100% images.
        context.clip(to: bounds)
        context.interpolationQuality = .high
        if let current {
            if let previous {
                switch activeTransition {
                case .none:
                    draw(detail ?? current, isHDR: currentIsHDR, alpha: 1, offset: .zero, blendMode: .normal, context: context)
                case .fade:
                    draw(previous, isHDR: previousIsHDR, alpha: 1 - progress, offset: .zero, blendMode: .plusLighter, context: context)
                    draw(detail ?? current, isHDR: currentIsHDR, alpha: progress, offset: .zero, blendMode: .plusLighter, context: context)
                case .slideHorizontal:
                    let prevOffset = CGPoint(x: -slideDirection * progress * bounds.width, y: 0)
                    let currOffset = CGPoint(x: slideDirection * (1 - progress) * bounds.width, y: 0)
                    draw(previous, isHDR: previousIsHDR, alpha: 1, offset: prevOffset, blendMode: .normal, context: context)
                    draw(detail ?? current, isHDR: currentIsHDR, alpha: 1, offset: currOffset, blendMode: .normal, context: context)
                case .slideVertical:
                    let prevOffset = CGPoint(x: 0, y: slideDirection * progress * bounds.height)
                    let currOffset = CGPoint(x: 0, y: -slideDirection * (1 - progress) * bounds.height)
                    draw(previous, isHDR: previousIsHDR, alpha: 1, offset: prevOffset, blendMode: .normal, context: context)
                    draw(detail ?? current, isHDR: currentIsHDR, alpha: 1, offset: currOffset, blendMode: .normal, context: context)
                }
            } else {
                draw(detail ?? current, isHDR: currentIsHDR, alpha: 1, offset: .zero, blendMode: .normal, context: context)
            }
        } else {
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineSpacing = 10
            let attrs: [NSAttributedString.Key: Any] = [.foregroundColor: NSColor.secondaryLabelColor,
                .font: NSFont.systemFont(ofSize: 17), .paragraphStyle: style]
            let rect = NSRect(x: 36, y: bounds.midY - 40, width: max(1, bounds.width - 72), height: 100)
            (message as NSString).draw(in: rect, withAttributes: attrs)
        }
    }
    private func draw(_ image: CGImage, isHDR: Bool, alpha: CGFloat, offset: CGPoint, blendMode: CGBlendMode, context: CGContext) {
        var rect: CGRect
        if viewport.isZoomed {
            rect = viewport.imageRect
        } else {
            let scale = min(bounds.width / CGFloat(image.width), bounds.height / CGFloat(image.height))
            let size = NSSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            rect = NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                          width: size.width, height: size.height)
        }
        rect = rect.offsetBy(dx: offset.x, dy: offset.y)
        context.saveGState()
        context.setBlendMode(blendMode)
        context.setAlpha(alpha)
        if isHDR && activeHDRDisplay {
            context.draw(image, in: rect)
        } else if isHDR {
            _ = context.setEDRTargetHeadroom(1.0)
            if !context.draw(image, in: rect, by: .default, options: nil) {
                context.draw(image, in: rect)
            }
        } else {
            context.draw(image, in: rect)
        }
        context.restoreGState()
    }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123: onNavigate?(-1)
        case 124, 49: onNavigate?(1)
        case 53:
            if viewport.isZoomed { resetZoom() }
            else if window?.styleMask.contains(.fullScreen) == true { onFullScreen?() }
        case 24, 69: zoomIn() // '=' / '+' or keypad '+'
        case 27, 78: zoomOut() // '-' or keypad '-'
        case 29, 82: resetZoom() // '0' or keypad '0'
        case 34:
            if event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
                onToggleInfoOverlay?()
            } else {
                super.keyDown(with: event)
            }
        default: super.keyDown(with: event)
        }
    }
    override func scrollWheel(with event: NSEvent) {
        guard event.modifierFlags.contains(.command), current != nil, !loading else {
            super.scrollWheel(with: event)
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        let dy = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
        guard abs(dy) > 0.0001 else { return }

        let factor: CGFloat
        if event.hasPreciseScrollingDeltas {
            factor = CGFloat(min(1.18, max(0.85, exp(Double(dy) * 0.01))))
        } else {
            factor = CGFloat(pow(1.15, max(-3.0, min(3.0, Double(dy)))))
        }

        let wasZoomed = viewport.isZoomed
        let baseScale = wasZoomed ? viewport.zoomScale : viewport.fitZoomScale
        let targetScale = baseScale * factor
        if dy < 0 && viewport.fitZoomScale < 1.0 && targetScale <= viewport.fitZoomScale * 1.01 {
            resetZoom()
            return
        }

        stopAnimation()
        viewport.zoom(at: point, scale: targetScale)
        if !wasZoomed { onZoomChanged?(true) } else { onViewportChanged?() }
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }
    override func menu(for event: NSEvent) -> NSMenu? {
        guard current != nil, !loading else { return nil }
        let menu = NSMenu()
        let copyItem = menu.addItem(withTitle: L10n.string(.menuCopyImage), action: #selector(contextCopyImage), keyEquivalent: "")
        copyItem.target = self
        let finderItem = menu.addItem(withTitle: L10n.string(.menuRevealInFinder), action: #selector(contextRevealInFinder), keyEquivalent: "")
        finderItem.target = self
        menu.addItem(.separator())
        let infoItem = menu.addItem(withTitle: L10n.string(.menuToggleInfoOverlay), action: #selector(contextToggleInfoOverlay), keyEquivalent: "")
        infoItem.target = self
        infoItem.state = (isInfoOverlayVisible?() == true) ? .on : .off
        if viewport.isZoomed {
            let fitItem = menu.addItem(withTitle: L10n.string(.menuFitToWindow), action: #selector(contextResetZoom), keyEquivalent: "")
            fitItem.target = self
        }
        return menu
    }
    @objc private func contextCopyImage() { onCopyImage?() }
    @objc private func contextRevealInFinder() { onRevealInFinder?() }
    @objc private func contextToggleInfoOverlay() { onToggleInfoOverlay?() }
    @objc private func contextResetZoom() { resetZoom() }
    private func updateViewport() {
        viewport.update(size: bounds.size, backingScale: window?.backingScaleFactor ?? 1)
        onViewportChanged?()
        needsDisplay = true
    }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        updateViewport()
    }
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        updateDynamicRange()
        updateViewport()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateDynamicRange()
        updateViewport()
    }
    override func resetCursorRects() {
        guard current != nil, !loading else { return }
        addCursorRect(bounds, cursor: viewport.isZoomed ? .openHand : .crosshair)
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard current != nil, !loading else { return }
        mouseStart = convert(event.locationInWindow, from: nil)
        lastMouse = mouseStart
        dragged = false
        doubleClick = event.clickCount == 2
        if doubleClick { onFullScreen?() }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseStart, let last = lastMouse, !loading else { return }
        let point = convert(event.locationInWindow, from: nil)
        if !dragged, hypot(point.x - start.x, point.y - start.y) < 3 { return }
        dragged = true
        if viewport.isZoomed {
            viewport.pan(by: CGSize(width: point.x - last.x, height: point.y - last.y))
            NSCursor.closedHand.set()
            onViewportChanged?()
            needsDisplay = true
        }
        lastMouse = point
    }
    override func mouseUp(with event: NSEvent) {
        defer {
            mouseStart = nil; lastMouse = nil
            window?.invalidateCursorRects(for: self)
            (viewport.isZoomed ? NSCursor.openHand : NSCursor.crosshair).set()
        }
        guard mouseStart != nil, !loading, !dragged, !doubleClick else { return }
        let point = convert(event.locationInWindow, from: nil)
        if viewport.isZoomed { resetZoom() }
        else if viewport.imageRect.contains(point) {
            stopAnimation()
            let preferred = onDefaultZoomScale?() ?? 1.0
            let fit = viewport.fitZoomScale
            let targetScale = fit >= preferred ? min(PhotoViewport.maxZoomScale, fit * 1.5) : preferred
            viewport.zoom(at: point, scale: targetScale)
            onZoomChanged?(true)
            needsDisplay = true
        }
    }
    private func droppedURL(_ info: NSDraggingInfo) -> URL? {
        (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { droppedURL(sender) == nil ? [] : .copy }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = droppedURL(sender) else { return false }
        onOpen?(url); return true
    }
}
