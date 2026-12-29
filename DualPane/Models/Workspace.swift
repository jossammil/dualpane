import Foundation
import SwiftData

@Model
final class Workspace {
    @Attribute(.unique) var id: UUID
    var name: String
    var createdAt: Date
    var updatedAt: Date
    var lastOpenedAt: Date
    var splitFraction: Double
    var usesEdgeToEdge: Bool = false

    @Relationship(deleteRule: .cascade)
    var paneA: PaneState

    @Relationship(deleteRule: .cascade)
    var paneB: PaneState

    init(
        id: UUID = UUID(),
        name: String = "Untitled Workspace",
        createdAt: Date = .now,
        updatedAt: Date = .now,
        lastOpenedAt: Date = .now,
        splitFraction: Double = 0.5,
        usesEdgeToEdge: Bool = false,
        paneA: PaneState = PaneState(),
        paneB: PaneState = PaneState()
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastOpenedAt = lastOpenedAt
        self.splitFraction = SplitFraction.clamped(splitFraction)
        self.usesEdgeToEdge = usesEdgeToEdge
        self.paneA = paneA
        self.paneB = paneB
    }

    func duplicate(named newName: String? = nil) -> Workspace {
        Workspace(
            name: newName ?? "\(name) Copy",
            splitFraction: splitFraction,
            usesEdgeToEdge: usesEdgeToEdge,
            paneA: paneA.duplicate(),
            paneB: paneB.duplicate()
        )
    }

    func markOpened(at date: Date = .now) {
        lastOpenedAt = date
        updatedAt = date
    }
}
