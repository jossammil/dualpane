import SwiftData
import SwiftUI

struct WorkspaceListView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(Updater.self) private var updater
    @EnvironmentObject private var paneRuntimes: PaneRuntimeStore
    @Query(sort: \Workspace.updatedAt, order: .reverse) private var workspaces: [Workspace]

    @Binding var selectedWorkspaceID: UUID?
    @State private var workspaceToDelete: Workspace?

    var body: some View {
        NavigationStack {
            Group {
                if workspaces.isEmpty {
                    ContentUnavailableView(
                        "No Workspaces",
                        systemImage: "rectangle.split.2x1",
                        description: Text("Create a workspace to combine PDFs, websites, and notes.")
                    )
                } else {
                    List {
                        if let info = updater.availableBuild {
                            NavigationLink {
                                UpdateDetailView(info: info)
                            } label: {
                                Label("\(info.title) is ready", systemImage: "arrow.down.circle.fill")
                                    .foregroundStyle(.tint)
                            }
                        }

                        ForEach(workspaces) { workspace in
                            Button {
                                open(workspace)
                            } label: {
                                WorkspaceRow(workspace: workspace, isSelected: workspace.id == selectedWorkspaceID)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    duplicate(workspace)
                                } label: {
                                    Label("Duplicate", systemImage: "plus.square.on.square")
                                }

                                Button(role: .destructive) {
                                    workspaceToDelete = workspace
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Workspaces")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }

                    Button(action: createWorkspace) {
                        Label("New Workspace", systemImage: "plus")
                    }
                    .accessibilityLabel("Create workspace")
                }
            }
            .confirmationDialog(
                "Delete this workspace?",
                isPresented: Binding(
                    get: { workspaceToDelete != nil },
                    set: { if !$0 { workspaceToDelete = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Delete Workspace", role: .destructive) {
                    if let workspaceToDelete {
                        delete(workspaceToDelete)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Its notes, URLs, and PDF references will be removed from this device.")
            }
        }
    }

    private func createWorkspace() {
        let workspace = Workspace()
        modelContext.insert(workspace)
        workspace.markOpened()
        try? modelContext.save()
        selectedWorkspaceID = workspace.id
        dismiss()
    }

    private func open(_ workspace: Workspace) {
        workspace.markOpened()
        try? modelContext.save()
        selectedWorkspaceID = workspace.id
        dismiss()
    }

    private func duplicate(_ workspace: Workspace) {
        paneRuntimes.keepUnsavedNotes()
        let copy = workspace.duplicate()
        modelContext.insert(copy)
        try? modelContext.save()
    }

    private func delete(_ workspace: Workspace) {
        let deletingSelected = workspace.id == selectedWorkspaceID
        let replacement = workspaces.first(where: { $0.id != workspace.id })
        paneRuntimes.forget(workspace.paneA)
        paneRuntimes.forget(workspace.paneB)
        modelContext.delete(workspace)

        if deletingSelected {
            if let replacement {
                replacement.markOpened()
                selectedWorkspaceID = replacement.id
            } else {
                let freshWorkspace = Workspace()
                modelContext.insert(freshWorkspace)
                selectedWorkspaceID = freshWorkspace.id
            }
        }

        workspaceToDelete = nil
        try? modelContext.save()
    }
}

private struct WorkspaceRow: View {
    let workspace: Workspace
    let isSelected: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)

            VStack(alignment: .leading, spacing: 4) {
                Text(workspace.name)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text("\(workspace.paneA.contentType.label) + \(workspace.paneB.contentType.label)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
