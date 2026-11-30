import Foundation
import CoreGraphics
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
            for count in 1...10 {
                let text = L10n.preloadPhotosCount(count, language: language)
                try expectTrue(text.contains("\(count)"))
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
            ("testOSLanguageResolutionAndFallback", { try $0.testOSLanguageResolutionAndFallback() })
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
