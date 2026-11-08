import AppKit

@MainActor
final class PhotoCanvas: NSView {
    var onOpen: ((URL) -> Void)?
    var onNavigate: ((Int) -> Void)?
    var onFullScreen: (() -> Void)?
    private var current: CGImage?
    private var previous: CGImage?
    private var timer: Timer?
    private var started: TimeInterval = 0
    private var progress: CGFloat = 1
    private let duration: TimeInterval = 0.22
    private var message = "Open a photo to explore its folder\nJPEG · PNG · WebP · AVIF"
    override var acceptsFirstResponder: Bool { true }
    override var isOpaque: Bool { true }
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = false
        registerForDraggedTypes([.fileURL])
        setAccessibilityLabel("Photo viewer")
        setAccessibilityRole(.image)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) is unsupported") }
    func show(_ image: CGImage, fade: Bool) {
        stopAnimation()
        previous = fade ? current : nil
        current = image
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
        stopAnimation(); current = nil; message = text
        needsDisplay = true
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.interpolationQuality = .high
        if let current {
            if let previous { draw(previous, alpha: 1 - progress, context: context) }
            draw(current, alpha: progress, context: context)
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
        let scale = min(bounds.width / CGFloat(image.width), bounds.height / CGFloat(image.height))
        let size = NSSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        let rect = NSRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                          width: size.width, height: size.height)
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
        case 53: if window?.styleMask.contains(.fullScreen) == true { onFullScreen?() }
        default: super.keyDown(with: event)
        }
    }
    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if event.clickCount == 2 { onFullScreen?() }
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
