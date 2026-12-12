import AppKit
import SwiftUI

struct BookmarksSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(MainAppLink.self) private var mainApp
    @State private var installedBrowsers: Set<BookmarkBrowser> = []

    private var browsers: [BookmarkBrowser] {
        BookmarkBrowser.allCases.filter {
            installedBrowsers.contains($0) || settings.bookmarkBrowsers.contains($0.rawValue)
        }
    }

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: enabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .bookmarksEnable, title: "Enable Bookmarks",
                        subtitle: "Search bookmarks from your browsers.")
                }
            }
            Section {
                if browsers.isEmpty {
                    Text("No supported browsers found")
                        .foregroundStyle(.secondary)
                }
                ForEach(browsers) { browser in
                    Toggle(isOn: selection(for: browser)) { Text(verbatim: browser.name) }
                        .toggleStyle(.checkbox)
                }
                let blocked = browsers.filter { mainApp.status.bookmarkAccessDenied.contains($0) }
                if !blocked.isEmpty {
                    LabeledContent {
                        Button("Open Privacy Settings") { Permissions.openFullDiskAccessSettings() }
                    } label: {
                        Text("Bookmark Access Required")
                        Text(ListFormatter.localizedString(byJoining: blocked.map(\.name)))
                    }
                }
            } header: {
                SettingsSectionHeader(.bookmarkBrowsers)
            }
            .settingsEnabled(settings.bookmarksEnabled)
            Section {
                Picker("Search Bookmarks In", selection: $settings.bookmarkSearchMode) {
                    ForEach(BookmarkSearchMode.allCases) { mode in Text(mode.title).tag(mode) }
                }
                Toggle(isOn: $settings.bookmarkOpensSourceBrowser) {
                    Text("Open Bookmark’s Browser")
                    Text("Open links in their source browser. When off, use your default browser.")
                }
                Picker("Copy Link Shortcut", selection: $settings.bookmarkCopyShortcut) {
                    ForEach(BookmarkCopyShortcut.allCases) { shortcut in
                        Text(verbatim: shortcut.label).tag(shortcut)
                    }
                }
                Picker(selection: $settings.bookmarkStrictness) {
                    ForEach(BookmarkStrictness.allCases) { strictness in
                        Text(strictness.title).tag(strictness)
                    }
                } label: {
                    Text("Search Strictness")
                    Text("Use stricter matching to hide loose results on short queries.")
                }
            } header: {
                SettingsSectionHeader(.bookmarkBehaviour)
            }
            .settingsEnabled(settings.bookmarksEnabled)

            if settings.bookmarkSearchMode == .command {
                FeatureCommandsSection(owner: .bookmarks, anchor: .bookmarkCommands)
                    .settingsEnabled(settings.bookmarksEnabled)
            }
        }
        .formStyle(.grouped)
        .onAppear { refreshBrowsers() }
    }

    private var enabled: Binding<Bool> {
        Binding(
            get: { settings.bookmarksEnabled },
            set: { enabled in
                if enabled, !settings.hasBookmarkBrowserSelection {
                    let webURL = URL(string: "https://example.com")!
                    let app = NSWorkspace.shared.urlForApplication(toOpen: webURL)
                    let bundleID = app.flatMap(Bundle.init(url:))?.bundleIdentifier?.lowercased()
                    settings.bookmarkBrowsers = BookmarkBrowser.allCases
                        .filter { $0.bundleID.lowercased() == bundleID }.map(\.rawValue)
                }
                settings.bookmarksEnabled = enabled
            })
    }

    private func refreshBrowsers() {
        installedBrowsers = Set(
            BookmarkBrowser.allCases.filter {
                NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.bundleID) != nil
            })
    }

    private func selection(for browser: BookmarkBrowser) -> Binding<Bool> {
        Binding(
            get: { settings.bookmarkBrowsers.contains(browser.rawValue) },
            set: { enabled in
                var selected = Set(settings.bookmarkBrowsers)
                if enabled {
                    selected.insert(browser.rawValue)
                } else {
                    selected.remove(browser.rawValue)
                }
                settings.bookmarkBrowsers = selected.sorted()
            })
    }
}
