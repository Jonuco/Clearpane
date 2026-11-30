import CoreGraphics

/// Geometry in AppKit points; at 100%, one source pixel occupies one display pixel.
public struct PhotoViewport: Sendable {
    public static let minZoomScale: CGFloat = 0.25
    public static let maxZoomScale: CGFloat = 16.0

    public private(set) var imagePixels: CGSize = .zero
    public private(set) var viewportSize: CGSize = .zero
    public private(set) var backingScale: CGFloat = 1
    public private(set) var isZoomed = false
    public private(set) var zoomScale: CGFloat = 1
    private var origin: CGPoint = .zero

    public init() {}
    public var imageRect: CGRect {
        let size = isZoomed ? zoomedSize : fitSize
        let point = isZoomed ? origin : centered(size)
        return CGRect(origin: point, size: size)
    }
    private var nativeSize: CGSize {
        CGSize(width: imagePixels.width / backingScale, height: imagePixels.height / backingScale)
    }
    private var zoomedSize: CGSize {
        CGSize(width: nativeSize.width * zoomScale, height: nativeSize.height * zoomScale)
    }
    private var fitSize: CGSize {
        guard imagePixels.width > 0, imagePixels.height > 0 else { return .zero }
        let scale = min(viewportSize.width / imagePixels.width, viewportSize.height / imagePixels.height)
        return CGSize(width: imagePixels.width * scale, height: imagePixels.height * scale)
    }
    /// Effective zoom scale of the fit-to-window size relative to 100% (1 source pixel = 1 display pixel).
    public var fitZoomScale: CGFloat {
        let native = nativeSize
        guard native.width > 0 else { return 1 }
        return fitSize.width / native.width
    }
    /// Visible portion of the image in normalized [0, 1] × [0, 1] coordinates.
    public var normalizedVisibleRect: CGRect {
        let rect = imageRect
        guard rect.width > 0, rect.height > 0, viewportSize.width > 0, viewportSize.height > 0 else {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        let minX = min(1, max(0, (0 - rect.minX) / rect.width))
        let maxX = min(1, max(0, (viewportSize.width - rect.minX) / rect.width))
        let minY = min(1, max(0, (0 - rect.minY) / rect.height))
        let maxY = min(1, max(0, (viewportSize.height - rect.minY) / rect.height))
        return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }
    private func centered(_ size: CGSize) -> CGPoint {
        CGPoint(x: (viewportSize.width - size.width) / 2, y: (viewportSize.height - size.height) / 2)
    }
    public mutating func setImage(pixels: CGSize) {
        imagePixels = pixels
        reset()
    }
    public mutating func update(size: CGSize, backingScale: CGFloat) {
        let oldRect = imageRect
        let u = oldRect.width > 0 ? (viewportSize.width / 2 - oldRect.minX) / oldRect.width : 0.5
        let v = oldRect.height > 0 ? (viewportSize.height / 2 - oldRect.minY) / oldRect.height : 0.5
        viewportSize = CGSize(width: max(0, size.width), height: max(0, size.height))
        self.backingScale = max(1, backingScale)
        if isZoomed {
            let size = zoomedSize
            origin = CGPoint(x: viewportSize.width / 2 - u * size.width,
                             y: viewportSize.height / 2 - v * size.height)
            clamp()
        }
    }
    public mutating func zoom(at point: CGPoint, scale: CGFloat = 1) {
        guard imagePixels.width > 0, imagePixels.height > 0 else { return }
        let rect = imageRect
        guard !rect.isEmpty else { return }
        let u = min(1, max(0, (point.x - rect.minX) / rect.width))
        let v = min(1, max(0, (point.y - rect.minY) / rect.height))
        isZoomed = true
        zoomScale = min(Self.maxZoomScale, max(Self.minZoomScale, scale))
        let size = zoomedSize
        origin = CGPoint(x: point.x - u * size.width, y: point.y - v * size.height)
        clamp()
    }
    public mutating func pan(by delta: CGSize) {
        guard isZoomed else { return }
        origin.x += delta.width
        origin.y += delta.height
        clamp()
    }
    public mutating func panToNormalizedCenter(_ center: CGPoint) {
        guard isZoomed else { return }
        let u = min(1, max(0, center.x))
        let v = min(1, max(0, center.y))
        let size = zoomedSize
        origin = CGPoint(x: viewportSize.width / 2 - u * size.width,
                         y: viewportSize.height / 2 - v * size.height)
        clamp()
    }
    public mutating func reset() { isZoomed = false; zoomScale = 1; origin = .zero }
    private mutating func clamp() {
        let size = zoomedSize
        let center = centered(size)
        origin.x = size.width <= viewportSize.width ? center.x : min(0, max(viewportSize.width - size.width, origin.x))
        origin.y = size.height <= viewportSize.height ? center.y : min(0, max(viewportSize.height - size.height, origin.y))
        // Align to device pixels to keep 100% inspection sharp, including on Retina screens.
        origin.x = (origin.x * backingScale).rounded() / backingScale
        origin.y = (origin.y * backingScale).rounded() / backingScale
    }
}
