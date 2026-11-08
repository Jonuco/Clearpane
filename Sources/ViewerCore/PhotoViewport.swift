import CoreGraphics

/// Geometry in AppKit points; at 100%, one source pixel occupies one display pixel.
public struct PhotoViewport: Sendable {
    public private(set) var imagePixels: CGSize = .zero
    public private(set) var viewportSize: CGSize = .zero
    public private(set) var backingScale: CGFloat = 1
    public private(set) var isZoomed = false
    private var origin: CGPoint = .zero

    public init() {}
    public var imageRect: CGRect {
        let size = isZoomed ? nativeSize : fitSize
        let point = isZoomed ? origin : centered(size)
        return CGRect(origin: point, size: size)
    }
    private var nativeSize: CGSize {
        CGSize(width: imagePixels.width / backingScale, height: imagePixels.height / backingScale)
    }
    private var fitSize: CGSize {
        guard imagePixels.width > 0, imagePixels.height > 0 else { return .zero }
        let scale = min(viewportSize.width / imagePixels.width, viewportSize.height / imagePixels.height)
        return CGSize(width: imagePixels.width * scale, height: imagePixels.height * scale)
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
            origin = CGPoint(x: viewportSize.width / 2 - u * nativeSize.width,
                             y: viewportSize.height / 2 - v * nativeSize.height)
            clamp()
        }
    }
    public mutating func zoom(at point: CGPoint) {
        guard imagePixels.width > 0, imagePixels.height > 0 else { return }
        let rect = imageRect
        guard !rect.isEmpty else { return }
        let u = min(1, max(0, (point.x - rect.minX) / rect.width))
        let v = min(1, max(0, (point.y - rect.minY) / rect.height))
        isZoomed = true
        origin = CGPoint(x: point.x - u * nativeSize.width, y: point.y - v * nativeSize.height)
        clamp()
    }
    public mutating func pan(by delta: CGSize) {
        guard isZoomed else { return }
        origin.x += delta.width
        origin.y += delta.height
        clamp()
    }
    public mutating func reset() { isZoomed = false; origin = .zero }
    private mutating func clamp() {
        let size = nativeSize
        let center = centered(size)
        origin.x = size.width <= viewportSize.width ? center.x : min(0, max(viewportSize.width - size.width, origin.x))
        origin.y = size.height <= viewportSize.height ? center.y : min(0, max(viewportSize.height - size.height, origin.y))
        // Align to device pixels to keep 100% inspection sharp, including on Retina screens.
        origin.x = (origin.x * backingScale).rounded() / backingScale
        origin.y = (origin.y * backingScale).rounded() / backingScale
    }
}
