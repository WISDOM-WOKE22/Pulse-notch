import Foundation

/// The hook helper every agent config calls: `~/.local/bin/pulsenotch-hook` (AGENTS.md §2.1).
///
/// It is a **copy** of the helper inside the app, not a link to it. A link breaks as soon as the app
/// moves (dragged to /Applications, a rebuild in another folder, a renamed copy), and then every hook
/// fails. A copy keeps working, and when the app isn't running it still exits at once. The app
/// refreshes the copy on every launch, so it always matches the running version.
public enum HookHelperFile {
    public enum Outcome: Equatable, Sendable {
        /// Already the same bytes.
        case current
        /// Written: new, or replacing an older copy or a link (`from` is where a link pointed).
        case written(replacedLink: String?)
        /// Nothing there and nothing asked for it.
        case notNeeded
    }

    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/bin/pulsenotch-hook")
    }

    /// Makes `url` an exact copy of `bundled`. Writes only when something differs, and atomically (a
    /// temporary file renamed into place), so a hook running at that moment keeps its old file.
    /// `create`: write even if nothing is there yet (set when hooks or the status line are installed).
    @discardableResult
    public static func refresh(from bundled: URL, to url: URL = defaultURL, create: Bool) throws -> Outcome {
        let fm = FileManager.default
        let link = try? fm.destinationOfSymbolicLink(atPath: url.path)
        let exists = link != nil || fm.fileExists(atPath: url.path)
        guard exists || create else { return .notNeeded }
        let source = try Data(contentsOf: bundled)
        if link == nil, exists, (try? Data(contentsOf: url)) == source, fm.isExecutableFile(atPath: url.path) { return .current }

        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temp = url.deletingLastPathComponent().appending(path: ".pulsenotch-hook.\(ProcessInfo.processInfo.processIdentifier).tmp")
        try? fm.removeItem(at: temp)
        try source.write(to: temp)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: temp.path)
        // rename(2) replaces a file or a link in one step.
        guard rename(temp.path, url.path) == 0 else {
            let code = errno
            try? fm.removeItem(at: temp)
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "Couldn't write \(url.path): \(String(cString: strerror(code)))"])
        }
        return .written(replacedLink: link)
    }

    /// Removes the helper when no agent uses it any more.
    public static func remove(at url: URL = defaultURL) {
        try? FileManager.default.removeItem(at: url)
    }
}
