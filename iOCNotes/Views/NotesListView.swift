// SPDX-FileCopyrightText: 2025 Nextcloud GmbH
// SPDX-License-Identifier: GPL-3.0-or-later

import CoreData
import SwiftMessages
import SwiftUI

///
/// SwiftUI list of notes, either grouped by category into collapsible sections or sorted by modification date.
///
struct NotesListView: View {
    @Bindable var model: NotesListModel

    @State private var noteToRename: NSManagedObjectID?
    @State private var renameText = ""
    @State private var exporter: NoteExporter?

    private var canRename: Bool {
        isNextcloud() && KeychainHelper.notesApiVersion != Router.defaultApiVersion
    }

    var body: some View {
        Group {
            if model.sections.isEmpty {
                ContentUnavailableView(
                    String(localized: "No Notes", comment: "Shown when there are no notes to display"),
                    systemImage: "note.text"
                )
            } else {
                notesList
            }
        }
        .alert(
            String(localized: "Note Title", comment: "Title of alert to change title"),
            isPresented: Binding(get: { noteToRename != nil }, set: { if !$0 { noteToRename = nil } })
        ) {
            TextField(String(localized: "Note Title", comment: "Title of alert to change title"), text: $renameText)
            Button(String(localized: "Cancel", comment: "Caption of Cancel button"), role: .cancel) {
                // Dismisses the rename alert without applying changes.
            }
            Button(String(localized: "Rename", comment: "Caption of Rename button")) { commitRename() }
        } message: {
            Text(String(localized: "Rename the note", comment: "Message of alert to change title"))
        }
    }

    private var notesList: some View {
        List {
            ForEach(model.sections) { section in
                if section.hasHeader {
                    let isExpanded = model.isExpanded(section.title)
                    Section {
                        if isExpanded {
                            rows(for: section)
                        }
                    } header: {
                        Button {
                            withAnimation {
                                model.setExpanded(!isExpanded, for: section.title)
                            }
                        } label: {
                            HStack {
                                if let systemImage = section.systemImage {
                                    Label(section.title, systemImage: systemImage)
                                } else {
                                    Text(section.title)
                                }
                                Spacer()
                                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
                    }
                } else {
                    rows(for: section)
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            guard NoteSessionManager.isOnline else {
                showRefreshHint()
                return
            }

            await NoteSessionManager.shared.sync()
        }
        .dropDestination(for: String.self) { items, _ in
            let contents = items.filter { !$0.isEmpty }
            Task {
                for content in contents {
                    await NoteSessionManager.shared.add(content: content, category: "")
                }
            }
            return !contents.isEmpty
        }
    }

    private func rows(for section: NoteListSection) -> some View {
        ForEach(section.rows) { row in
            Button {
                openEditor(for: row)
            } label: {
                NoteRowView(row: row)
            }
            .buttonStyle(.plain)
            .contextMenu {
                contextMenu(for: row)
            }
            .swipeActions(edge: .leading) {
                Button {
                    toggleFavorite(row)
                } label: {
                    favoriteLabel(isFavorite: row.favorite)
                }
                .tint(.yellow)
            }
            .swipeActions(edge: .trailing) {
                if !row.readOnly {
                    Button(role: .destructive) {
                        delete(row)
                    } label: {
                        Label(String(localized: "Delete", comment: "Action to delete a note"), systemImage: "trash")
                    }
                }
            }
        }
    }

    /// Read-only notes keep only the actions the server allows for them: favorite and share.
    @ViewBuilder
    private func contextMenu(for row: NoteListRow) -> some View {
        if canRename, !row.readOnly {
            Button {
                renameText = row.title
                noteToRename = row.noteID
            } label: {
                Label(String(localized: "Rename…", comment: "Action to change title of a note"), systemImage: "square.and.pencil")
            }
        }

        if isNextcloud(), !row.readOnly {
            Button {
                openCategories(for: row)
            } label: {
                Label(String(localized: "Category…", comment: "Action to change category of a note"), systemImage: "folder")
            }
        }

        Button {
            toggleFavorite(row)
        } label: {
            favoriteLabel(isFavorite: row.favorite)
        }

        Button {
            share(row)
        } label: {
            Label(String(localized: "Share", comment: "Action to share a note"), systemImage: "square.and.arrow.up")
        }

        if !row.readOnly {
            Button(role: .destructive) {
                delete(row)
            } label: {
                Label(String(localized: "Delete", comment: "Action to delete a note"), systemImage: "trash")
            }
        }
    }

    private func openEditor(for row: NoteListRow) {
        guard let note = model.note(for: row.noteID) else { return }
        NotesPresenter.openEditor(for: note, isNewNote: false)
    }

    private func openCategories(for row: NoteListRow) {
        guard let note = model.note(for: row.noteID) else { return }
        NotesPresenter.openCategories(for: note, categories: Note.categories() ?? [])
    }

    private func share(_ row: NoteListRow) {
        guard let note = model.note(for: row.noteID) else { return }
        NotesPresenter.share(note: note, exporter: &exporter)
    }

    private func delete(_ row: NoteListRow) {
        guard let note = model.note(for: row.noteID) else { return }
        Task {
            await NoteSessionManager.shared.delete(note: note)
        }
    }

    @ViewBuilder
    private func favoriteLabel(isFavorite: Bool) -> some View {
        if isFavorite {
            Label(String(localized: "Remove from Favorites", comment: "Action to unmark a note as favorite"), systemImage: "star.slash")
        } else {
            Label(String(localized: "Favorite", comment: "Action to mark a note as favorite"), systemImage: "star")
        }
    }

    private func toggleFavorite(_ row: NoteListRow) {
        guard let note = model.toggleFavorite(for: row.noteID) else { return }
        Task {
            await NoteSessionManager.shared.update(note: note, updateModified: false)
        }
    }

    private func commitRename() {
        guard let noteID = noteToRename,
              let note = model.note(for: noteID),
              !note.readOnly else { return }
        defer { noteToRename = nil }

        let newName = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !newName.isEmpty, newName != note.title else { return }

        note.title = newName
        Task {
            await NoteSessionManager.shared.update(note: note)
        }
    }

    private func showRefreshHint() {
        let body = Store.shared.offlineMode
            ? String(localized: "Offline Mode is on. Turn it off in Settings to sync.", comment: "Shown when pull-to-refresh is used in offline mode")
            : String(localized: "The server is not reachable.", comment: "Shown when pull-to-refresh is used without a connection to the server")

        var config = SwiftMessages.defaultConfig
        config.duration = .seconds(seconds: 3)

        SwiftMessages.show(config: config) {
            let view = MessageView.viewFromNib(layout: .cardView)
            view.configureTheme(.info, iconStyle: .default)
            view.configureDropShadow()
            view.button?.isHidden = true
            view.configureContent(title: String(localized: "Not Synchronized", comment: "Title of the hint shown when pull-to-refresh cannot sync"), body: body)
            return view
        }
    }
}
