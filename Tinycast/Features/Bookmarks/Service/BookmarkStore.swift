import Foundation
import OSLog

@MainActor
final class BookmarkStore {
    private struct Scan: Equatable, Sendable {
        var files: [URL: FileSnapshot] = [:]
        var denied: Set<BookmarkBrowser> = []
    }

    private struct FileSnapshot: Equatable, Sendable {
        let stamp: FileStamp
        let bookmarks: [BrowserBookmark]
    }

    private struct FileStamp: Equatable, Sendable {
        let fileNumber: UInt64
        let modification: Date
        let size: UInt64

        init(_ attributes: [FileAttributeKey: Any]) {
            fileNumber = (attributes[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
            modification = attributes[.modificationDate] as? Date ?? .distantPast
            size = (attributes[.size] as? NSNumber)?.uint64Value ?? 0
        }
    }

    private nonisolated static let logger = Logger(subsystem: "com.abueammar.tinycast", category: "bookmarks")
    private var sources: Set<BookmarkBrowser> = []
    private var refreshTask: Task<Void, Never>?
    private var bookmarks: [BrowserBookmark] = []
    private var denied: Set<BookmarkBrowser> = []

    isolated deinit { refreshTask?.cancel() }

    func watch(
        _ sources: Set<BookmarkBrowser>, applicationSupport: URL,
        onChange: @escaping ([BrowserBookmark], Set<BookmarkBrowser>) -> Void
    ) {
        guard self.sources != sources else { return }
        stop()
        self.sources = sources
        bookmarks.removeAll { !sources.contains($0.browser) }
        denied.formIntersection(sources)
        onChange(bookmarks, denied)
        guard !sources.isEmpty else { return }

        refreshTask = Task { [weak self] in
            var scan: Scan?
            while !Task.isCancelled {
                let updated = await Self.read(
                    sources, applicationSupport: applicationSupport, previous: scan?.files ?? [:])
                guard !Task.isCancelled else { break }
                if updated != scan {
                    scan = updated
                    self?.publish(updated, onChange: onChange)
                }
                do {
                    try await Task.sleep(for: .seconds(2))
                } catch {
                    break
                }
            }
        }
    }

    func stop() {
        refreshTask?.cancel()
        refreshTask = nil
        sources = []
    }

    private func publish(_ scan: Scan, onChange: ([BrowserBookmark], Set<BookmarkBrowser>) -> Void) {
        let files = scan.files
        var seen: Set<String> = []
        let records = files.keys.sorted { $0.path < $1.path }
            .flatMap { files[$0]?.bookmarks ?? [] }
            .filter { seen.insert($0.id).inserted }
        guard records != bookmarks || denied != scan.denied else { return }
        bookmarks = records
        denied = scan.denied
        onChange(records, denied)
    }

    @concurrent
    private static func read(
        _ browsers: Set<BookmarkBrowser>, applicationSupport: URL, previous: [URL: FileSnapshot]
    ) async -> Scan {
        let manager = FileManager.default
        var result = Scan()
        for browser in browsers {
            let files: [URL]
            do {
                files = try sourceFiles(
                    for: browser, applicationSupport: applicationSupport, manager: manager)
            } catch {
                if isDenied(error) {
                    result.denied.insert(browser)
                } else if !isMissing(error) {
                    logger.error(
                        "Could not list bookmark profiles for \(browser.name): \(error.localizedDescription)")
                }
                continue
            }
            for file in files {
                guard !Task.isCancelled else { return Scan() }
                do {
                    let attributes = try manager.attributesOfItem(atPath: file.path)
                    guard attributes[.type] as? FileAttributeType == .typeRegular else { continue }
                    let stamp = FileStamp(attributes)
                    if let cached = previous[file], cached.stamp == stamp {
                        result.files[file] = cached
                        continue
                    }
                    let data = try Data(contentsOf: file)
                    let bookmarks =
                        try browser == .safari
                        ? BrowserBookmark.decodeSafari(data)
                        : BrowserBookmark.decode(
                            data, browser: browser,
                            profile: file.deletingLastPathComponent().lastPathComponent,
                            filename: file.lastPathComponent)
                    result.files[file] = FileSnapshot(stamp: stamp, bookmarks: bookmarks)
                } catch {
                    if isMissing(error) { continue }
                    if isDenied(error) {
                        result.denied.insert(browser)
                    } else {
                        result.files[file] = previous[file]
                    }
                }
            }
        }
        return result
    }

    private nonisolated static func sourceFiles(
        for browser: BookmarkBrowser, applicationSupport: URL, manager: FileManager
    ) throws -> [URL] {
        guard let path = browser.profileDirectory else {
            return [
                applicationSupport.deletingLastPathComponent()
                    .appending(path: "Safari/Bookmarks.plist", directoryHint: .notDirectory)
            ]
        }
        let directory = applicationSupport.appending(path: path, directoryHint: .isDirectory)
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        let profiles = try manager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
        return profiles.flatMap { profile -> [URL] in
            guard let values = try? profile.resourceValues(forKeys: keys),
                values.isDirectory == true, values.isSymbolicLink == false
            else { return [] }
            return ["Bookmarks", "AccountBookmarks"].map {
                profile.appending(path: $0, directoryHint: .notDirectory)
            }
        }
    }

    private nonisolated static func isDenied(_ error: any Error) -> Bool {
        let error = error as NSError
        switch error.domain {
        case NSCocoaErrorDomain where error.code == NSFileReadNoPermissionError: return true
        case NSPOSIXErrorDomain:
            return error.code == Int(POSIXErrorCode.EPERM.rawValue)
                || error.code == Int(POSIXErrorCode.EACCES.rawValue)
        default:
            return (error.userInfo[NSUnderlyingErrorKey] as? NSError).map(isDenied) ?? false
        }
    }

    private nonisolated static func isMissing(_ error: any Error) -> Bool {
        let error = error as NSError
        return error.domain == NSCocoaErrorDomain
            && (error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError)
    }
}
