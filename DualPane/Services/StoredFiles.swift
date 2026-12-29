import Foundation

/// Files DualPane keeps itself: downloads, and PDFs the user chose to keep a copy of.
///
/// They're referred to by name, because the folder's full path changes when the app is updated.
struct StoredFiles: Sendable {
    struct Entry: Identifiable, Equatable, Sendable {
        let name: String
        let size: Int
        let modified: Date
        var id: String { name }
    }

    static let shared = StoredFiles(directory: URL.documentsDirectory.appending(path: "Downloads", directoryHint: .isDirectory))

    let directory: URL

    func url(for name: String) -> URL {
        directory.appending(path: Self.safeName(name), directoryHint: .notDirectory)
    }

    /// Moves a finished download in, renaming it if the name is taken.
    func add(movingFrom source: URL, name: String) throws -> String {
        try add(name: name) { try FileManager.default.moveItem(at: source, to: $0) }
    }

    func add(copying source: URL) throws -> String {
        try add(name: source.lastPathComponent) { try FileManager.default.copyItem(at: source, to: $0) }
    }

    func entries() -> [Entry] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(keys),
            options: .skipsHiddenFiles
        )) ?? []
        return urls.compactMap { url -> Entry? in
            guard let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true else { return nil }
            return Entry(
                name: url.lastPathComponent,
                size: values.fileSize ?? 0,
                modified: values.contentModificationDate ?? .distantPast
            )
        }
        .sorted { $0.modified > $1.modified }
    }

    func delete(_ name: String) throws {
        try FileManager.default.removeItem(at: url(for: name))
    }

    private func add(name: String, using store: (URL) throws -> Void) throws -> String {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let availableName = availableName(for: Self.safeName(name))
        try store(url(for: availableName))
        return availableName
    }

    private func availableName(for name: String) -> String {
        let base = (name as NSString).deletingPathExtension
        let pathExtension = (name as NSString).pathExtension
        var candidate = name
        var number = 2
        while FileManager.default.fileExists(atPath: url(for: candidate).path) {
            candidate = pathExtension.isEmpty ? "\(base) \(number)" : "\(base) \(number).\(pathExtension)"
            number += 1
        }
        return candidate
    }

    /// Websites suggest download names, so keep them inside the folder and visible.
    static func safeName(_ name: String) -> String {
        let cleaned = name
            .components(separatedBy: CharacterSet(charactersIn: "/\\:").union(.controlCharacters))
            .joined(separator: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return cleaned.isEmpty ? "Download" : String(cleaned.suffix(200))
    }
}
