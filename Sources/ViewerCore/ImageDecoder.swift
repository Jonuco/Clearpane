import Foundation
import CoreGraphics
import CImageDecoder

// CGImage is immutable; pixels are owned by its data provider and never mutated after decode.
public struct DecodedImage: @unchecked Sendable {
    public let image: CGImage
    public let originalWidth: Int
    public let originalHeight: Int
    public let isHDR: Bool
    public let contentHeadroom: Float
    public let metadata: PhotoMetadata
}

public enum ImageDecoder {
    private static let defaultHDRHeadroom: Float = 1000.0 / 203.0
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
        defer {
            if let iccPtr = raw.icc_profile {
                bi_free(iccPtr)
                raw.icc_profile = nil
            }
        }
        guard ok != 0, let pixels = raw.pixels else {
            if let pixels = raw.pixels { bi_free(pixels) }
            throw ViewerError.message(String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
        }

        let iccData: Data? = if let iccPtr = raw.icc_profile, raw.icc_size > 0 {
            Data(bytes: iccPtr, count: raw.icc_size)
        } else {
            nil
        }

        let width = Int(raw.width), height = Int(raw.height)
        let bytesPerPixel = raw.pixel_format == BI_PIXEL_FORMAT_RGBA8 ? 4 : 8
        let bytesPerRow = width * bytesPerPixel
        let pixelData = Data(bytesNoCopy: pixels, count: height * bytesPerRow, deallocator: .custom { ptr, _ in bi_free(ptr) })

        let colorSpace = resolveColorSpace(raw: raw, iccData: iccData)
        let isPQ = CGColorSpaceIsPQBased(colorSpace)
        let isHLG = CGColorSpaceIsHLGBased(colorSpace)
        let uses2100 = CGColorSpaceUsesITUR_2100TF(colorSpace)
        let isExtended = CGColorSpaceUsesExtendedRange(colorSpace)
        let isHDR = (raw.is_hdr != 0)
            || isPQ
            || isHLG
            || uses2100
            || (raw.pixel_format == BI_PIXEL_FORMAT_RGBA16F && isExtended)

        let contentHeadroom: Float = if !isHDR {
            1.0
        } else if raw.hdr_headroom > 1.0 {
            min(16.0, raw.hdr_headroom)
        } else if raw.max_cll > 0 {
            max(1.0, min(16.0, Float(raw.max_cll) / 203.0))
        } else if isPQ {
            measurePQContentHeadroom(
                pixelData: pixelData,
                width: width,
                height: height,
                pixelFormat: raw.pixel_format
            )
        } else {
            defaultHDRHeadroom
        }

        let (bitsPerComponent, bitsPerPixel, bitmapInfo) = pixelLayout(for: raw.pixel_format)
        guard let provider = CGDataProvider(data: pixelData as CFData) else {
            throw ViewerError.localized(.errorCannotCreateBitmap)
        }

        let createdImage: CGImage? = if isHDR {
            CGImage(
                headroom: contentHeadroom,
                width: width,
                height: height,
                bitsPerComponent: bitsPerComponent,
                bitsPerPixel: bitsPerPixel,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo,
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
            ) ?? CGImage(
                width: width,
                height: height,
                bitsPerComponent: bitsPerComponent,
                bitsPerPixel: bitsPerPixel,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo,
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
            )
        } else {
            CGImage(
                width: width,
                height: height,
                bitsPerComponent: bitsPerComponent,
                bitsPerPixel: bitsPerPixel,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: bitmapInfo,
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
            )
        }
        guard let image = createdImage else {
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
            return DecodedImage(
                image: image,
                originalWidth: width,
                originalHeight: height,
                isHDR: isHDR,
                contentHeadroom: contentHeadroom,
                metadata: metadata
            )
        }

        let limit = max(1, min(maximumDimension, 4096))
        let scale = min(1, Double(limit) / Double(max(width, height)))
        if scale == 1 {
            return DecodedImage(
                image: image,
                originalWidth: width,
                originalHeight: height,
                isHDR: isHDR,
                contentHeadroom: contentHeadroom,
                metadata: metadata
            )
        }

        let targetW = max(1, Int(Double(width) * scale))
        let targetH = max(1, Int(Double(height) * scale))
        let reduced = try makePreviewImage(
            from: image,
            targetWidth: targetW,
            targetHeight: targetH,
            sourceColorSpace: colorSpace,
            pixelFormat: raw.pixel_format,
            colorPrimaries: raw.color_primaries,
            isHDR: isHDR,
            contentHeadroom: contentHeadroom
        )
        return DecodedImage(
            image: reduced,
            originalWidth: width,
            originalHeight: height,
            isHDR: isHDR,
            contentHeadroom: contentHeadroom,
            metadata: metadata
        )
    }

    // MARK: - Color Space & Pixel Layout

    private static func pixelLayout(for format: BIPixelFormat) -> (Int, Int, CGBitmapInfo) {
        switch format {
        case BI_PIXEL_FORMAT_RGBA16:
            let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
                .union(.byteOrder16Little)
            return (16, 64, info)
        case BI_PIXEL_FORMAT_RGBA16F:
            let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
                .union(.floatComponents)
                .union(.byteOrder16Little)
            return (16, 64, info)
        default:
            let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
                .union(.byteOrder32Big)
            return (8, 32, info)
        }
    }

    private static func resolveColorSpace(raw: BIImage, iccData: Data?) -> CGColorSpace {
        if raw.pixel_format == BI_PIXEL_FORMAT_RGBA16F {
            switch raw.color_primaries {
            case 12:
                return CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
                    ?? CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
            case 9:
                return CGColorSpace(name: CGColorSpace.extendedLinearITUR_2020)
                    ?? CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
            default:
                return CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
            }
        }

        if raw.prefer_cicp != 0 {
            if let cicp = cicpColorSpace(primaries: raw.color_primaries, transfer: raw.transfer_characteristics) {
                return cicp
            }
            if let icc = iccColorSpace(from: iccData) {
                return icc
            }
        } else {
            if let icc = iccColorSpace(from: iccData) {
                return icc
            }
            if let cicp = cicpColorSpace(primaries: raw.color_primaries, transfer: raw.transfer_characteristics) {
                return cicp
            }
        }
        return CGColorSpace(name: CGColorSpace.sRGB)!
    }

    private static func iccColorSpace(from iccData: Data?) -> CGColorSpace? {
        guard let iccData, !iccData.isEmpty,
              let cs = CGColorSpace(iccData: iccData as CFData),
              cs.model == .rgb else {
            return nil
        }
        return cs
    }

    private static func cicpColorSpace(primaries: UInt16, transfer: UInt16) -> CGColorSpace? {
        let name: CFString?
        switch (primaries, transfer) {
        case (9, 16):
            name = CGColorSpace.itur_2100_PQ
        case (9, 18):
            name = CGColorSpace.itur_2100_HLG
        case (12, 16):
            name = CGColorSpace.displayP3_PQ
        case (12, 18):
            name = CGColorSpace.displayP3_HLG
        case (12, 8):
            name = CGColorSpace.linearDisplayP3
        case (12, 1), (12, 4), (12, 13), (12, 0), (12, 2):
            name = CGColorSpace.displayP3
        case (9, 8):
            name = CGColorSpace.linearITUR_2020
        case (9, 13):
            name = CGColorSpace.itur_2020_sRGBGamma
        case (9, 1), (9, 14), (9, 15), (9, 0), (9, 2):
            name = CGColorSpace.itur_2020
        case (1, 8):
            name = CGColorSpace.linearSRGB
        case (1, 13), (1, 1), (1, 0), (1, 2):
            name = CGColorSpace.sRGB
        case (0, 16), (2, 16):
            name = CGColorSpace.itur_2100_PQ
        case (0, 18), (2, 18):
            name = CGColorSpace.itur_2100_HLG
        default:
            name = nil
        }
        return name.flatMap { CGColorSpace(name: $0) }
    }

    // MARK: - PQ Headroom Measurement

    private static func pqEOTFNits(_ v: Double) -> Double {
        let m1 = 2610.0 / 16384.0
        let m2 = 2523.0 / 32.0
        let c1 = 3424.0 / 4096.0
        let c2 = 2413.0 / 128.0
        let c3 = 2392.0 / 128.0
        let p = pow(max(0.0, min(1.0, v)), 1.0 / m2)
        let num = max(0.0, p - c1)
        let den = max(1e-12, c2 - c3 * p)
        return 10000.0 * pow(num / den, 1.0 / m1)
    }

    private static func measurePQContentHeadroom(
        pixelData: Data,
        width: Int,
        height: Int,
        pixelFormat: BIPixelFormat
    ) -> Float {
        guard width > 0, height > 0 else { return defaultHDRHeadroom }
        let stepX = max(1, width / 128)
        let stepY = max(1, height / 128)
        var maxCode = 0.0

        pixelData.withUnsafeBytes { rawBuffer in
            if pixelFormat == BI_PIXEL_FORMAT_RGBA16 {
                let ptr = rawBuffer.bindMemory(to: UInt16.self)
                for y in stride(from: 0, to: height, by: stepY) {
                    let rowBase = y * width * 4
                    for x in stride(from: 0, to: width, by: stepX) {
                        let i = rowBase + x * 4
                        let a = Double(ptr[i + 3])
                        guard a > 0 else { continue }
                        let peak = Double(max(ptr[i], max(ptr[i + 1], ptr[i + 2])))
                        let unpremul = min(1.0, peak / a)
                        if unpremul > maxCode { maxCode = unpremul }
                    }
                }
            } else if pixelFormat == BI_PIXEL_FORMAT_RGBA8 {
                let ptr = rawBuffer.bindMemory(to: UInt8.self)
                for y in stride(from: 0, to: height, by: stepY) {
                    let rowBase = y * width * 4
                    for x in stride(from: 0, to: width, by: stepX) {
                        let i = rowBase + x * 4
                        let a = Double(ptr[i + 3])
                        guard a > 0 else { continue }
                        let peak = Double(max(ptr[i], max(ptr[i + 1], ptr[i + 2])))
                        let unpremul = min(1.0, peak / a)
                        if unpremul > maxCode { maxCode = unpremul }
                    }
                }
            }
        }

        let peakNits = pqEOTFNits(maxCode)
        return max(1.0, min(16.0, Float(peakNits / 203.0)))
    }

    // MARK: - Preview Downsampling

    private static func makePreviewImage(
        from image: CGImage,
        targetWidth: Int,
        targetHeight: Int,
        sourceColorSpace: CGColorSpace,
        pixelFormat: BIPixelFormat,
        colorPrimaries: UInt16,
        isHDR: Bool,
        contentHeadroom: Float
    ) throws -> CGImage {
        let rect = CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
        if isHDR {
            let workingSpace: CGColorSpace
            if CGColorSpaceIsPQBased(sourceColorSpace) || CGColorSpaceIsHLGBased(sourceColorSpace) || colorPrimaries == 9 {
                workingSpace = CGColorSpace(name: CGColorSpace.extendedLinearITUR_2020)
                    ?? CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
            } else if sourceColorSpace.isWideGamutRGB || colorPrimaries == 12 {
                workingSpace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
                    ?? CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
            } else {
                workingSpace = CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!
            }
            let info = CGImageAlphaInfo.premultipliedLast.rawValue
                | CGBitmapInfo.floatComponents.rawValue
                | CGBitmapInfo.byteOrder16Little.rawValue
            guard let context = CGContext(
                data: nil,
                width: targetWidth,
                height: targetHeight,
                bitsPerComponent: 16,
                bytesPerRow: targetWidth * 8,
                space: workingSpace,
                bitmapInfo: info
            ) else {
                throw ViewerError.localized(.errorCannotAllocateDisplayBitmap)
            }
            context.interpolationQuality = .high
            if !context.draw(image, in: rect, by: .none, options: nil) {
                context.draw(image, in: rect)
            }
            guard let reduced = context.makeImage() else {
                throw ViewerError.localized(.errorCannotResizeImage)
            }
            return CGImageCreateCopyWithContentHeadroom(contentHeadroom, reduced) ?? reduced
        }

        if sourceColorSpace.isWideGamutRGB || pixelFormat == BI_PIXEL_FORMAT_RGBA16 {
            let workingSpace = sourceColorSpace.isWideGamutRGB
                ? (CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpace(name: CGColorSpace.sRGB)!)
                : CGColorSpace(name: CGColorSpace.sRGB)!
            let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
            guard let context = CGContext(
                data: nil,
                width: targetWidth,
                height: targetHeight,
                bitsPerComponent: 16,
                bytesPerRow: targetWidth * 8,
                space: workingSpace,
                bitmapInfo: info
            ) else {
                throw ViewerError.localized(.errorCannotAllocateDisplayBitmap)
            }
            context.interpolationQuality = .high
            context.draw(image, in: rect)
            guard let reduced = context.makeImage() else {
                throw ViewerError.localized(.errorCannotResizeImage)
            }
            return reduced
        }

        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(
            data: nil,
            width: targetWidth,
            height: targetHeight,
            bitsPerComponent: 8,
            bytesPerRow: targetWidth * 4,
            space: srgb,
            bitmapInfo: info
        ) else {
            throw ViewerError.localized(.errorCannotAllocateDisplayBitmap)
        }
        context.interpolationQuality = .high
        context.draw(image, in: rect)
        guard let reduced = context.makeImage() else {
            throw ViewerError.localized(.errorCannotResizeImage)
        }
        return reduced
    }
}
