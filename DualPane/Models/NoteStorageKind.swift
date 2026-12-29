import Foundation

enum NoteStorageKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case internalNote
    case linkedFile
    case obsidianVault

    var id: String { rawValue }

    var label: String {
        switch self {
        case .internalNote:
            "Internal note"
        case .linkedFile:
            "Linked file"
        case .obsidianVault:
            "Obsidian vault"
        }
    }

    var systemImage: String {
        switch self {
        case .internalNote:
            "note.text"
        case .linkedFile:
            "doc.text"
        case .obsidianVault:
            "diamond.fill"
        }
    }
}
