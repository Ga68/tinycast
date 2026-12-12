import Foundation

enum BookmarkBrowser: String, CaseIterable, Codable, Identifiable, Sendable {
    case brave, chrome, edge, vivaldi, chromium, safari

    var id: String { rawValue }
    var name: String { browser.name }
    var bundleID: String { browser.bundleID }
    var profileDirectory: String? { browser.profileDirectory }

    private var browser: (name: String, bundleID: String, profileDirectory: String?) {
        switch self {
        case .brave: ("Brave", "com.brave.Browser", "BraveSoftware/Brave-Browser")
        case .chrome: ("Google Chrome", "com.google.Chrome", "Google/Chrome")
        case .edge: ("Microsoft Edge", "com.microsoft.edgemac", "Microsoft Edge")
        case .vivaldi: ("Vivaldi", "com.vivaldi.Vivaldi", "Vivaldi")
        case .chromium: ("Chromium", "org.chromium.Chromium", "Chromium")
        case .safari: ("Safari", "com.apple.Safari", nil)
        }
    }
}

enum BookmarkSearchMode: String, CaseIterable, Identifiable, Sendable {
    case launcher, command

    var id: String { rawValue }

    var title: String {
        switch self {
        case .launcher: String(localized: "Main Launcher")
        case .command: String(localized: "Search Bookmarks")
        }
    }
}

enum BookmarkStrictness: String, CaseIterable, Identifiable, Sendable {
    case loose, balanced, strict

    var id: String { rawValue }

    var title: String {
        switch self {
        case .loose: String(localized: "Loose")
        case .balanced: String(localized: "Balanced")
        case .strict: String(localized: "Strict")
        }
    }

    var sensitivity: SearchSensitivity {
        switch self {
        case .loose: .low
        case .balanced: .medium
        case .strict: .high
        }
    }
}

enum BookmarkCopyShortcut: String, CaseIterable, Identifiable, Sendable {
    case commandC, commandOptionC

    var id: String { rawValue }
    var label: String { self == .commandC ? "⌘C" : "⌘⌥C" }

    func matches(_ shortcut: PaletteShortcut) -> Bool {
        switch self {
        case .commandC: shortcut == .copy
        case .commandOptionC: shortcut == .copyName
        }
    }
}

struct BrowserBookmark: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let url: URL
    let browser: BookmarkBrowser
    let folders: [String]

    private struct Document: Decodable {
        let roots: [String: Node]
    }

    private struct Node: Decodable {
        let type: String?
        let name: String?
        let url: String?
        let id: String?
        let guid: String?
        let children: [Self]?
    }

    nonisolated static func decode(
        _ data: Data, browser: BookmarkBrowser, profile: String, filename: String
    ) throws -> [Self] {
        let roots = try JSONDecoder().decode(Document.self, from: data).roots
        let scope = "bookmark:\(browser.rawValue)/\(profile)"
        var bookmarks: [Self] = []

        func visit(_ node: Node, folders: [String]) {
            if node.type == "url" {
                guard let address = node.url else { return }
                let identity =
                    node.guid.flatMap(UUID.init(uuidString:))?.uuidString
                    ?? "\(filename)/\(node.id ?? address)"
                if let bookmark = Self(
                    address: address, id: "\(scope)/\(identity)", name: node.name,
                    browser: browser, folders: folders)
                {
                    bookmarks.append(bookmark)
                }
            } else if node.type == "folder" {
                let path = node.name.flatMap { $0.isEmpty ? nil : folders + [$0] } ?? folders
                for child in node.children ?? [] { visit(child, folders: path) }
            }
        }

        for key in roots.keys.sorted() {
            for node in roots[key]?.children ?? [] { visit(node, folders: []) }
        }
        return bookmarks
    }

    private struct SafariNode: Decodable {
        struct URI: Decodable {
            let title: String?
        }

        let title: String?
        let address: String?
        let webID: String?
        let uri: URI?
        let children: [Self]?

        enum CodingKeys: String, CodingKey {
            case title = "Title"
            case address = "URLString"
            case webID = "WebBookmarkUUID"
            case uri = "URIDictionary"
            case children = "Children"
        }
    }

    nonisolated static func decodeSafari(_ data: Data) throws -> [Self] {
        let root = try PropertyListDecoder().decode(SafariNode.self, from: data)
        var bookmarks: [Self] = []
        func visit(_ node: SafariNode, folders: [String]) {
            if let address = node.address {
                if let bookmark = Self(
                    address: address, id: "bookmark:safari/\(node.webID ?? address)",
                    name: node.uri?.title, browser: .safari, folders: folders)
                {
                    bookmarks.append(bookmark)
                }
            } else {
                guard node.title != "com.apple.ReadingList" else { return }
                let path = node.title.flatMap { $0.isEmpty ? nil : folders + [$0] } ?? folders
                for child in node.children ?? [] { visit(child, folders: path) }
            }
        }
        for node in root.children ?? [] { visit(node, folders: []) }
        return bookmarks
    }

    private nonisolated init?(
        address: String, id: String, name: String?, browser: BookmarkBrowser, folders: [String]
    ) {
        guard let url = URL(string: address),
            let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
            let host = url.host(), !host.isEmpty
        else { return nil }
        let title = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.id = id
        self.name = title.isEmpty ? host : title
        self.url = url
        self.browser = browser
        self.folders = folders
    }
}
