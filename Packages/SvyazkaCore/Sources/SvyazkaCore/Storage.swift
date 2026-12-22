import Foundation

public enum FileError: Error, Equatable { case tooLarge }

/// JSON state file plus a directory of attachments under one root.
public struct Storage: Sendable {
    public static let maxFileSize = 25 * 1024 * 1024
    public let root: URL
    private var stateURL: URL { root.appendingPathComponent("state.json") }

    public init(root: URL) { self.root = root }

    public func load() -> AppData {
        guard let raw = try? Data(contentsOf: stateURL) else { return AppData.seeded() }
        if let data = try? JSONDecoder().decode(AppData.self, from: raw) { return data }
        // Keep the unreadable file for recovery instead of silently overwriting it.
        let backup = root.appendingPathComponent("state-broken-\(Int(Date().timeIntervalSince1970)).json")
        try? FileManager.default.moveItem(at: stateURL, to: backup)
        return AppData.seeded()
    }

    public func save(_ data: AppData) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(data).write(to: stateURL, options: .atomic)
    }

    public func url(for attachment: Attachment) -> URL { root.appendingPathComponent(attachment.path) }

    /// File names may come from other people, so they must never escape their folder.
    public static func safeName(_ name: String) -> String {
        var clean = String(name.map { "/\\:\0".contains($0) || $0.isNewline ? "_" : $0 })
        while clean.hasPrefix(".") { clean.removeFirst() }
        // File systems limit names to 255 bytes; keep the extension.
        if clean.utf8.count > 180 {
            let ext = String((clean as NSString).pathExtension.prefix(16))
            var stem = (clean as NSString).deletingPathExtension
            while stem.utf8.count > 150 { stem.removeLast() }
            clean = ext.isEmpty ? stem : stem + "." + ext
        }
        return clean.isEmpty ? "file" : clean
    }

    public static func mimeType(for name: String) -> String {
        let types = ["jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "gif": "image/gif",
                     "webp": "image/webp", "pdf": "application/pdf", "txt": "text/plain", "csv": "text/csv",
                     "zip": "application/zip", "mp3": "audio/mpeg", "mp4": "video/mp4",
                     "doc": "application/msword", "xls": "application/vnd.ms-excel",
                     "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                     "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"]
        return types[(name as NSString).pathExtension.lowercased()] ?? "application/octet-stream"
    }

    public func store(_ contents: Data, name: String, mimeType: String? = nil) throws -> Attachment {
        guard contents.count <= Self.maxFileSize else { throw FileError.tooLarge }
        let fileName = Self.safeName(name)
        let folder = "files/" + UUID().uuidString
        try FileManager.default.createDirectory(at: root.appendingPathComponent(folder),
                                                withIntermediateDirectories: true)
        let path = folder + "/" + fileName
        try contents.write(to: root.appendingPathComponent(path), options: .atomic)
        return Attachment(fileName: fileName, path: path, size: contents.count,
                          mimeType: mimeType ?? Self.mimeType(for: fileName))
    }

    public func importFile(at source: URL, name: String? = nil, mimeType: String? = nil) throws -> Attachment {
        // Check the size before reading so a huge file cannot exhaust memory.
        let size = (try FileManager.default.attributesOfItem(atPath: source.path)[.size] as? NSNumber)?.intValue ?? 0
        guard size <= Self.maxFileSize else { throw FileError.tooLarge }
        return try store(Data(contentsOf: source), name: name ?? source.lastPathComponent, mimeType: mimeType)
    }

    public var usedBytes: Int {
        let files = root.appendingPathComponent("files")
        let names = (try? FileManager.default.subpathsOfDirectory(atPath: files.path)) ?? []
        return names.reduce(0) { total, name in
            let attrs = try? FileManager.default.attributesOfItem(atPath: files.appendingPathComponent(name).path)
            guard (attrs?[.type] as? FileAttributeType) == .typeRegular else { return total }
            return total + ((attrs?[.size] as? NSNumber)?.intValue ?? 0)
        }
    }

    /// Deletes attachment folders no message or queued upload refers to. Returns how many were removed.
    @discardableResult
    public func removeOrphans(keeping data: AppData) -> Int {
        let used = Set((data.chats.flatMap { $0.messages.compactMap(\.attachment) }
                        + data.outbox.compactMap(\.attachment)).map {
            ($0.path as NSString).deletingLastPathComponent
        })
        let files = root.appendingPathComponent("files")
        var removed = 0
        for folder in (try? FileManager.default.contentsOfDirectory(atPath: files.path)) ?? []
        where !used.contains("files/" + folder) {
            if (try? FileManager.default.removeItem(at: files.appendingPathComponent(folder))) != nil { removed += 1 }
        }
        return removed
    }
}
