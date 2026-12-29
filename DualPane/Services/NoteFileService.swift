import CryptoKit
import Foundation

struct NoteFileSnapshot: Equatable, Sendable {
    let text: String
    let contentHash: String
    let modificationDate: Date?
    let displayName: String
}

struct VaultNote: Identifiable, Equatable, Sendable {
    let relativePath: String
    let modificationDate: Date?

    var id: String { relativePath }

    var displayName: String {
        ((relativePath as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    var folderName: String? {
        let pathComponents = relativePath.split(separator: "/")
        guard pathComponents.count > 1 else { return nil }
        return pathComponents.dropLast().joined(separator: "/")
    }
}

enum NoteFileReference: Hashable, Sendable {
    case bookmarkedFile(Data)
    case obsidianVault(folderBookmarkData: Data, relativePath: String)
    case directURL(URL)

    fileprivate var identity: String {
        switch self {
        case .bookmarkedFile(let data):
            "file:\(NoteFileService.contentHash(for: data))"
        case .obsidianVault(let data, let relativePath):
            "vault:\(NoteFileService.contentHash(for: data)):\(relativePath)"
        case .directURL(let url):
            "url:\(url.standardizedFileURL.path)"
        }
    }
}

enum NoteFileSaveOutcome: Equatable, Sendable {
    case saved(NoteFileSnapshot)
    case conflict(NoteFileSnapshot)
}

enum NoteFileError: LocalizedError, Equatable {
    case missingBookmark
    case staleBookmark
    case unavailable
    case invalidTextEncoding
    case writeFailed
    case invalidRelativePath
    case invalidFileName
    case fileAlreadyExists
    case notObsidianVault

    var errorDescription: String? {
        switch self {
        case .missingBookmark:
            "The saved file permission is missing. Choose the note again."
        case .staleBookmark:
            "The saved file permission is out of date. Choose the file or vault again."
        case .unavailable:
            "The note is missing, offline, or unavailable from its file provider."
        case .invalidTextEncoding:
            "The note is not a readable UTF-8 or Unicode text file."
        case .writeFailed:
            "The note could not be saved. Check that it is downloaded and writable."
        case .invalidRelativePath:
            "The selected note path is outside the connected vault."
        case .invalidFileName:
            "Use a simple note name without slashes or reserved filename characters."
        case .fileAlreadyExists:
            "A note with that name already exists in the vault."
        case .notObsidianVault:
            "Choose your named vault folder inside iCloud Drive › Obsidian, not the outer Obsidian folder."
        }
    }
}

enum NoteFileService {
    static func bookmark(for url: URL) throws -> Data {
        let started = url.startAccessingSecurityScopedResource()
        defer {
            if started {
                url.stopAccessingSecurityScopedResource()
            }
        }

        return try url.bookmarkData(
            options: [],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
    }

    static func validateObsidianVault(at url: URL) throws {
        try withSecurityScope(for: url) { scopedURL in
            var isDirectory: ObjCBool = false
            let configurationURL = scopedURL.appendingPathComponent(".obsidian", isDirectory: true)
            guard FileManager.default.fileExists(atPath: configurationURL.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else {
                throw NoteFileError.notObsidianVault
            }
        }
    }

    static func snapshot(for reference: NoteFileReference) throws -> NoteFileSnapshot {
        try withResolvedURL(for: reference) { url in
            try coordinatedSnapshot(at: url)
        }
    }

    static func overwrite(_ text: String, at reference: NoteFileReference) throws -> NoteFileSnapshot {
        try withResolvedURL(for: reference) { url in
            try coordinatedWrite(text, to: url)
        }
    }

    static func vaultNotes(folderBookmarkData: Data) throws -> [VaultNote] {
        try withResolvedBookmark(folderBookmarkData) { rootURL in
            try listVaultNotes(at: rootURL)
        }
    }

    static func createVaultNote(
        folderBookmarkData: Data,
        named proposedName: String,
        initialText: String = ""
    ) throws -> VaultNote {
        let fileName = try normalizedMarkdownFileName(proposedName)
        return try withResolvedBookmark(folderBookmarkData) { rootURL in
            let targetURL = try containedURL(rootURL: rootURL, relativePath: fileName)
            guard !FileManager.default.fileExists(atPath: targetURL.path) else {
                throw NoteFileError.fileAlreadyExists
            }

            let data = Data(initialText.utf8)
            var coordinationError: NSError?
            var creationError: Error?
            NSFileCoordinator(filePresenter: nil).coordinate(
                writingItemAt: targetURL,
                options: [],
                error: &coordinationError
            ) { coordinatedURL in
                guard FileManager.default.createFile(atPath: coordinatedURL.path, contents: data) else {
                    creationError = NoteFileError.writeFailed
                    return
                }
            }

            if let coordinationError {
                throw coordinationError
            }
            if let creationError {
                throw creationError
            }

            let values = try? targetURL.resourceValues(forKeys: [.contentModificationDateKey])
            return VaultNote(relativePath: fileName, modificationDate: values?.contentModificationDate)
        }
    }

    static func listVaultNotes(at rootURL: URL) throws -> [VaultNote] {
        let keys: [URLResourceKey] = [
            .isRegularFileKey,
            .contentModificationDateKey,
            .isHiddenKey
        ]
        guard let enumerator = FileManager.default.enumerator(
            at: rootURL,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            throw NoteFileError.unavailable
        }

        var notes: [VaultNote] = []
        for case let fileURL as URL in enumerator {
            let values = try? fileURL.resourceValues(forKeys: Set(keys))
            guard values?.isRegularFile == true,
                  values?.isHidden != true,
                  fileURL.pathExtension.lowercased() == "md" else {
                continue
            }

            let relativePath = try relativePath(for: fileURL, inside: rootURL)
            notes.append(
                VaultNote(
                    relativePath: relativePath,
                    modificationDate: values?.contentModificationDate
                )
            )
        }

        return notes.sorted {
            $0.relativePath.localizedStandardCompare($1.relativePath) == .orderedAscending
        }
    }

    static func contentHash(for data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func coordinatedSnapshot(at url: URL) throws -> NoteFileSnapshot {
        var coordinationError: NSError?
        var readResult: Result<NoteFileSnapshot, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(
            readingItemAt: url,
            options: [],
            error: &coordinationError
        ) { coordinatedURL in
            readResult = Result {
                try uncoordinatedSnapshot(at: coordinatedURL)
            }
        }

        if let coordinationError {
            throw coordinationError
        }
        guard let readResult else {
            throw NoteFileError.unavailable
        }
        return try readResult.get()
    }

    private static func uncoordinatedSnapshot(at url: URL) throws -> NoteFileSnapshot {
        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: [
                .isRegularFileKey,
                .contentModificationDateKey,
                .nameKey
            ])
        } catch {
            throw NoteFileError.unavailable
        }

        guard values.isRegularFile == true else {
            throw NoteFileError.unavailable
        }

        let data: Data
        do {
            data = try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw NoteFileError.unavailable
        }

        guard let text = decodedText(from: data) else {
            throw NoteFileError.invalidTextEncoding
        }

        return NoteFileSnapshot(
            text: text,
            contentHash: contentHash(for: data),
            modificationDate: values.contentModificationDate,
            displayName: values.name ?? url.lastPathComponent
        )
    }

    private static func coordinatedWrite(_ text: String, to url: URL) throws -> NoteFileSnapshot {
        let data = Data(text.utf8)
        var coordinationError: NSError?
        var writeResult: Result<NoteFileSnapshot, Error>?
        NSFileCoordinator(filePresenter: nil).coordinate(
            writingItemAt: url,
            options: .forReplacing,
            error: &coordinationError
        ) { coordinatedURL in
            writeResult = Result {
                do {
                    try data.write(to: coordinatedURL, options: .atomic)
                } catch {
                    throw NoteFileError.writeFailed
                }
                return try uncoordinatedSnapshot(at: coordinatedURL)
            }
        }

        if let coordinationError {
            throw coordinationError
        }
        guard let writeResult else {
            throw NoteFileError.writeFailed
        }
        return try writeResult.get()
    }

    private static func withResolvedURL<T>(
        for reference: NoteFileReference,
        perform body: (URL) throws -> T
    ) throws -> T {
        switch reference {
        case .bookmarkedFile(let bookmarkData):
            return try withResolvedBookmark(bookmarkData, perform: body)
        case .obsidianVault(let folderBookmarkData, let relativePath):
            return try withResolvedBookmark(folderBookmarkData) { rootURL in
                let noteURL = try containedURL(rootURL: rootURL, relativePath: relativePath)
                return try body(noteURL)
            }
        case .directURL(let url):
            return try body(url)
        }
    }

    private static func withResolvedBookmark<T>(
        _ bookmarkData: Data,
        perform body: (URL) throws -> T
    ) throws -> T {
        guard !bookmarkData.isEmpty else {
            throw NoteFileError.missingBookmark
        }

        var isStale = false
        let url: URL
        do {
            url = try URL(
                resolvingBookmarkData: bookmarkData,
                options: [.withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
        } catch {
            throw NoteFileError.unavailable
        }

        guard !isStale else {
            throw NoteFileError.staleBookmark
        }

        return try withSecurityScope(for: url, perform: body)
    }

    private static func withSecurityScope<T>(
        for url: URL,
        perform body: (URL) throws -> T
    ) throws -> T {
        let started = url.startAccessingSecurityScopedResource()
        defer {
            if started {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return try body(url)
    }

    private static func containedURL(rootURL: URL, relativePath: String) throws -> URL {
        guard !relativePath.isEmpty,
              !relativePath.hasPrefix("/"),
              !relativePath.split(separator: "/").contains("..") else {
            throw NoteFileError.invalidRelativePath
        }

        let standardizedRoot = rootURL.standardizedFileURL
        let targetURL = standardizedRoot.appendingPathComponent(relativePath).standardizedFileURL
        let rootPath = standardizedRoot.path.hasSuffix("/")
            ? standardizedRoot.path
            : standardizedRoot.path + "/"
        guard targetURL.path.hasPrefix(rootPath) else {
            throw NoteFileError.invalidRelativePath
        }
        return targetURL
    }

    private static func relativePath(for fileURL: URL, inside rootURL: URL) throws -> String {
        let standardizedRoot = rootURL.standardizedFileURL.path
        let standardizedFile = fileURL.standardizedFileURL.path
        let prefix = standardizedRoot.hasSuffix("/") ? standardizedRoot : standardizedRoot + "/"
        guard standardizedFile.hasPrefix(prefix) else {
            throw NoteFileError.invalidRelativePath
        }
        return String(standardizedFile.dropFirst(prefix.count))
    }

    private static func normalizedMarkdownFileName(_ proposedName: String) throws -> String {
        var name = proposedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let reservedCharacters = CharacterSet(charactersIn: "/\\:*?\"<>|")
        guard !name.isEmpty,
              name != ".",
              name != "..",
              name.rangeOfCharacter(from: reservedCharacters) == nil else {
            throw NoteFileError.invalidFileName
        }

        if URL(fileURLWithPath: name).pathExtension.lowercased() != "md" {
            name += ".md"
        }
        return name
    }

    private static func decodedText(from data: Data) -> String? {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        return String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .utf16)
            ?? String(data: data, encoding: .utf16LittleEndian)
            ?? String(data: data, encoding: .utf16BigEndian)
    }
}

actor NoteFileSession {
    private var referenceIdentity: String?
    private var knownContentHash: String?

    func open(_ reference: NoteFileReference) throws -> NoteFileSnapshot {
        let snapshot = try NoteFileService.snapshot(for: reference)
        referenceIdentity = reference.identity
        knownContentHash = snapshot.contentHash
        return snapshot
    }

    func save(_ text: String, to reference: NoteFileReference) throws -> NoteFileSaveOutcome {
        prepare(for: reference)
        let diskSnapshot = try NoteFileService.snapshot(for: reference)
        if let knownContentHash, diskSnapshot.contentHash != knownContentHash {
            return .conflict(diskSnapshot)
        }

        let savedSnapshot = try NoteFileService.overwrite(text, at: reference)
        knownContentHash = savedSnapshot.contentHash
        return .saved(savedSnapshot)
    }

    func externalChange(for reference: NoteFileReference) throws -> NoteFileSnapshot? {
        prepare(for: reference)
        let diskSnapshot = try NoteFileService.snapshot(for: reference)
        guard let knownContentHash else {
            self.knownContentHash = diskSnapshot.contentHash
            return nil
        }
        return diskSnapshot.contentHash == knownContentHash ? nil : diskSnapshot
    }

    func accept(_ snapshot: NoteFileSnapshot, for reference: NoteFileReference) {
        referenceIdentity = reference.identity
        knownContentHash = snapshot.contentHash
    }

    func overwrite(_ text: String, at reference: NoteFileReference) throws -> NoteFileSnapshot {
        let snapshot = try NoteFileService.overwrite(text, at: reference)
        referenceIdentity = reference.identity
        knownContentHash = snapshot.contentHash
        return snapshot
    }

    private func prepare(for reference: NoteFileReference) {
        if referenceIdentity != reference.identity {
            referenceIdentity = reference.identity
            knownContentHash = nil
        }
    }
}
