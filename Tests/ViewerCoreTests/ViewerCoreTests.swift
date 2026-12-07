import Foundation
import CoreGraphics
import ImageIO
import ViewerCore

private final class ScratchSpace {
    var directories: [URL] = []
    deinit { for url in directories { try? FileManager.default.removeItem(at: url) } }
}
private struct CheckFailure: Error, CustomStringConvertible {
    let description: String
}
private func expectEqual<T: Equatable>(_ a: T, _ b: T, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) throws {
    guard a == b else { throw CheckFailure(description: "\(file):\(line): \(a) != \(b) \(message)") }
}
private func expectLess<T: Comparable>(_ a: T, _ b: T, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) throws {
    guard a < b else { throw CheckFailure(description: "\(file):\(line): \(a) >= \(b) \(message)") }
}
private func expectGreater<T: Comparable>(_ a: T, _ b: T, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) throws {
    guard a > b else { throw CheckFailure(description: "\(file):\(line): \(a) <= \(b) \(message)") }
}
private func expectTrue(_ value: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
    guard value else { throw CheckFailure(description: "\(file):\(line): expected true") }
}
private func expectThrows<T>(_ expression: @autoclosure () throws -> T, file: StaticString = #filePath, line: UInt = #line) throws {
    do { _ = try expression() } catch { return }
    throw CheckFailure(description: "\(file):\(line): expected an error")
}
struct ViewerCoreTests {
    private let scratch = ScratchSpace()
    private func fixture(_ name: String) -> URL {
        Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures")!
    }
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        scratch.directories.append(url)
        return url
    }
    func testRealJPEGPNGWebPAndAVIF() throws {
        for ext in ["jpg", "png", "webp", "avif"] {
            let decoded = try ImageDecoder.decode(fixture("sample.\(ext)"))
            try expectEqual(decoded.originalWidth, 16, ext)
            try expectEqual(decoded.originalHeight, 12, ext)
            try expectEqual(decoded.image.width, 16, ext)
            // Top-left quadrant is red. Allows a small lossy JPEG conversion error.
            let bytes = decoded.image.dataProvider!.data! as Data
            try expectGreater(bytes[0], 220, ext)
            try expectLess(bytes[1], 35, ext)
            try expectLess(bytes[2], 35, ext)
            try expectEqual(bytes[3], 255, ext)
        }
    }
    func testWebPExifOrientation() throws {
        let original = try Data(contentsOf: fixture("sample.webp"))
        func little32(_ value: Int) -> Data {
            Data((0..<4).map { UInt8((value >> ($0 * 8)) & 255) })
        }
        let exif = Data([0x49,0x49,42,0,8,0,0,0,1,0,0x12,1,3,0,1,0,0,0,6,0,0,0,0,0,0,0])
        var body = Data("WEBPVP8X".utf8)
        body.append(little32(10))
        body.append(contentsOf: [8,0,0,0,15,0,0,11,0,0])
        body.append(original.dropFirst(12))
        body.append(Data("EXIF".utf8)); body.append(little32(exif.count)); body.append(exif)
        var input = Data("RIFF".utf8); input.append(little32(body.count)); input.append(body)
        let url = try temporaryDirectory().appendingPathComponent("rotated.webp")
        try input.write(to: url)
        let decoded = try ImageDecoder.decode(url)
        try expectEqual(decoded.image.width, 12)
        try expectEqual(decoded.image.height, 16)
        let bytes = decoded.image.dataProvider!.data! as Data
        try expectEqual(Array(bytes.prefix(4)), [0,0,255,255])
    }
    func testAVIFContainerTransforms() throws {
        for (name, width, height, red, green) in [
            ("rotate.avif", 12, 16, 0, 255), ("mirror.avif", 16, 12, 0, 255),
            ("transpose.avif", 12, 16, 255, 0), ("crop.avif", 8, 6, 255, 0)
        ] {
            let decoded = try ImageDecoder.decode(fixture(name))
            try expectEqual(decoded.image.width, width, name)
            try expectEqual(decoded.image.height, height, name)
            let bytes = decoded.image.dataProvider!.data! as Data
            try expectEqual(Int(bytes[0]), red, name)
            try expectEqual(Int(bytes[1]), green, name)
        }
    }
    func testDisplayBitmapIsBounded() throws {
        let decoded = try ImageDecoder.decode(fixture("sample.avif"), maximumDimension: 8)
        try expectEqual(decoded.originalWidth, 16)
        try expectEqual(decoded.image.width, 8)
        try expectEqual(decoded.image.height, 6)
    }
    func testPremultipliedAlpha() throws {
        let decoded = try ImageDecoder.decode(fixture("alpha.png"))
        let bytes = decoded.image.dataProvider!.data! as Data
        try expectEqual(Array(bytes.prefix(4)), [128, 64, 32, 128])
    }
    func testAllEightJPEGOrientations() throws {
        let source = try Data(contentsOf: fixture("sample.jpg"))
        let dir = try temporaryDirectory()
        // Expected color of transformed top-left pixel (red, green, blue, white).
        let colors: [[UInt8]] = [[255,0,0], [0,255,0], [255,255,255], [0,0,255],
                                [255,0,0], [0,0,255], [255,255,255], [0,255,0]]
        for orientation in 1...8 {
            var exif = Data([0x45,0x78,0x69,0x66,0,0, 0x49,0x49,42,0,8,0,0,0,
                             1,0, 0x12,1,3,0,1,0,0,0,UInt8(orientation),0,0,0, 0,0,0,0])
            let length = exif.count + 2
            exif.insert(contentsOf: [0xff,0xe1,UInt8(length >> 8),UInt8(length & 255)], at: 0)
            var input = Data(source.prefix(2)); input.append(exif); input.append(source.dropFirst(2))
            let url = dir.appendingPathComponent("orientation-\(orientation).jpg")
            try input.write(to: url)
            let image = try ImageDecoder.decode(url)
            try expectEqual(image.image.width, orientation >= 5 ? 12 : 16)
            try expectEqual(image.image.height, orientation >= 5 ? 16 : 12)
            let bytes = image.image.dataProvider!.data! as Data
            for c in 0..<3 { try expectLess(abs(Int(bytes[c]) - Int(colors[orientation-1][c])), 35, "orientation \(orientation), channel \(c)") }
        }
    }
    func testCorruptAndTruncatedFilesFail() throws {
        let dir = try temporaryDirectory()
        let url = dir.appendingPathComponent("bad.avif")
        for bytes in [Data(), Data("not an image".utf8), Data([0xff,0xd8,0xff,0xe1,0xff,0xff]),
                      Data("RIFFxxxxWEBPxxxx".utf8), try Data(contentsOf: fixture("sample.avif")).prefix(40)] {
            try bytes.write(to: url)
            try expectThrows(try ImageDecoder.decode(url))
        }
    }
    func testOversizedEncodedFileIsRejectedBeforeRead() throws {
        let dir = try temporaryDirectory(), url = dir.appendingPathComponent("huge.jpg")
        try expectTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
        let file = try FileHandle(forWritingTo: url)
        try file.truncate(atOffset: 129 * 1024 * 1024); try file.close()
        try expectThrows(try ImageDecoder.decode(url))
    }
    func testNaturalFolderOrderFilteringAndBounds() throws {
        let dir = try temporaryDirectory()
        for name in ["photo10.JPG", "photo2.avif", "photo1.webp", "notes.txt", ".hidden.jpg"] {
            try Data([1]).write(to: dir.appendingPathComponent(name))
        }
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("directory.jpg"), withIntermediateDirectories: false)
        var index = try FolderIndex(opening: dir.appendingPathComponent("photo2.avif"))
        try expectEqual(index.files.map(\.lastPathComponent), ["photo1.webp", "photo2.avif", "photo10.JPG"])
        try expectEqual(index.position, 1)
        index.move(1); try expectEqual(index.current.lastPathComponent, "photo10.JPG")
        index.move(1); try expectEqual(index.position, 2)
        index.move(-100); try expectEqual(index.position, 0)
        let hidden = try FolderIndex(opening: dir.appendingPathComponent(".hidden.jpg"))
        try expectEqual(hidden.current.lastPathComponent, ".hidden.jpg")
        try expectEqual(hidden.files.count, 4)
    }
    func testNativeResolutionRetainsDetailBeyondPreviewLimit() throws {
        let url = fixture("wide.bmp")
        let preview = try ImageDecoder.decode(url, maximumDimension: 64)
        let detail = try ImageDecoder.decode(url, maximumDimension: nil)
        try expectEqual(preview.image.width, 64)
        try expectEqual(detail.image.width, 5000)
        try expectEqual(detail.image.height, 2)
        let pixels = detail.image.dataProvider!.data! as Data
        // The single-pixel green detail survives; upscaling a preview cannot recover it.
        try expectEqual(Array(pixels[(2500 * 4)..<(2500 * 4 + 4)]), [0,255,0,255])
    }
    func testRetinaZoomAnchorsClickedDetail() throws {
        var viewport = PhotoViewport()
        viewport.setImage(pixels: CGSize(width: 4000, height: 3000))
        viewport.update(size: CGSize(width: 1000, height: 750), backingScale: 2)
        try expectEqual(viewport.imageRect, CGRect(x: 0, y: 0, width: 1000, height: 750))
        viewport.zoom(at: CGPoint(x: 600, y: 400))
        try expectTrue(viewport.isZoomed)
        try expectEqual(viewport.imageRect.size, CGSize(width: 2000, height: 1500))
        try expectEqual(viewport.imageRect.minX + viewport.imageRect.width * 0.6, 600)
        try expectEqual(viewport.imageRect.minY + viewport.imageRect.height * (400.0 / 750.0), 400)
        viewport.reset()
        try expectTrue(!viewport.isZoomed)
        try expectEqual(viewport.imageRect.size, CGSize(width: 1000, height: 750))
    }
    func testPanningStopsAtEdgesAndCentersShortDimension() throws {
        var viewport = PhotoViewport()
        viewport.setImage(pixels: CGSize(width: 4000, height: 1000))
        viewport.update(size: CGSize(width: 1000, height: 750), backingScale: 2)
        viewport.zoom(at: CGPoint(x: 500, y: 375))
        viewport.pan(by: CGSize(width: 100000, height: 100000))
        try expectEqual(viewport.imageRect.origin, CGPoint(x: 0, y: 125))
        viewport.pan(by: CGSize(width: -100000, height: -100000))
        try expectEqual(viewport.imageRect.origin, CGPoint(x: -1000, y: 125))
        viewport.reset()
        viewport.pan(by: CGSize(width: 100, height: 100))
        try expectEqual(viewport.imageRect.origin, CGPoint(x: 0, y: 250))
    }
    func testResizeAndScreenChangePreserveInspectedCenter() throws {
        var viewport = PhotoViewport()
        viewport.setImage(pixels: CGSize(width: 4000, height: 3000))
        viewport.update(size: CGSize(width: 1000, height: 750), backingScale: 2)
        viewport.zoom(at: CGPoint(x: 500, y: 375))
        viewport.update(size: CGSize(width: 800, height: 600), backingScale: 2)
        try expectEqual(viewport.imageRect, CGRect(x: -600, y: -450, width: 2000, height: 1500))
        viewport.update(size: CGSize(width: 800, height: 600), backingScale: 1)
        try expectEqual(viewport.imageRect, CGRect(x: -1600, y: -1200, width: 4000, height: 3000))
        viewport.setImage(pixels: CGSize(width: 1600, height: 1200))
        try expectTrue(!viewport.isZoomed)
        try expectEqual(viewport.imageRect, CGRect(x: 0, y: 0, width: 800, height: 600))
    }
    func testMissingAndUnsupportedFiles() throws {
        let dir = try temporaryDirectory()
        try expectThrows(try FolderIndex(opening: dir.appendingPathComponent("missing.jpg")))
        try expectThrows(try FolderIndex(opening: dir.appendingPathComponent("notes.txt")))
    }
    func testCustomZoomScaleAndMinimapCentering() throws {
        var viewport = PhotoViewport()
        viewport.setImage(pixels: CGSize(width: 400, height: 300))
        viewport.update(size: CGSize(width: 1000, height: 750), backingScale: 2)
        try expectEqual(viewport.fitZoomScale, 5.0)
        viewport.zoom(at: CGPoint(x: 500, y: 375), scale: 8.0)
        try expectTrue(viewport.isZoomed)
        try expectEqual(viewport.zoomScale, 8.0)
        // nativeSize is 200x150, at 8.0x => 1600x1200
        try expectEqual(viewport.imageRect.size, CGSize(width: 1600, height: 1200))
        let vis = viewport.normalizedVisibleRect
        try expectTrue(abs(vis.width - 1000.0 / 1600.0) < 0.01)
        try expectTrue(abs(vis.height - 750.0 / 1200.0) < 0.01)
        viewport.panToNormalizedCenter(CGPoint(x: 0, y: 0))
        try expectEqual(viewport.imageRect.origin, CGPoint(x: 0, y: 0))
        viewport.panToNormalizedCenter(CGPoint(x: 1, y: 1))
        try expectEqual(viewport.imageRect.origin, CGPoint(x: -600, y: -450))
        viewport.reset()
        try expectTrue(!viewport.isZoomed)
        try expectEqual(viewport.zoomScale, 1.0)
    }

    func testAllLanguagesPresentAndAllPhrasesTranslated() throws {
        try expectEqual(AppLanguage.allCases.map(\.code), ["EN", "DE", "FR", "ES", "PL", "LT", "NL", "UA"])
        func placeholders(in text: String) -> [String] {
            var found: [String] = []
            var idx = text.startIndex
            while idx < text.endIndex {
                if text[idx] == "%" {
                    let next = text.index(after: idx)
                    if next < text.endIndex {
                        let ch = text[next]
                        if ch == "@" || ch == "d" {
                            found.append("%\(ch)")
                            idx = text.index(after: next)
                            continue
                        }
                    }
                }
                idx = text.index(after: idx)
            }
            return found
        }
        guard let enTable = L10n.translationTable(for: .en) else {
            throw CheckFailure(description: "Missing English translation table")
        }
        for language in AppLanguage.allCases {
            guard let table = L10n.translationTable(for: language) else {
                throw CheckFailure(description: "Missing translation table for \(language.code)")
            }
            for key in L10n.Key.allCases {
                guard let value = table[key] else {
                    throw CheckFailure(description: "Missing translation for \(language.code).\(key.rawValue)")
                }
                try expectTrue(!value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if language != .en, let enValue = enTable[key] {
                    try expectEqual(placeholders(in: value), placeholders(in: enValue), "\(language.code).\(key.rawValue) placeholders")
                    if value == enValue {
                        throw CheckFailure(description: "Untranslated phrase \(language.code).\(key.rawValue): \(value)")
                    }
                }
            }
            for count in 0...10 {
                let text = L10n.preloadPhotosCount(count, language: language)
                try expectTrue(text.contains("\(count)"))
            }
            for transition in PhotoTransition.allCases {
                let title = L10n.string(transition.localizedTitleKey, language: language)
                try expectTrue(!title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    func testOSLanguageResolutionAndFallback() throws {
        try expectEqual(AppLanguage.resolve(preferredLanguages: ["lt-LT", "en-US"]), .lt)
        try expectEqual(AppLanguage.resolve(preferredLanguages: ["uk-UA"]), .ua)
        try expectEqual(AppLanguage.resolve(preferredLanguages: ["ua-UA"]), .ua)
        try expectEqual(AppLanguage.resolve(preferredLanguages: ["de_DE"]), .de)
        try expectEqual(AppLanguage.resolve(preferredLanguages: ["fr-CA"]), .fr)
        try expectEqual(AppLanguage.resolve(preferredLanguages: ["es-419"]), .es)
        try expectEqual(AppLanguage.resolve(preferredLanguages: ["pl-PL"]), .pl)
        try expectEqual(AppLanguage.resolve(preferredLanguages: ["nl-NL"]), .nl)
        try expectEqual(AppLanguage.resolve(preferredLanguages: ["ja-JP", "ko-KR"]), .en)
        try expectEqual(AppLanguage.resolve(preferredLanguages: ["ja-JP", "pl-PL", "en-US"]), .pl)
        try expectEqual(AppLanguage.resolve(preferredLanguages: []), .en)
        try expectEqual(AppLanguage.fromStoredCode(nil), nil)
        try expectEqual(AppLanguage.fromStoredCode("system"), nil)
        try expectEqual(AppLanguage.fromStoredCode("uk"), .ua)
        try expectEqual(AppLanguage.fromStoredCode("lt"), .lt)

        let previous = UserDefaults.standard.object(forKey: L10n.defaultsKey)
        defer {
            if let previous { UserDefaults.standard.set(previous, forKey: L10n.defaultsKey) }
            else { UserDefaults.standard.removeObject(forKey: L10n.defaultsKey) }
        }
        UserDefaults.standard.set("lt", forKey: L10n.defaultsKey)
        try expectEqual(L10n.currentLanguage, .lt)
        try expectEqual(ViewerError.localized(.errorUnsupportedFormat).localizedDescription, L10n.string(.errorUnsupportedFormat, language: .lt))
        UserDefaults.standard.set("system", forKey: L10n.defaultsKey)
        try expectEqual(L10n.currentLanguage, AppLanguage.resolve())
    }

    func testExifMetadataExtractionAndOverlayLines() throws {
        func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8)] }
        func le32(_ v: UInt32) -> [UInt8] {
            [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]
        }
        func be32(_ v: UInt32) -> [UInt8] {
            [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
        }

        // Build a valid little-endian TIFF payload with IFD0 + Exif Sub-IFD.
        struct Entry { let tag: UInt16; let type: UInt16; let count: UInt32; let payload: [UInt8] }
        func buildTIFF() -> Data {
            var buf: [UInt8] = [0x49, 0x49, 42, 0] + le32(8) // TIFF header -> IFD0 at 8
            let makeBytes = Array("Nikon\0".utf8)
            let modelBytes = Array("Z6 II\0".utf8)
            let dateBytes = Array("2026:05:14 18:32:10\0".utf8)
            let lensBytes = Array("NIKKOR Z 50mm f/1.8 S\0".utf8)
            let exposureBytes = le32(1) + le32(250)
            let fNumberBytes = le32(28) + le32(10)
            let focalBytes = le32(50) + le32(1)

            // IFD0 has 3 entries: Make, Model, ExifIFDPointer
            let ifd0Size = 2 + 3 * 12 + 4
            let ifd0Offset = 8
            var dataCursor = ifd0Offset + ifd0Size

            let makeOff = UInt32(dataCursor); dataCursor += makeBytes.count
            let modelOff = UInt32(dataCursor); dataCursor += modelBytes.count
            let exifIFDOffset = dataCursor

            // Exif Sub-IFD has 6 entries
            let exifSize = 2 + 6 * 12 + 4
            var exifDataCursor = exifIFDOffset + exifSize
            let expOff = UInt32(exifDataCursor); exifDataCursor += exposureBytes.count
            let fnOff = UInt32(exifDataCursor); exifDataCursor += fNumberBytes.count
            let dateOff = UInt32(exifDataCursor); exifDataCursor += dateBytes.count
            let focalOff = UInt32(exifDataCursor); exifDataCursor += focalBytes.count
            let lensOff = UInt32(exifDataCursor); exifDataCursor += lensBytes.count

            // Write IFD0
            buf += le16(3)
            // Make (0x010F, ASCII=2)
            buf += le16(0x010F) + le16(2) + le32(UInt32(makeBytes.count)) + le32(makeOff)
            // Model (0x0110, ASCII=2)
            buf += le16(0x0110) + le16(2) + le32(UInt32(modelBytes.count)) + le32(modelOff)
            // ExifIFDPointer (0x8769, LONG=4)
            buf += le16(0x8769) + le16(4) + le32(1) + le32(UInt32(exifIFDOffset))
            buf += le32(0) // next IFD
            buf += makeBytes + modelBytes

            // Write Exif Sub-IFD
            buf += le16(6)
            // ExposureTime (0x829A, RATIONAL=5)
            buf += le16(0x829A) + le16(5) + le32(1) + le32(expOff)
            // FNumber (0x829D, RATIONAL=5)
            buf += le16(0x829D) + le16(5) + le32(1) + le32(fnOff)
            // ISOSpeedRatings (0x8827, SHORT=3, inline)
            buf += le16(0x8827) + le16(3) + le32(1) + le16(400) + le16(0)
            // DateTimeOriginal (0x9003, ASCII=2)
            buf += le16(0x9003) + le16(2) + le32(UInt32(dateBytes.count)) + le32(dateOff)
            // FocalLength (0x920A, RATIONAL=5)
            buf += le16(0x920A) + le16(5) + le32(1) + le32(focalOff)
            // LensModel (0xA434, ASCII=2)
            buf += le16(0xA434) + le16(2) + le32(UInt32(lensBytes.count)) + le32(lensOff)
            buf += le32(0)
            buf += exposureBytes + fNumberBytes + dateBytes + focalBytes + lensBytes
            return Data(buf)
        }

        let tiff = buildTIFF()
        let dir = try temporaryDirectory()

        // 1. JPEG with APP1 EXIF
        let baseJPG = try Data(contentsOf: fixture("sample.jpg"))
        var app1 = Data([0x45, 0x78, 0x69, 0x66, 0x00, 0x00]) + tiff
        let app1Len = app1.count + 2
        app1.insert(contentsOf: [0xFF, 0xE1, UInt8(app1Len >> 8), UInt8(app1Len & 0xFF)], at: 0)
        var jpgData = Data(baseJPG.prefix(2))
        jpgData.append(app1)
        jpgData.append(baseJPG.dropFirst(2))
        let jpgURL = dir.appendingPathComponent("exif.jpg")
        try jpgData.write(to: jpgURL)
        let decodedJPG = try ImageDecoder.decode(jpgURL)
        try expectEqual(decodedJPG.metadata.camera, "Nikon Z6 II")
        try expectEqual(decodedJPG.metadata.lens, "NIKKOR Z 50mm f/1.8 S")
        try expectEqual(decodedJPG.metadata.shutterSpeed, "1/250 s")
        try expectEqual(decodedJPG.metadata.aperture, "f/2.8")
        try expectEqual(decodedJPG.metadata.iso, "ISO 400")
        try expectEqual(decodedJPG.metadata.focalLength, "50 mm")
        try expectEqual(decodedJPG.metadata.dateTaken, "2026-05-14 18:32:10")
        try expectEqual(decodedJPG.metadata.exposureSummary, "f/2.8 · 1/250 s · ISO 400 · 50 mm")
        // Verify max 3 slots cap
        let capped = decodedJPG.metadata.lines(for: [.fileName, .camera, .exposure, .lens])
        try expectEqual(capped, ["exif.jpg", "Nikon Z6 II", "f/2.8 · 1/250 s · ISO 400 · 50 mm"])

        // 2. WebP with EXIF chunk
        let baseWebP = try Data(contentsOf: fixture("sample.webp"))
        var webpBody = Data("WEBPVP8X".utf8)
        webpBody.append(contentsOf: le32(10))
        webpBody.append(contentsOf: [8, 0, 0, 0, 15, 0, 0, 11, 0, 0])
        webpBody.append(baseWebP.dropFirst(12))
        webpBody.append(Data("EXIF".utf8))
        webpBody.append(contentsOf: le32(UInt32(tiff.count)))
        webpBody.append(tiff)
        if tiff.count % 2 == 1 { webpBody.append(0) }
        var webpData = Data("RIFF".utf8)
        webpData.append(contentsOf: le32(UInt32(webpBody.count)))
        webpData.append(webpBody)
        let webpURL = dir.appendingPathComponent("exif.webp")
        try webpData.write(to: webpURL)
        let decodedWebP = try ImageDecoder.decode(webpURL)
        try expectEqual(decodedWebP.metadata.camera, "Nikon Z6 II")
        try expectEqual(decodedWebP.metadata.iso, "ISO 400")

        // 3. PNG with eXIf chunk before IEND
        let basePNG = try Data(contentsOf: fixture("sample.png"))
        let iendSize = 12 // 4 len + 4 "IEND" + 4 crc
        var pngData = Data(basePNG.prefix(basePNG.count - iendSize))
        pngData.append(contentsOf: be32(UInt32(tiff.count)))
        pngData.append(Data("eXIf".utf8))
        pngData.append(tiff)
        pngData.append(contentsOf: [0, 0, 0, 0]) // dummy CRC (stb_image ignores CRC on ancillary chunks)
        pngData.append(basePNG.suffix(iendSize))
        let pngURL = dir.appendingPathComponent("exif.png")
        try pngData.write(to: pngURL)
        let decodedPNG = try ImageDecoder.decode(pngURL)
        try expectEqual(decodedPNG.metadata.camera, "Nikon Z6 II")
        try expectEqual(decodedPNG.metadata.aperture, "f/2.8")

        // 4. EXIF-less PNG fallback when only EXIF slots are selected
        let plainPNG = try ImageDecoder.decode(fixture("sample.png"))
        try expectEqual(plainPNG.metadata.lines(for: [.camera, .lens, .exposure]), ["sample.png", "16 × 12"])
        try expectEqual(plainPNG.metadata.lines(for: [.none, .none, .none]), [])
    }

    func testCursorAnchoredIncrementalZoom() throws {
        var viewport = PhotoViewport()
        viewport.setImage(pixels: CGSize(width: 4000, height: 3000))
        viewport.update(size: CGSize(width: 1000, height: 750), backingScale: 2)

        let anchor = CGPoint(x: 720, y: 210)
        let initialRect = viewport.imageRect
        let expectedU = (anchor.x - initialRect.minX) / initialRect.width
        let expectedV = (anchor.y - initialRect.minY) / initialRect.height

        for scale in [1.0, 1.5, 2.25, 1.75] as [CGFloat] {
            viewport.zoom(at: anchor, scale: scale)
            let rect = viewport.imageRect
            let actualU = (anchor.x - rect.minX) / rect.width
            let actualV = (anchor.y - rect.minY) / rect.height
            let tolX = 1.0 / rect.width + 0.001
            let tolY = 1.0 / rect.height + 0.001
            try expectTrue(abs(actualU - expectedU) <= tolX)
            try expectTrue(abs(actualV - expectedV) <= tolY)
        }
    }

    // MARK: - Color Management, HDR, and Gain Map Checks

    private func be16(_ v: UInt16) -> [UInt8] { [UInt8(v >> 8), UInt8(v & 0xFF)] }
    private func be32(_ v: UInt32) -> [UInt8] {
        [UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
    }
    private func le32(_ v: UInt32) -> [UInt8] {
        [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]
    }

    private func makeJPEG(width: Int, height: Int, rgb: (UInt8, UInt8, UInt8), quality: CGFloat = 1.0) throws -> Data {
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for i in 0..<(width * height) {
            pixels[i * 4 + 0] = rgb.0
            pixels[i * 4 + 1] = rgb.1
            pixels[i * 4 + 2] = rgb.2
            pixels[i * 4 + 3] = 255
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let img = CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue).union(.byteOrder32Big),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
        let out = NSMutableData()
        let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, img, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        try expectTrue(CGImageDestinationFinalize(dest))
        return out as Data
    }

    private func injectJPEGMarkers(_ jpeg: Data, markers: [Data]) -> Data {
        var out = Data(jpeg.prefix(2))
        for m in markers { out.append(m) }
        out.append(jpeg.dropFirst(2))
        return out
    }

    private func makeJPEGSegment(marker: UInt8, payload: Data) -> Data {
        let len = UInt16(payload.count + 2)
        var out = Data([0xFF, marker])
        out.append(contentsOf: be16(len))
        out.append(payload)
        return out
    }

    private func crc32PNG(_ bytes: [UInt8]) -> UInt32 {
        var c: UInt32 = 0xFFFF_FFFF
        for b in bytes {
            c ^= UInt32(b)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
            }
        }
        return c ^ 0xFFFF_FFFF
    }

    private func makePNGChunk(type: String, payload: Data) -> Data {
        var body = Array(type.utf8)
        body.append(contentsOf: payload)
        var out = Data(be32(UInt32(payload.count)))
        out.append(contentsOf: body)
        out.append(contentsOf: be32(crc32PNG(body)))
        return out
    }

    private func zlibStoredCompress(_ data: Data) -> Data {
        // Standard zlib header (CM=8, CINFO=7, FCHECK) + uncompressed deflate blocks + Adler-32
        var out = Data([0x78, 0x01])
        var offset = 0
        let total = data.count
        while offset < total || total == 0 {
            let chunkLen = min(65535, total - offset)
            let isFinal: UInt8 = (offset + chunkLen >= total) ? 1 : 0
            out.append(isFinal)
            let len16 = UInt16(chunkLen)
            let nlen16 = ~len16
            out.append(UInt8(len16 & 0xFF))
            out.append(UInt8(len16 >> 8))
            out.append(UInt8(nlen16 & 0xFF))
            out.append(UInt8(nlen16 >> 8))
            if chunkLen > 0 {
                out.append(data[offset..<(offset + chunkLen)])
            }
            offset += chunkLen
            if total == 0 { break }
        }
        var s1: UInt32 = 1
        var s2: UInt32 = 0
        for b in data {
            s1 = (s1 + UInt32(b)) % 65521
            s2 = (s2 + s1) % 65521
        }
        out.append(contentsOf: be32((s2 << 16) | s1))
        return out
    }

    func testJPEGEmbeddedICCProfileAndPQHeadroom() throws {
        let dir = try temporaryDirectory()

        // 1. Multi-chunk Display P3 ICC profile
        let p3ICC = CGColorSpace(name: CGColorSpace.displayP3)!.copyICCData()! as Data
        let split = p3ICC.count / 2
        let seg1Payload = Data("ICC_PROFILE\0".utf8) + Data([1, 2]) + p3ICC.prefix(split)
        let seg2Payload = Data("ICC_PROFILE\0".utf8) + Data([2, 2]) + p3ICC.dropFirst(split)
        let baseP3 = try makeJPEG(width: 16, height: 12, rgb: (220, 40, 40))
        let p3JPEG = injectJPEGMarkers(baseP3, markers: [
            makeJPEGSegment(marker: 0xE2, payload: seg1Payload),
            makeJPEGSegment(marker: 0xE2, payload: seg2Payload),
        ])
        let p3URL = dir.appendingPathComponent("p3.jpg")
        try p3JPEG.write(to: p3URL)
        let decP3 = try ImageDecoder.decode(p3URL)
        try expectTrue(!decP3.isHDR)
        try expectTrue(decP3.image.colorSpace?.isWideGamutRGB == true)

        // 2. BT.2100 PQ ICC: 203-nit white (raw ~148) -> headroom ~1.0; 1000-nit (raw ~192) -> headroom > 4.0
        let pqICC = CGColorSpace(name: CGColorSpace.itur_2100_PQ)!.copyICCData()! as Data
        let pqSeg = makeJPEGSegment(marker: 0xE2, payload: Data("ICC_PROFILE\0".utf8) + Data([1, 1]) + pqICC)

        let base203 = try makeJPEG(width: 16, height: 12, rgb: (148, 148, 148))
        let url203 = dir.appendingPathComponent("pq203.jpg")
        try injectJPEGMarkers(base203, markers: [pqSeg]).write(to: url203)
        let dec203 = try ImageDecoder.decode(url203)
        try expectTrue(dec203.isHDR)
        try expectLess(dec203.contentHeadroom, Float(1.15))

        let base1000 = try makeJPEG(width: 16, height: 12, rgb: (192, 192, 192))
        let url1000 = dir.appendingPathComponent("pq1000.jpg")
        try injectJPEGMarkers(base1000, markers: [pqSeg]).write(to: url1000)
        let dec1000 = try ImageDecoder.decode(url1000, maximumDimension: 8)
        try expectTrue(dec1000.isHDR)
        try expectGreater(dec1000.contentHeadroom, Float(4.0))
        try expectEqual(dec1000.image.width, 8)
        try expectEqual(dec1000.image.bitsPerComponent, 16)
        try expectTrue(dec1000.image.bitmapInfo.contains(.floatComponents))
        // Verify Float16 preview pixel exceeds 1.0 SDR white
        let f16Data = dec1000.image.dataProvider!.data! as Data
        let firstHalf = f16Data.withUnsafeBytes { $0.load(as: Float16.self) }
        try expectGreater(Double(firstHalf), 3.0)
    }

    func testWebPEmbeddedICCProfile() throws {
        let original = try Data(contentsOf: fixture("sample.webp"))
        let p3ICC = CGColorSpace(name: CGColorSpace.displayP3)!.copyICCData()! as Data
        var body = Data("WEBPVP8X".utf8)
        body.append(contentsOf: le32(10))
        body.append(contentsOf: [0x20, 0, 0, 0, 15, 0, 0, 11, 0, 0]) // ICC flag (bit 5)
        body.append(Data("ICCP".utf8))
        body.append(contentsOf: le32(UInt32(p3ICC.count)))
        body.append(p3ICC)
        if p3ICC.count % 2 == 1 { body.append(0) }
        body.append(original.dropFirst(12))
        var riff = Data("RIFF".utf8)
        riff.append(contentsOf: le32(UInt32(body.count)))
        riff.append(body)

        let url = try temporaryDirectory().appendingPathComponent("p3.webp")
        try riff.write(to: url)
        let dec = try ImageDecoder.decode(url)
        try expectTrue(!dec.isHDR)
        try expectTrue(dec.image.colorSpace?.isWideGamutRGB == true)
    }

    func testPNGColorProfilesCICPAnd16Bit() throws {
        let dir = try temporaryDirectory()
        let basePNG = try Data(contentsOf: fixture("sample.png"))
        // IHDR ends at byte 8 (sig) + 25 (IHDR chunk) = 33
        let insertAt = 33

        // 1. PNG with cICP (BT.2100 PQ) + cLLI (1000 nits) + iCCP (sRGB) -> cICP takes precedence per PNG spec
        let srgbICC = CGColorSpace(name: CGColorSpace.sRGB)!.copyICCData()! as Data
        var iccpPayload = Data("sRGB\0".utf8)
        iccpPayload.append(0) // zlib compression
        iccpPayload.append(zlibStoredCompress(srgbICC))
        let cicpChunk = makePNGChunk(type: "cICP", payload: Data([9, 16, 0, 1]))
        let clliChunk = makePNGChunk(type: "cLLI", payload: Data(be32(1000 * 10000) + be32(400 * 10000)))
        let iccpChunk = makePNGChunk(type: "iCCP", payload: iccpPayload)

        var pqPNG = Data(basePNG.prefix(insertAt))
        pqPNG.append(cicpChunk)
        pqPNG.append(clliChunk)
        pqPNG.append(iccpChunk)
        pqPNG.append(basePNG.dropFirst(insertAt))
        let pqURL = dir.appendingPathComponent("pq.png")
        try pqPNG.write(to: pqURL)
        let decPQ = try ImageDecoder.decode(pqURL)
        try expectTrue(decPQ.isHDR)
        try expectTrue(CGColorSpaceIsPQBased(decPQ.image.colorSpace!))
        try expectGreater(decPQ.contentHeadroom, Float(4.5))

        // 2. PNG with iCCP Display P3 (no cICP)
        let p3ICC = CGColorSpace(name: CGColorSpace.displayP3)!.copyICCData()! as Data
        var p3Iccp = Data("Display P3\0".utf8)
        p3Iccp.append(0)
        p3Iccp.append(zlibStoredCompress(p3ICC))
        var p3PNG = Data(basePNG.prefix(insertAt))
        p3PNG.append(makePNGChunk(type: "iCCP", payload: p3Iccp))
        p3PNG.append(basePNG.dropFirst(insertAt))
        let p3URL = dir.appendingPathComponent("p3.png")
        try p3PNG.write(to: p3URL)
        let decP3 = try ImageDecoder.decode(p3URL)
        try expectTrue(!decP3.isHDR)
        try expectTrue(decP3.image.colorSpace?.isWideGamutRGB == true)

        // 3. 16-bit PNG preserves 16 bpc
        var raw16: [UInt16] = Array(repeating: 0, count: 4 * 4 * 4)
        for i in 0..<16 { raw16[i * 4] = 40000; raw16[i * 4 + 3] = 65535 }
        let data16 = raw16.withUnsafeBytes { Data($0) }
        let img16 = CGImage(
            width: 4, height: 4, bitsPerComponent: 16, bitsPerPixel: 64, bytesPerRow: 32,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue).union(.byteOrder16Little),
            provider: CGDataProvider(data: data16 as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
        let png16Out = NSMutableData()
        let dest16 = CGImageDestinationCreateWithData(png16Out, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest16, img16, nil)
        try expectTrue(CGImageDestinationFinalize(dest16))
        let url16 = dir.appendingPathComponent("16bit.png")
        try (png16Out as Data).write(to: url16)
        let dec16 = try ImageDecoder.decode(url16)
        try expectEqual(dec16.image.bitsPerComponent, 16)
    }

    func testJPEGGainMapISO21496AndUltraHDR() throws {
        let dir = try temporaryDirectory()
        // Base 16x12 SDR white JPEG + 8x6 gain map JPEG (255 -> max gain = +2.0 EV -> 4.0x linear)
        let baseJPG = try makeJPEG(width: 16, height: 12, rgb: (255, 255, 255))
        let gmJPG = try makeJPEG(width: 8, height: 6, rgb: (255, 255, 255))

        // Case A: ISO 21496-1 APP2 + EXIF orientation 6 (90 deg CW -> 12x16)
        var isoPayload = Data("urn:iso:std:iso:ts:21496:-1\0".utf8)
        isoPayload.append(contentsOf: be16(0)) // min_version
        isoPayload.append(contentsOf: be16(0)) // writer_version
        isoPayload.append(0x40) // multichannel=0, use_base_color_space=1
        isoPayload.append(contentsOf: be32(0) + be32(1)) // baseHR = 0.0
        isoPayload.append(contentsOf: be32(2) + be32(1)) // altHR = 2.0 (headroom 4.0)
        isoPayload.append(contentsOf: be32(0) + be32(1)) // min = 0.0
        isoPayload.append(contentsOf: be32(2) + be32(1)) // max = 2.0
        isoPayload.append(contentsOf: be32(1) + be32(1)) // gamma = 1.0
        isoPayload.append(contentsOf: be32(0) + be32(1)) // base_offset = 0.0
        isoPayload.append(contentsOf: be32(0) + be32(1)) // alt_offset = 0.0
        let gmWithISO = injectJPEGMarkers(gmJPG, markers: [makeJPEGSegment(marker: 0xE2, payload: isoPayload)])

        let exif = Data([0x45, 0x78, 0x69, 0x66, 0, 0, 0x49, 0x49, 42, 0, 8, 0, 0, 0,
                         1, 0, 0x12, 1, 3, 0, 1, 0, 0, 0, 6, 0, 0, 0, 0, 0, 0, 0])
        let primaryXMP = """
        <?xpacket begin="" id="W5M0MpCehiHzreSzNTczkc9d"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
        <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
        <rdf:Description rdf:about="" xmlns:Container="http://ns.google.com/photos/1.0/container/" xmlns:Item="http://ns.google.com/photos/1.0/container/item/">
        <Container:Directory><rdf:Seq>
        <rdf:li rdf:parseType="Resource"><Item:Semantic="Primary" Item:Mime="image/jpeg"/></rdf:li>
        <rdf:li rdf:parseType="Resource"><Item:Semantic="GainMap" Item:Mime="image/jpeg" Item:Length="\(gmWithISO.count)"/></rdf:li>
        </rdf:Seq></Container:Directory>
        </rdf:Description></rdf:RDF></x:xmpmeta><?xpacket end="w"?>
        """
        let xmpSeg = makeJPEGSegment(marker: 0xE1, payload: Data("http://ns.adobe.com/xap/1.0/\0".utf8) + Data(primaryXMP.utf8))
        var combinedISO = injectJPEGMarkers(baseJPG, markers: [makeJPEGSegment(marker: 0xE1, payload: exif), xmpSeg])
        combinedISO.append(gmWithISO)
        let isoURL = dir.appendingPathComponent("iso_gm.jpg")
        try combinedISO.write(to: isoURL)
        let decISO = try ImageDecoder.decode(isoURL)
        try expectTrue(decISO.isHDR)
        try expectEqual(decISO.image.width, 12)
        try expectEqual(decISO.image.height, 16)
        try expectEqual(decISO.image.bitsPerComponent, 16)
        try expectTrue(decISO.image.bitmapInfo.contains(.floatComponents))
        try expectTrue(abs(decISO.contentHeadroom - 4.0) < 0.05)
        let isoPx = (decISO.image.dataProvider!.data! as Data).withUnsafeBytes { $0.load(as: Float16.self) }
        try expectGreater(Double(isoPx), 3.5)

        // Case B: Ultra HDR XMP hdrgm:GainMapMax="2.0"
        let gmXMP = """
        <?xpacket begin="" id="W5M0MpCehiHzreSzNTczkc9d"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
        <rdf:Description rdf:about="" xmlns:hdrgm="http://ns.adobe.com/hdr-gain-map/1.0/" hdrgm:Version="1.0" hdrgm:GainMapMin="0.0" hdrgm:GainMapMax="2.0" hdrgm:Gamma="1.0" hdrgm:OffsetSDR="0.0" hdrgm:OffsetHDR="0.0" hdrgm:HDRCapacityMin="0.0" hdrgm:HDRCapacityMax="2.0"/>
        </rdf:RDF></x:xmpmeta><?xpacket end="w"?>
        """
        let gmWithXMP = injectJPEGMarkers(gmJPG, markers: [
            makeJPEGSegment(marker: 0xE1, payload: Data("http://ns.adobe.com/xap/1.0/\0".utf8) + Data(gmXMP.utf8))
        ])
        let xmpPrimary2 = primaryXMP.replacingOccurrences(of: "Item:Length=\"\(gmWithISO.count)\"", with: "Item:Length=\"\(gmWithXMP.count)\"")
        var combinedXMP = injectJPEGMarkers(baseJPG, markers: [
            makeJPEGSegment(marker: 0xE1, payload: Data("http://ns.adobe.com/xap/1.0/\0".utf8) + Data(xmpPrimary2.utf8))
        ])
        combinedXMP.append(gmWithXMP)
        let xmpURL = dir.appendingPathComponent("uhdr_gm.jpg")
        try combinedXMP.write(to: xmpURL)
        let decXMP = try ImageDecoder.decode(xmpURL)
        try expectTrue(decXMP.isHDR)
        try expectTrue(abs(decXMP.contentHeadroom - 4.0) < 0.05)
        let xmpPx = (decXMP.image.dataProvider!.data! as Data).withUnsafeBytes { $0.load(as: Float16.self) }
        try expectGreater(Double(xmpPx), 3.5)
    }

    func testAVIF10BitAndHDRColorTags() throws {
        let dir = try temporaryDirectory()
        let baseAVIF = try Data(contentsOf: fixture("sample.avif"))
        let nclxTag = Data("colrnclx".utf8)
        guard let range = baseAVIF.range(of: nclxTag) else {
            throw CheckFailure(description: "sample.avif missing colr nclx box")
        }
        let cpOffset = range.upperBound

        // Patch to BT.2100 PQ (cp=9, tc=16, mc=6)
        var pqAVIF = baseAVIF
        pqAVIF.replaceSubrange(cpOffset..<(cpOffset + 4), with: Data([0, 9, 0, 16]))
        let pqURL = dir.appendingPathComponent("pq.avif")
        try pqAVIF.write(to: pqURL)
        let decPQ = try ImageDecoder.decode(pqURL, maximumDimension: 8)
        try expectTrue(decPQ.isHDR)
        try expectEqual(decPQ.image.width, 8)
        try expectEqual(decPQ.image.bitsPerComponent, 16)
        try expectTrue(decPQ.image.bitmapInfo.contains(.floatComponents))

        // Patch to BT.2100 HLG (cp=9, tc=18, mc=6)
        var hlgAVIF = baseAVIF
        hlgAVIF.replaceSubrange(cpOffset..<(cpOffset + 4), with: Data([0, 9, 0, 18]))
        let hlgURL = dir.appendingPathComponent("hlg.avif")
        try hlgAVIF.write(to: hlgURL)
        let decHLG = try ImageDecoder.decode(hlgURL, maximumDimension: nil)
        try expectTrue(decHLG.isHDR)
        try expectTrue(CGColorSpaceIsHLGBased(decHLG.image.colorSpace!))
    }
}

@main
struct TestRunner {
    static func main() {
        let checks: [(String, (ViewerCoreTests) throws -> Void)] = [
            ("testRealJPEGPNGWebPAndAVIF", { try $0.testRealJPEGPNGWebPAndAVIF() }),
            ("testWebPExifOrientation", { try $0.testWebPExifOrientation() }),
            ("testAVIFContainerTransforms", { try $0.testAVIFContainerTransforms() }),
            ("testDisplayBitmapIsBounded", { try $0.testDisplayBitmapIsBounded() }),
            ("testPremultipliedAlpha", { try $0.testPremultipliedAlpha() }),
            ("testAllEightJPEGOrientations", { try $0.testAllEightJPEGOrientations() }),
            ("testCorruptAndTruncatedFilesFail", { try $0.testCorruptAndTruncatedFilesFail() }),
            ("testOversizedEncodedFileIsRejectedBeforeRead", { try $0.testOversizedEncodedFileIsRejectedBeforeRead() }),
            ("testNaturalFolderOrderFilteringAndBounds", { try $0.testNaturalFolderOrderFilteringAndBounds() }),
            ("testNativeResolutionRetainsDetailBeyondPreviewLimit", { try $0.testNativeResolutionRetainsDetailBeyondPreviewLimit() }),
            ("testRetinaZoomAnchorsClickedDetail", { try $0.testRetinaZoomAnchorsClickedDetail() }),
            ("testPanningStopsAtEdgesAndCentersShortDimension", { try $0.testPanningStopsAtEdgesAndCentersShortDimension() }),
            ("testResizeAndScreenChangePreserveInspectedCenter", { try $0.testResizeAndScreenChangePreserveInspectedCenter() }),
            ("testMissingAndUnsupportedFiles", { try $0.testMissingAndUnsupportedFiles() }),
            ("testCustomZoomScaleAndMinimapCentering", { try $0.testCustomZoomScaleAndMinimapCentering() }),
            ("testAllLanguagesPresentAndAllPhrasesTranslated", { try $0.testAllLanguagesPresentAndAllPhrasesTranslated() }),
            ("testOSLanguageResolutionAndFallback", { try $0.testOSLanguageResolutionAndFallback() }),
            ("testExifMetadataExtractionAndOverlayLines", { try $0.testExifMetadataExtractionAndOverlayLines() }),
            ("testCursorAnchoredIncrementalZoom", { try $0.testCursorAnchoredIncrementalZoom() }),
            ("testJPEGEmbeddedICCProfileAndPQHeadroom", { try $0.testJPEGEmbeddedICCProfileAndPQHeadroom() }),
            ("testWebPEmbeddedICCProfile", { try $0.testWebPEmbeddedICCProfile() }),
            ("testPNGColorProfilesCICPAnd16Bit", { try $0.testPNGColorProfilesCICPAnd16Bit() }),
            ("testJPEGGainMapISO21496AndUltraHDR", { try $0.testJPEGGainMapISO21496AndUltraHDR() }),
            ("testAVIF10BitAndHDRColorTags", { try $0.testAVIF10BitAndHDRColorTags() })
        ]
        var failures = 0
        for (name, check) in checks {
            do { try check(ViewerCoreTests()); print("PASS \(name)") }
            catch { failures += 1; print("FAIL \(name): \(error)") }
        }
        print("\(checks.count - failures)/\(checks.count) checks passed")
        if failures > 0 { exit(1) }
    }
}
