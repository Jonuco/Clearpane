import Foundation

public enum OverlayField: String, CaseIterable, Sendable {
    case none
    case fileName
    case dimensions
    case fileSize
    case dateTaken
    case camera
    case lens
    case exposure
    case shutterSpeed
    case aperture
    case iso
    case focalLength

    public static let defaultSlots: [OverlayField] = [.fileName, .camera, .exposure]
}

public struct PhotoMetadata: Sendable, Equatable {
    public let fileName: String
    public let width: Int
    public let height: Int
    public let fileSize: Int
    public let dateTaken: String?
    public let camera: String?
    public let lens: String?
    public let shutterSpeed: String?
    public let aperture: String?
    public let iso: String?
    public let focalLength: String?

    public init(
        fileName: String,
        width: Int,
        height: Int,
        fileSize: Int,
        dateTaken: String? = nil,
        camera: String? = nil,
        lens: String? = nil,
        shutterSpeed: String? = nil,
        aperture: String? = nil,
        iso: String? = nil,
        focalLength: String? = nil
    ) {
        self.fileName = fileName
        self.width = width
        self.height = height
        self.fileSize = fileSize
        self.dateTaken = dateTaken
        self.camera = camera
        self.lens = lens
        self.shutterSpeed = shutterSpeed
        self.aperture = aperture
        self.iso = iso
        self.focalLength = focalLength
    }

    public var exposureSummary: String? {
        let parts = [aperture, shutterSpeed, iso, focalLength].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    public func formattedValue(for field: OverlayField) -> String? {
        switch field {
        case .none:
            return nil
        case .fileName:
            return fileName.isEmpty ? nil : fileName
        case .dimensions:
            guard width > 0, height > 0 else { return nil }
            return "\(width) × \(height)"
        case .fileSize:
            guard fileSize > 0 else { return nil }
            return ByteCountFormatter.string(fromByteCount: Int64(fileSize), countStyle: .file)
        case .dateTaken:
            return dateTaken
        case .camera:
            return camera
        case .lens:
            return lens
        case .exposure:
            return exposureSummary
        case .shutterSpeed:
            return shutterSpeed
        case .aperture:
            return aperture
        case .iso:
            return iso
        case .focalLength:
            return focalLength
        }
    }

    public func lines(for slots: [OverlayField]) -> [String] {
        let capped = Array(slots.prefix(3))
        let hasActiveSlot = capped.contains { $0 != .none }
        guard hasActiveSlot else { return [] }

        let rendered = capped.compactMap { field -> String? in
            guard field != .none, let value = formattedValue(for: field), !value.isEmpty else {
                return nil
            }
            return value
        }

        if rendered.isEmpty {
            var fallback: [String] = []
            if !fileName.isEmpty { fallback.append(fileName) }
            if width > 0, height > 0 { fallback.append("\(width) × \(height)") }
            return fallback
        }
        return rendered
    }

    public static let sample = PhotoMetadata(
        fileName: "DSC_0482.jpg",
        width: 6000,
        height: 4000,
        fileSize: 8_420_000,
        dateTaken: "2026-05-14 18:32:10",
        camera: "Nikon Z6 II",
        lens: "NIKKOR Z 50mm f/1.8 S",
        shutterSpeed: "1/250 s",
        aperture: "f/2.8",
        iso: "ISO 400",
        focalLength: "50 mm"
    )

    public static func extract(
        from data: Data,
        url: URL,
        width: Int,
        height: Int,
        fileSize: Int,
        fallbackDate: Date?
    ) -> PhotoMetadata {
        let fileName = url.lastPathComponent
        let exif = data.withUnsafeBytes { rawBuffer -> ParsedExif in
            guard let base = rawBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                return ParsedExif()
            }
            let bytes = UnsafeBufferPointer(start: base, count: rawBuffer.count)
            guard let tiffSlice = locateTIFFPayload(in: bytes) else {
                return ParsedExif()
            }
            return parseTIFF(tiffSlice)
        }

        let formattedDate = exif.dateTaken ?? fallbackDate.map { Self.formatFallbackDate($0) }
        return PhotoMetadata(
            fileName: fileName,
            width: width,
            height: height,
            fileSize: fileSize,
            dateTaken: formattedDate,
            camera: exif.camera,
            lens: exif.lens,
            shutterSpeed: exif.shutterSpeed,
            aperture: exif.aperture,
            iso: exif.iso,
            focalLength: exif.focalLengthFormatted
        )
    }

    private static func formatFallbackDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    // MARK: - Container EXIF Location

    private static let exifPrefix: [UInt8] = [0x45, 0x78, 0x69, 0x66, 0x00, 0x00] // "Exif\0\0"

    private static func locateTIFFPayload(in bytes: UnsafeBufferPointer<UInt8>) -> UnsafeBufferPointer<UInt8>? {
        let count = bytes.count
        guard count >= 12 else { return nil }

        // JPEG: 0xFF 0xD8
        if bytes[0] == 0xFF, bytes[1] == 0xD8 {
            return locateJPEGExif(in: bytes)
        }
        // WebP: "RIFF....WEBP"
        if matchesASCII(bytes, at: 0, "RIFF"), matchesASCII(bytes, at: 8, "WEBP") {
            return locateWebPExif(in: bytes)
        }
        // PNG: 89 50 4E 47 0D 0A 1A 0A
        let pngSig: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        if matchesBytes(bytes, at: 0, pngSig) {
            return locatePNGExif(in: bytes)
        }
        // AVIF / ISOBMFF: scan first 512 KiB for "Exif\0\0" followed by a valid TIFF header
        return locateISOBMFFExif(in: bytes)
    }

    private static func locateJPEGExif(in bytes: UnsafeBufferPointer<UInt8>) -> UnsafeBufferPointer<UInt8>? {
        var i = 2
        let n = bytes.count
        while i < n {
            guard bytes[i] == 0xFF else { break }
            i += 1
            while i < n && bytes[i] == 0xFF { i += 1 }
            guard i < n else { break }
            let marker = bytes[i]
            i += 1
            if marker == 0xDA || marker == 0xD9 { break } // SOS or EOI
            if marker == 0x01 || (marker >= 0xD0 && marker <= 0xD7) { continue }
            guard n - i >= 2 else { break }
            let len = Int(u16(bytes, at: i, littleEndian: false))
            guard len >= 2, len <= n - i else { break }
            if marker == 0xE1, len >= 8, matchesBytes(bytes, at: i + 2, exifPrefix) {
                return slice(bytes, from: i + 8, length: len - 8)
            }
            i += len
        }
        return nil
    }

    private static func locateWebPExif(in bytes: UnsafeBufferPointer<UInt8>) -> UnsafeBufferPointer<UInt8>? {
        var i = 12
        let n = bytes.count
        while i <= n, n - i >= 8 {
            let chunkLen = Int(u32(bytes, at: i + 4, littleEndian: true))
            guard chunkLen >= 0, chunkLen <= n - i - 8 else { break }
            if matchesASCII(bytes, at: i, "EXIF") {
                var start = i + 8
                var length = chunkLen
                if length >= 6, matchesBytes(bytes, at: start, exifPrefix) {
                    start += 6
                    length -= 6
                }
                return slice(bytes, from: start, length: length)
            }
            let padded = chunkLen + (chunkLen & 1)
            guard padded <= n - i - 8 else { break }
            i += 8 + padded
        }
        return nil
    }

    private static func locatePNGExif(in bytes: UnsafeBufferPointer<UInt8>) -> UnsafeBufferPointer<UInt8>? {
        var i = 8
        let n = bytes.count
        while i <= n, n - i >= 12 {
            let chunkLen = Int(u32(bytes, at: i, littleEndian: false))
            guard chunkLen >= 0, chunkLen <= n - i - 12 else { break }
            if matchesASCII(bytes, at: i + 4, "eXIf") {
                var start = i + 8
                var length = chunkLen
                if length >= 6, matchesBytes(bytes, at: start, exifPrefix) {
                    start += 6
                    length -= 6
                }
                return slice(bytes, from: start, length: length)
            }
            if matchesASCII(bytes, at: i + 4, "IEND") { break }
            i += 12 + chunkLen
        }
        return nil
    }

    private static func locateISOBMFFExif(in bytes: UnsafeBufferPointer<UInt8>) -> UnsafeBufferPointer<UInt8>? {
        let limit = min(bytes.count, 512 * 1024)
        guard limit >= 14 else { return nil }
        let searchEnd = limit - 10
        var i = 0
        while i <= searchEnd {
            if bytes[i] == 0x45, matchesBytes(bytes, at: i, exifPrefix) {
                let tiffStart = i + 6
                if isValidTIFFHeader(bytes, at: tiffStart) {
                    return slice(bytes, from: tiffStart, length: bytes.count - tiffStart)
                }
            }
            i += 1
        }
        return nil
    }

    // MARK: - TIFF / EXIF IFD Parsing

    private struct ParsedExif {
        var make: String?
        var model: String?
        var dateTime: String?
        var dateTimeOriginal: String?
        var dateTimeDigitized: String?
        var exposureTime: (num: UInt32, den: UInt32)?
        var fNumber: (num: UInt32, den: UInt32)?
        var isoValue: UInt32?
        var focalLength: (num: UInt32, den: UInt32)?
        var focalLength35mm: UInt32?
        var lensMake: String?
        var lensModel: String?

        var camera: String? {
            combineMakeAndModel(make: make, model: model)
        }

        var lens: String? {
            combineMakeAndModel(make: lensMake, model: lensModel)
        }

        var dateTaken: String? {
            formatExifDate(dateTimeOriginal ?? dateTimeDigitized ?? dateTime)
        }

        var shutterSpeed: String? {
            guard let (num, den) = exposureTime, num > 0, den > 0 else { return nil }
            let value = Double(num) / Double(den)
            guard value.isFinite, value > 0 else { return nil }
            if value < 1.0 {
                let reciprocal = max(1, Int((Double(den) / Double(num)).rounded()))
                return "1/\(reciprocal) s"
            }
            return "\(formatDecimal(value, maxPlaces: 1)) s"
        }

        var aperture: String? {
            guard let (num, den) = fNumber, num > 0, den > 0 else { return nil }
            let value = Double(num) / Double(den)
            guard value.isFinite, value > 0 else { return nil }
            return "f/\(formatDecimal(value, maxPlaces: 1))"
        }

        var iso: String? {
            guard let isoValue, isoValue > 0 else { return nil }
            return "ISO \(isoValue)"
        }

        var focalLengthFormatted: String? {
            if let (num, den) = focalLength, num > 0, den > 0 {
                let value = Double(num) / Double(den)
                if value.isFinite, value > 0 {
                    return "\(formatDecimal(value, maxPlaces: 1)) mm"
                }
            }
            if let focalLength35mm, focalLength35mm > 0 {
                return "\(focalLength35mm) mm"
            }
            return nil
        }
    }

    private static func isValidTIFFHeader(_ bytes: UnsafeBufferPointer<UInt8>, at offset: Int) -> Bool {
        guard offset >= 0, bytes.count - offset >= 8 else { return false }
        let le = bytes[offset] == 0x49 && bytes[offset + 1] == 0x49
        let be = bytes[offset] == 0x4D && bytes[offset + 1] == 0x4D
        guard le || be else { return false }
        return u16(bytes, at: offset + 2, littleEndian: le) == 42
    }

    private static func parseTIFF(_ bytes: UnsafeBufferPointer<UInt8>) -> ParsedExif {
        var result = ParsedExif()
        guard bytes.count >= 8 else { return result }
        let le: Bool
        if bytes[0] == 0x49, bytes[1] == 0x49 { le = true }
        else if bytes[0] == 0x4D, bytes[1] == 0x4D { le = false }
        else { return result }

        guard u16(bytes, at: 2, littleEndian: le) == 42 else { return result }
        let ifd0Offset = Int(u32(bytes, at: 4, littleEndian: le))
        var exifIFDOffset: Int?

        parseIFD(bytes, offset: ifd0Offset, littleEndian: le) { tag, type, count, valueFieldOffset in
            switch tag {
            case 0x010F:
                result.make = readASCII(bytes, type: type, count: count, valueFieldOffset: valueFieldOffset, littleEndian: le)
            case 0x0110:
                result.model = readASCII(bytes, type: type, count: count, valueFieldOffset: valueFieldOffset, littleEndian: le)
            case 0x0132:
                result.dateTime = readASCII(bytes, type: type, count: count, valueFieldOffset: valueFieldOffset, littleEndian: le)
            case 0x8769:
                if let ptr = readInteger(bytes, type: type, count: count, valueFieldOffset: valueFieldOffset, littleEndian: le) {
                    exifIFDOffset = Int(ptr)
                }
            default:
                break
            }
        }

        if let exifIFDOffset {
            parseIFD(bytes, offset: exifIFDOffset, littleEndian: le) { tag, type, count, valueFieldOffset in
                switch tag {
                case 0x829A:
                    result.exposureTime = readRational(bytes, type: type, count: count, valueFieldOffset: valueFieldOffset, littleEndian: le)
                case 0x829D:
                    result.fNumber = readRational(bytes, type: type, count: count, valueFieldOffset: valueFieldOffset, littleEndian: le)
                case 0x8827:
                    result.isoValue = readInteger(bytes, type: type, count: count, valueFieldOffset: valueFieldOffset, littleEndian: le)
                case 0x9003:
                    result.dateTimeOriginal = readASCII(bytes, type: type, count: count, valueFieldOffset: valueFieldOffset, littleEndian: le)
                case 0x9004:
                    result.dateTimeDigitized = readASCII(bytes, type: type, count: count, valueFieldOffset: valueFieldOffset, littleEndian: le)
                case 0x920A:
                    result.focalLength = readRational(bytes, type: type, count: count, valueFieldOffset: valueFieldOffset, littleEndian: le)
                case 0xA405:
                    result.focalLength35mm = readInteger(bytes, type: type, count: count, valueFieldOffset: valueFieldOffset, littleEndian: le)
                case 0xA433:
                    result.lensMake = readASCII(bytes, type: type, count: count, valueFieldOffset: valueFieldOffset, littleEndian: le)
                case 0xA434:
                    result.lensModel = readASCII(bytes, type: type, count: count, valueFieldOffset: valueFieldOffset, littleEndian: le)
                default:
                    break
                }
            }
        }

        return result
    }

    private static func parseIFD(
        _ bytes: UnsafeBufferPointer<UInt8>,
        offset: Int,
        littleEndian le: Bool,
        visitor: (_ tag: UInt16, _ type: UInt16, _ count: Int, _ valueFieldOffset: Int) -> Void
    ) {
        guard offset >= 0, bytes.count - offset >= 2 else { return }
        let entryCount = Int(u16(bytes, at: offset, littleEndian: le))
        let maxEntries = min(entryCount, 512)
        var pos = offset + 2
        for _ in 0..<maxEntries {
            guard pos <= bytes.count, bytes.count - pos >= 12 else { break }
            let tag = u16(bytes, at: pos, littleEndian: le)
            let type = u16(bytes, at: pos + 2, littleEndian: le)
            let rawCount = u32(bytes, at: pos + 4, littleEndian: le)
            if rawCount <= 4096 {
                visitor(tag, type, Int(rawCount), pos + 8)
            }
            pos += 12
        }
    }

    private static func readASCII(
        _ bytes: UnsafeBufferPointer<UInt8>,
        type: UInt16,
        count: Int,
        valueFieldOffset: Int,
        littleEndian le: Bool
    ) -> String? {
        guard (type == 2 || type == 1 || type == 7), count > 0 else { return nil }
        let dataOffset: Int
        if count <= 4 {
            dataOffset = valueFieldOffset
        } else {
            dataOffset = Int(u32(bytes, at: valueFieldOffset, littleEndian: le))
        }
        guard dataOffset >= 0, dataOffset <= bytes.count, count <= bytes.count - dataOffset else { return nil }
        var raw = [UInt8]()
        raw.reserveCapacity(count)
        for idx in 0..<count {
            let b = bytes[dataOffset + idx]
            if b == 0 { break }
            raw.append(b)
        }
        let text = String(decoding: raw, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static func readInteger(
        _ bytes: UnsafeBufferPointer<UInt8>,
        type: UInt16,
        count: Int,
        valueFieldOffset: Int,
        littleEndian le: Bool
    ) -> UInt32? {
        guard count >= 1 else { return nil }
        switch type {
        case 3: // SHORT (2 bytes)
            let dataOffset: Int
            if count * 2 <= 4 {
                dataOffset = valueFieldOffset
            } else {
                dataOffset = Int(u32(bytes, at: valueFieldOffset, littleEndian: le))
            }
            guard dataOffset >= 0, bytes.count - dataOffset >= 2 else { return nil }
            return UInt32(u16(bytes, at: dataOffset, littleEndian: le))
        case 4: // LONG (4 bytes)
            let dataOffset: Int
            if count * 4 <= 4 {
                dataOffset = valueFieldOffset
            } else {
                dataOffset = Int(u32(bytes, at: valueFieldOffset, littleEndian: le))
            }
            guard dataOffset >= 0, bytes.count - dataOffset >= 4 else { return nil }
            return u32(bytes, at: dataOffset, littleEndian: le)
        default:
            return nil
        }
    }

    private static func readRational(
        _ bytes: UnsafeBufferPointer<UInt8>,
        type: UInt16,
        count: Int,
        valueFieldOffset: Int,
        littleEndian le: Bool
    ) -> (num: UInt32, den: UInt32)? {
        guard (type == 5 || type == 10), count >= 1 else { return nil }
        let dataOffset = Int(u32(bytes, at: valueFieldOffset, littleEndian: le))
        guard dataOffset >= 0, bytes.count - dataOffset >= 8 else { return nil }
        let num = u32(bytes, at: dataOffset, littleEndian: le)
        let den = u32(bytes, at: dataOffset + 4, littleEndian: le)
        guard den != 0 else { return nil }
        return (num, den)
    }

    // MARK: - Formatting & Byte Helpers

    private static func combineMakeAndModel(make: String?, model: String?) -> String? {
        let cleanMake = make?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = model?.trimmingCharacters(in: .whitespacesAndNewlines)
        switch (cleanMake, cleanModel) {
        case let (.some(mk), .some(md)) where !mk.isEmpty && !md.isEmpty:
            if md.lowercased().hasPrefix(mk.lowercased()) { return md }
            return "\(mk) \(md)"
        case let (_, .some(md)) where !md.isEmpty:
            return md
        case let (.some(mk), _) where !mk.isEmpty:
            return mk
        default:
            return nil
        }
    }

    private static func formatExifDate(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 10 else { return trimmed.isEmpty ? nil : trimmed }
        let prefix = trimmed.prefix(10)
        let normalizedPrefix = prefix.replacingOccurrences(of: ":", with: "-")
        let rest = trimmed.dropFirst(10)
        return normalizedPrefix + rest
    }

    private static func formatDecimal(_ value: Double, maxPlaces: Int) -> String {
        let factor = pow(10.0, Double(maxPlaces))
        let rounded = (value * factor).rounded() / factor
        if abs(rounded - rounded.rounded()) < 0.05 {
            return "\(Int(rounded.rounded()))"
        }
        return String(format: "%.\(maxPlaces)f", locale: Locale(identifier: "en_US_POSIX"), rounded)
    }

    private static func u16(_ bytes: UnsafeBufferPointer<UInt8>, at offset: Int, littleEndian: Bool) -> UInt16 {
        let b0 = UInt16(bytes[offset])
        let b1 = UInt16(bytes[offset + 1])
        return littleEndian ? (b0 | (b1 << 8)) : ((b0 << 8) | b1)
    }

    private static func u32(_ bytes: UnsafeBufferPointer<UInt8>, at offset: Int, littleEndian: Bool) -> UInt32 {
        if littleEndian {
            return UInt32(u16(bytes, at: offset, littleEndian: true))
                | (UInt32(u16(bytes, at: offset + 2, littleEndian: true)) << 16)
        } else {
            return (UInt32(u16(bytes, at: offset, littleEndian: false)) << 16)
                | UInt32(u16(bytes, at: offset + 2, littleEndian: false))
        }
    }

    private static func matchesASCII(_ bytes: UnsafeBufferPointer<UInt8>, at offset: Int, _ ascii: StaticString) -> Bool {
        let len = ascii.utf8CodeUnitCount
        guard offset >= 0, bytes.count - offset >= len else { return false }
        return ascii.withUTF8Buffer { target in
            for idx in 0..<len where bytes[offset + idx] != target[idx] {
                return false
            }
            return true
        }
    }

    private static func matchesBytes(_ bytes: UnsafeBufferPointer<UInt8>, at offset: Int, _ prefix: [UInt8]) -> Bool {
        guard offset >= 0, bytes.count - offset >= prefix.count else { return false }
        for idx in 0..<prefix.count where bytes[offset + idx] != prefix[idx] {
            return false
        }
        return true
    }

    private static func slice(_ bytes: UnsafeBufferPointer<UInt8>, from offset: Int, length: Int) -> UnsafeBufferPointer<UInt8>? {
        guard offset >= 0, length >= 0, offset <= bytes.count, length <= bytes.count - offset,
              let base = bytes.baseAddress else { return nil }
        return UnsafeBufferPointer(start: base.advanced(by: offset), count: length)
    }
}
