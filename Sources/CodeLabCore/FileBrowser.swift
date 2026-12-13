import Foundation

public struct FileItem: Identifiable, Hashable, Sendable {
    public var id: URL { url }
    public let url: URL
    public let name: String
    public let isDirectory: Bool
    public let size: Int64?
    public let modified: Date?
}

public enum FileBrowser {
    static let alwaysHidden: Set<String> = [".DS_Store"]

    /// Conteúdo de uma pasta: pastas primeiro, depois arquivos, em ordem alfabética.
    public static func list(_ directory: URL, showHidden: Bool = false) throws -> [FileItem] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        let urls = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys, options: options)
        return urls
            .filter { !alwaysHidden.contains($0.lastPathComponent) }
            .map { url in
                let values = try? url.resourceValues(forKeys: Set(keys))
                let isDirectory = values?.isDirectory ?? false
                return FileItem(
                    url: url,
                    name: url.lastPathComponent,
                    isDirectory: isDirectory,
                    size: isDirectory ? nil : values?.fileSize.map(Int64.init),
                    modified: values?.contentModificationDate
                )
            }
            .sorted { lhs, rhs in
                if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
    }

    /// Descobre a pasta pública de um projeto existente.
    public static func detectDocumentRoot(in folder: URL) -> String {
        let fm = FileManager.default
        for candidate in ["public", "public_html", "web", "htdocs", "www"] {
            let dir = folder.appendingPathComponent(candidate)
            for index in ["index.php", "index.html"] where fm.fileExists(atPath: dir.appendingPathComponent(index).path) {
                return candidate
            }
        }
        return ""
    }
}
