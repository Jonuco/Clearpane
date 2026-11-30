import Foundation

public struct FolderIndex: Sendable {
    public static let extensions: Set<String> = ["jpg", "jpeg", "jfif", "png", "webp", "avif", "bmp", "tga"]
    public let files: [URL]
    public private(set) var position: Int
    public var current: URL { files[position] }
    public init(opening url: URL) throws {
        let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let selected = parent.appendingPathComponent(url.lastPathComponent)
        guard Self.extensions.contains(selected.pathExtension.lowercased()) else {
            throw ViewerError.localized(.errorUnsupportedFormat)
        }
        let siblings = try FileManager.default.contentsOfDirectory(
            at: selected.deletingLastPathComponent(), includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
        var files = siblings.map { URL(fileURLWithPath: $0.path).standardizedFileURL }.filter {
            Self.extensions.contains($0.pathExtension.lowercased()) &&
            (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        // Preserve explicitly opened hidden files, but do not browse other hidden files.
        guard (try? selected.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { throw ViewerError.localized(.errorFileMissing) }
        if !files.contains(where: { $0.path == selected.path }) { files.append(selected) }
        files.sort { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        self.files = files
        position = files.firstIndex(where: { $0.path == selected.path })!
    }
    public mutating func move(_ offset: Int) {
        position = min(max(position + offset, 0), files.count - 1)
    }
}
public enum ViewerError: LocalizedError, Sendable {
    case message(String)
    case localized(L10n.Key)
    public var errorDescription: String? {
        switch self {
        case .message(let text): return text
        case .localized(let key): return L10n.string(key)
        }
    }
}
