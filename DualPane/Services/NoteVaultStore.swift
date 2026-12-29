import Combine
import Foundation

@MainActor
final class NoteVaultStore: ObservableObject {
    @Published private(set) var folderBookmarkData: Data?
    @Published private(set) var vaultName: String?

    private let defaults: UserDefaults
    private let bookmarkKey = "notes.obsidianVaultBookmark"
    private let nameKey = "notes.obsidianVaultName"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        folderBookmarkData = defaults.data(forKey: bookmarkKey)
        vaultName = defaults.string(forKey: nameKey)
    }

    var isConnected: Bool {
        folderBookmarkData != nil && !(vaultName ?? "").isEmpty
    }

    func connect(to folderURL: URL) throws {
        try NoteFileService.validateObsidianVault(at: folderURL)
        let bookmarkData = try NoteFileService.bookmark(for: folderURL)
        let name = folderURL.lastPathComponent

        folderBookmarkData = bookmarkData
        vaultName = name
        defaults.set(bookmarkData, forKey: bookmarkKey)
        defaults.set(name, forKey: nameKey)
    }

    func disconnect() {
        folderBookmarkData = nil
        vaultName = nil
        defaults.removeObject(forKey: bookmarkKey)
        defaults.removeObject(forKey: nameKey)
    }
}

enum ObsidianLinkBuilder {
    static func openNoteURL(vaultName: String, relativePath: String) -> URL? {
        guard !vaultName.isEmpty, !relativePath.isEmpty else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let encodedVault = vaultName.addingPercentEncoding(withAllowedCharacters: allowed),
              let encodedFile = relativePath.addingPercentEncoding(withAllowedCharacters: allowed) else {
            return nil
        }
        return URL(string: "obsidian://open?vault=\(encodedVault)&file=\(encodedFile)")
    }
}
