import Foundation
import Testing

@testable import Tinycast

struct BrowserBookmarkTests {
    private let guid = "1c4aae02-3770-4f8e-abe2-5af7a627e96f"

    @Test func readsOnlyWebBookmarksAndPreservesNestedFolders() throws {
        let data = Data(
            """
            {"roots":{"bookmark_bar":{"type":"folder","name":"Bookmarks Bar","children":[
              {"type":"folder","name":"Money","children":[
                {"type":"url","name":" YNAB ","url":"https://ynab.example/budget","guid":"\(guid)"},
                {"type":"url","name":"Bookmarklet","url":"javascript:void(0)"},
                {"type":"url","name":"Local file","url":"file:///tmp/readme"}
              ]}
            ]},"other":{"type":"folder","children":[
              {"type":"url","name":"","url":"http://notes.example/","id":"9"}
            ]}}}
            """.utf8)
        let bookmarks = try BrowserBookmark.decode(
            data, browser: .brave, profile: "Default", filename: "Bookmarks")
        #expect(bookmarks.map(\.name) == ["YNAB", "notes.example"])
        #expect(bookmarks.first?.folders == ["Money"])
        #expect(bookmarks.first?.url.host() == "ynab.example")
        #expect(bookmarks.first?.browser == .brave)
    }

    @Test func identitySurvivesRenamesAndSeparatesProfilesAndBrowsers() throws {
        let initial = try bookmark("YNAB", browser: .brave, profile: "Default", file: "Bookmarks")
        let renamed = try bookmark("Budget", browser: .brave, profile: "Default", file: "AccountBookmarks")
        let otherProfile = try bookmark("YNAB", browser: .brave, profile: "Profile 1", file: "Bookmarks")
        let otherBrowser = try bookmark("YNAB", browser: .chrome, profile: "Default", file: "Bookmarks")
        #expect(initial.id == renamed.id)
        #expect(initial.name != renamed.name)
        #expect(Set([initial.id, otherProfile.id, otherBrowser.id]).count == 3)
    }

    @Test func readsSafariBookmarksWithoutReadingListEntries() throws {
        let plist: [String: Any] = [
            "Children": [
                [
                    "Title": "Budget",
                    "Children": [
                        [
                            "URLString": "https://ynab.example", "WebBookmarkUUID": guid,
                            "URIDictionary": ["title": "YNAB", "extra": 1]
                        ]
                    ]
                ],
                [
                    "Title": "com.apple.ReadingList",
                    "Children": [
                        ["URLString": "https://reading.example"]
                    ]
                ]
            ]
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
        let bookmarks = try BrowserBookmark.decodeSafari(data)
        #expect(bookmarks.map(\.name) == ["YNAB"])
        #expect(bookmarks.first?.folders == ["Budget"])
        #expect(bookmarks.first?.browser == .safari)
    }

    @Test @MainActor func bookmarkRowsFollowModeAndBrowserLabelPreference() throws {
        let scratch = try ScratchDirectory("bookmark-index")
        let preferences = try ScratchDefaults("bookmark-index")
        let index = AppIndex(
            ranking: LauncherRankingStore(fileURL: scratch.url.appending(path: "ranking.json")),
            aliases: AliasStore(defaults: preferences.defaults))
        let item = try bookmark("YNAB", browser: .brave, profile: "Default", file: "Bookmarks")

        index.setBookmarks([item], inLauncher: true, showsBrowser: true)
        let match = try #require(index.matches("ynab").first(where: { $0.kind == .bookmark }))
        #expect(match.id == item.id)
        #expect(match.subtitle == "Brave")

        index.setBookmarks([item], inLauncher: false, showsBrowser: false)
        #expect(index.matches("ynab").allSatisfy { $0.kind != .bookmark })
        let commandMatch = try #require(index.bookmarkMatches("ynab").first)
        #expect(commandMatch.id == item.id)
        #expect(commandMatch.subtitle == nil)
    }

    @Test @MainActor func bothSearchModesUseGeneralSearchSensitivity() throws {
        let scratch = try ScratchDirectory("bookmark-sensitivity")
        let preferences = try ScratchDefaults("bookmark-sensitivity")
        let settings = AppSettings(defaults: preferences.defaults, domain: preferences.name)
        let index = AppIndex(
            ranking: LauncherRankingStore(fileURL: scratch.url.appending(path: "ranking.json")),
            aliases: AliasStore(defaults: preferences.defaults))
        index.start(settings: settings)
        let item = try bookmark("YNAB", browser: .brave, profile: "Default", file: "Bookmarks")
        index.setBookmarks([item], inLauncher: true, showsBrowser: false)

        settings.rootSearchSensitivity = .low
        #expect(index.matches("n").contains { $0.id == item.id })
        #expect(index.bookmarkMatches("n").map(\.id) == [item.id])

        settings.rootSearchSensitivity = .high
        #expect(!index.matches("n").contains { $0.id == item.id })
        #expect(index.bookmarkMatches("n").isEmpty)
    }

    @Test @MainActor func copyLinkUsesTheQuicklinkShortcutByDefaultAndCanSwitch() throws {
        let preferences = try ScratchDefaults("bookmark-copy-shortcut")
        let settings = AppSettings(defaults: preferences.defaults, domain: preferences.name)
        #expect(settings.bookmarkCopyShortcut == .commandControlC)
        #expect(settings.bookmarkCopyShortcut.matches(.copyPath))
        #expect(!settings.bookmarkCopyShortcut.matches(.copyFile))

        settings.bookmarkCopyShortcut = .commandShiftC
        let restored = AppSettings(defaults: preferences.defaults, domain: preferences.name)
        #expect(restored.bookmarkCopyShortcut.matches(.copyFile))
        #expect(!restored.bookmarkCopyShortcut.matches(.copyPath))
    }

    private func bookmark(
        _ name: String, browser: BookmarkBrowser, profile: String, file: String
    ) throws -> BrowserBookmark {
        let data = Data(
            """
            {"roots":{"other":{"children":[
              {"type":"url","name":"\(name)","url":"https://ynab.example","guid":"\(guid)"}
            ]}}}
            """.utf8)
        return try #require(
            BrowserBookmark.decode(data, browser: browser, profile: profile, filename: file).first)
    }
}
