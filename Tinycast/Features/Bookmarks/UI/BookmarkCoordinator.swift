import AppKit
import Observation

enum BookmarkArtwork {
    static let name = "BrowserBookmarks"
    static let resource = Bundle.main.url(forResource: name, withExtension: "png")

    static var entryIcon: EntryIcon? {
        resource.map { .artwork(path: $0.path, extent: 1) }
    }
}

@MainActor
@Observable
final class BookmarkCoordinator {
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let palette: PaletteCoordinator
    private let state: PaletteState
    private let message: (String, DialogTone) -> Void
    private let store = BookmarkStore()
    @ObservationIgnored private var records: [String: BrowserBookmark] = [:]
    private(set) var accessDenied: Set<BookmarkBrowser> = []

    init(
        settings: AppSettings, appIndex: AppIndex, palette: PaletteCoordinator, state: PaletteState,
        message: @escaping (String, DialogTone) -> Void
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.palette = palette
        self.state = state
        self.message = message
    }

    private var commandEnabled: Bool { settings.bookmarksEnabled && settings.bookmarkSearchMode == .command }

    func applySettings() {
        appIndex.setCommandsVisible([.searchBrowserBookmarks], commandEnabled)
        if !commandEnabled, state.mode == .bookmarks {
            palette.popToRootNow()
        }

        let selected = settings.bookmarkBrowsers.compactMap(BookmarkBrowser.init(rawValue:))
        let sources = settings.bookmarksEnabled ? Set(selected) : []
        let applicationSupport = URL.applicationSupportDirectory
        store.watch(sources, applicationSupport: applicationSupport) { [weak self] bookmarks, denied in
            guard let self else { return }
            records = Dictionary(uniqueKeysWithValues: bookmarks.map { ($0.id, $0) })
            accessDenied = denied
            publish()
        }
        publish()
    }

    func stop() { store.stop() }

    private func publish() {
        appIndex.setBookmarks(
            settings.bookmarksEnabled ? Array(records.values) : [],
            inLauncher: settings.bookmarksEnabled && settings.bookmarkSearchMode == .launcher,
            showsBrowser: settings.bookmarkOpensSourceBrowser)
    }

    func showSearch(query: String? = nil) {
        guard commandEnabled else { return }
        palette.togglePalette(mode: .bookmarks, seeding: query)
    }

    func open(_ entry: AppEntry) {
        guard settings.bookmarksEnabled, let bookmark = records[entry.id] else { return }
        let bundleID = settings.bookmarkOpensSourceBrowser ? bookmark.browser.bundleID : nil
        palette.hidePalette(restoreFocus: false)
        Task {
            do {
                try await QuicklinkLauncher.open(
                    bookmark.url.absoluteString, openWithBundleID: bundleID, inNewWindow: false)
            } catch {
                message(String(localized: "Couldn’t open bookmark"), .danger)
            }
        }
    }

    func copyLink(_ entry: AppEntry) {
        if Paster.copyPlainText(entry.url.absoluteString) {
            message(String(localized: "Link copied"), .success)
        } else {
            message(String(localized: "Couldn’t copy link"), .danger)
        }
    }

    func copyLinkItem(for entry: AppEntry) -> PopoverMenuItem {
        PopoverMenuItem(
            title: String(localized: "Copy Link"), systemImage: "doc.on.clipboard",
            shortcut: settings.bookmarkCopyShortcut.label
        ) { self.copyLink(entry) }
    }

    func perform(_ shortcut: PaletteShortcut, entry: AppEntry) -> Bool {
        guard settings.bookmarkCopyShortcut.matches(shortcut) else { return false }
        copyLink(entry)
        return true
    }
}
