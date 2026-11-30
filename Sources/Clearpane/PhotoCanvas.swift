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
    private var viewport = PhotoViewport()
    var isZoomed: Bool { viewport.isZoomed }
    var zoomScale: CGFloat { viewport.zoomScale }
    var normalizedVisibleRect: CGRect { viewport.normalizedVisibleRect }
    var displayImage: CGImage? { current }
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
    func show(_ image: CGImage, originalSize: CGSize, fade: Bool) {
        resetZoom()
        loading = false
        viewport.setImage(pixels: originalSize)
        updateViewport()
        stopAnimation()
        previous = fade ? current : nil
        current = image
        showingError = false
        message = ""
        progress = previous == nil ? 1 : 0
        if previous != nil {
            started = ProcessInfo.processInfo.systemUptime
            let timer = Timer(timeInterval: 1.0 / 30.0, repeats: true) { [weak self] timer in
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
        previous = nil; progress = 1
        needsDisplay = true
    }
    func showError(_ text: String) {
        resetZoom(); loading = false
        stopAnimation(); current = nil; showingError = true; message = text
        needsDisplay = true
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
            if let previous { draw(previous, alpha: 1 - progress, context: context) }
            draw(detail ?? current, alpha: progress, context: context)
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
    private func draw(_ image: CGImage, alpha: CGFloat, context: CGContext) {
        let rect: CGRect
        if viewport.isZoomed {
            rect = viewport.imageRect
        } else {
            let scale = min(bounds.width / CGFloat(image.width), bounds.height / CGFloat(image.height))
            let size = NSSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
            rect = NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                          width: size.width, height: size.height)
        }
        context.saveGState()
        // Additive blending over black gives a true cross dissolve without a brightness dip.
        context.setBlendMode(.plusLighter)
        context.setAlpha(alpha)
        context.draw(image, in: rect)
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
        default: super.keyDown(with: event)
        }
    }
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
        updateViewport()
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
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
