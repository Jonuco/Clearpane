import Foundation
import CoreGraphics
import CImageDecoder

// CGImage is immutable; pixels are owned by its data provider and never mutated after decode.
public struct DecodedImage: @unchecked Sendable {
    public let image: CGImage
    public let originalWidth: Int
    public let originalHeight: Int
    public let metadata: PhotoMetadata
}
public enum ImageDecoder {
    /// CPU decoding and bitmap resizing. No ImageIO, NSImage file loading, Core Image, or Metal.
    public static func decode(_ url: URL, maximumDimension: Int? = 3200) throws -> DecodedImage {
        let resourceValues = try url.resourceValues(forKeys: [.fileSizeKey, .creationDateKey, .contentModificationDateKey])
        let size = resourceValues.fileSize ?? 0
        guard size > 0, size <= 128 * 1024 * 1024 else {
            throw ViewerError.localized(.errorFileEmptyOrTooLarge)
        }
        let fallbackDate = resourceValues.creationDate ?? resourceValues.contentModificationDate
        let input = try Data(contentsOf: url, options: .mappedIfSafe)
        var raw = BIImage()
        var error = [CChar](repeating: 0, count: 256)
        let errorCapacity = error.count
        let ok = input.withUnsafeBytes { buffer in
            bi_decode(buffer.bindMemory(to: UInt8.self).baseAddress, buffer.count, &raw, &error, errorCapacity)
        }
        guard ok != 0, let pixels = raw.pixels else {
            throw ViewerError.message(String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
        }
        let width = Int(raw.width), height = Int(raw.height)
        let data = Data(bytesNoCopy: pixels, count: width * height * 4, deallocator: .custom { ptr, _ in bi_free(ptr) })
        guard let provider = CGDataProvider(data: data as CFData), let color = CGColorSpace(name: CGColorSpace.sRGB),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: color,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue).union(.byteOrder32Big),
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            throw ViewerError.localized(.errorCannotCreateBitmap)
        }
        let metadata = PhotoMetadata.extract(
            from: input,
            url: url,
            width: width,
            height: height,
            fileSize: size,
            fallbackDate: fallbackDate
        )
        // Full resolution is requested only while inspecting detail; the same input limits apply.
        guard let maximumDimension else {
            return DecodedImage(image: image, originalWidth: width, originalHeight: height, metadata: metadata)
        }
        let limit = max(1, min(maximumDimension, 4096))
        let scale = min(1, Double(limit) / Double(max(width, height)))
        if scale == 1 { return DecodedImage(image: image, originalWidth: width, originalHeight: height, metadata: metadata) }
        let targetW = max(1, Int(Double(width) * scale)), targetH = max(1, Int(Double(height) * scale))
        guard let context = CGContext(data: nil, width: targetW, height: targetH, bitsPerComponent: 8,
            bytesPerRow: targetW * 4, space: color,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else {
            throw ViewerError.localized(.errorCannotAllocateDisplayBitmap)
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
        guard let reduced = context.makeImage() else { throw ViewerError.localized(.errorCannotResizeImage) }
        return DecodedImage(image: reduced, originalWidth: width, originalHeight: height, metadata: metadata)
    }
}
