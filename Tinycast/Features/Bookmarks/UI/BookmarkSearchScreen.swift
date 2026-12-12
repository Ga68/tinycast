import SwiftUI

struct BookmarkSearchScreen: PaletteScreen {
    let rows: [AppEntry]
    let coordinator: BookmarkCoordinator
    let launcher: LauncherCoordinator
    let query: String
    let select: (Int) -> Void
    let openActions: () -> Void

    var primaryActionTitle: String { String(localized: "Open Bookmark") }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard rows.indices.contains(selection) else { return nil }
        let entry = rows[selection]
        return PopoverMenuContent(header: entry.name, items: [coordinator.copyLinkItem(for: entry)])
    }

    func activate(at selection: Int) {
        guard rows.indices.contains(selection) else { return }
        open(rows[selection])
    }

    func secondary(at selection: Int) -> Bool { false }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard rows.indices.contains(selection) else { return false }
        return coordinator.perform(shortcut, entry: rows[selection])
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        if rows.isEmpty {
            let needsAccess = !coordinator.accessDenied.isEmpty
            return AnyView(
                EmptyResults(
                    text: needsAccess
                        ? String(localized: "Bookmark Access Required")
                        : String(localized: "No bookmarks found"),
                    detail: needsAccess
                        ? String(localized: "Open Bookmarks settings to review browser access.") : nil,
                    systemImage: needsAccess ? "lock.shield" : "bookmark"))
        }
        return AnyView(
            LauncherList(
                results: rows, selectedRowID: rows.indices.contains(selection) ? rows[selection].id : nil,
                favorites: [], meetingCount: 0, suggestionCount: 0, matchCount: rows.count, scroll: scroll,
                onActivate: open,
                onActions: { entry in
                    guard let index = rows.firstIndex(where: { $0.id == entry.id }) else { return }
                    select(index)
                    openActions()
                }, onActivateFavorite: { _ in }, onFavoriteActions: { _ in }, onDropped: {}))
    }

    private func open(_ entry: AppEntry) {
        launcher.launch(entry, searchQuery: query)
    }
}
