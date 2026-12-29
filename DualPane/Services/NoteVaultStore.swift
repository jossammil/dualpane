import Combine
import Foundation

@MainActor
final class NoteVaultStore: ObservableObject {
    @Published private(set) var folderBookmarkData: Data?
    @Published private(set) var vaultName: String?
    /// The vault's notes from the last time it was read, so the list appears right away.
    @Published private(set) var notes: [VaultNote]?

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
        notes = nil
        defaults.set(bookmarkData, forKey: bookmarkKey)
        defaults.set(name, forKey: nameKey)
    }

    func disconnect() {
        folderBookmarkData = nil
        vaultName = nil
        notes = nil
        defaults.removeObject(forKey: bookmarkKey)
        defaults.removeObject(forKey: nameKey)
    }

    /// Replaces an out-of-date permission for the connected vault.
    func renewBookmark(_ old: Data, with new: Data) {
        guard folderBookmarkData == old else { return }
        folderBookmarkData = new
        defaults.set(new, forKey: bookmarkKey)
    }

    @discardableResult
    func refreshNotes() async throws -> [VaultNote] {
        guard let bookmark = folderBookmarkData else { return [] }
        let found = try await Task.detached(priority: .userInitiated) {
            try NoteFileService.vaultNotes(folderBookmarkData: bookmark)
        }.value
        if found != notes { notes = found }
        return found
    }

    func createNote(named name: String, text: String = "") async throws -> VaultNote {
        guard let bookmark = folderBookmarkData else { throw NoteFileError.missingBookmark }
        let note = try await Task.detached(priority: .userInitiated) {
            try NoteFileService.createVaultNote(folderBookmarkData: bookmark, named: name, initialText: text)
        }.value
        notes = nil
        return note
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
