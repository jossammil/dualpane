import Foundation

enum PaneContentType: String, Codable, CaseIterable, Identifiable {
    case empty
    case pdf
    case web
    case notes

    var id: String { rawValue }

    var label: String {
        switch self {
        case .empty: "Empty"
        case .pdf: "PDF"
        case .web: "Web"
        case .notes: "Notes"
        }
    }

    var systemImage: String {
        switch self {
        case .empty: "rectangle.dashed"
        case .pdf: "doc.richtext"
        case .web: "globe"
        case .notes: "note.text"
        }
    }
}
