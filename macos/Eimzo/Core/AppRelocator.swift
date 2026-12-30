import AppKit

/// Offers to put the app into Applications when it was opened straight from the disk image.
///
/// Running from the image half-works, which is worse than not working: launch at login points at
/// a volume that will be gone, and the app disappears when the image is ejected.
@MainActor
enum AppRelocator {
    /// Returns true when a copy in Applications is taking over and this process is quitting.
    static func offerMoveIfNeeded(locale: Locale) -> Bool {
        let source = Bundle.main.bundleURL
        guard isTemporaryLocation(source.path) else { return false }

        let alert = NSAlert()
        alert.messageText = locale.localizedAppString("Move %@ to Applications?", AppIdentity.productName)
        alert.informativeText = locale.localizedAppString("It is running from the disk image now. Once moved, it can start with your Mac and stay available to websites.")
        alert.addButton(withTitle: locale.localizedAppString("Move to Applications"))
        alert.addButton(withTitle: locale.localizedAppString("Not Now"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return false }

        do {
            let target = try install(source)
            relaunch(target)
            return true
        } catch {
            let failure = NSAlert()
            failure.alertStyle = .warning
            failure.messageText = locale.localizedAppString("Could not move the app")
            failure.informativeText = locale.localizedAppString("Drag %@ onto Applications in the disk image window, then open it from there.", AppIdentity.productName)
            failure.runModal()
            return false
        }
    }

    /// A mounted image, or the read-only path macOS runs a freshly downloaded app from.
    nonisolated static func isTemporaryLocation(_ path: String) -> Bool {
        path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/")
    }

    /// Debug builds can install somewhere else, to try this out without touching the real folder.
    private static var applicationsFolder: URL {
        #if DEBUG
            if let override = ProcessInfo.processInfo.environment["EIMZO_APPLICATIONS"] {
                return URL(fileURLWithPath: override, isDirectory: true)
            }
        #endif
        return URL(fileURLWithPath: "/Applications", isDirectory: true)
    }

    private static func install(_ source: URL) throws -> URL {
        let files = FileManager.default
        let target = applicationsFolder
            .appendingPathComponent(source.lastPathComponent, isDirectory: true)
        // Copied beside the target first, so a copy that fails halfway never costs the version
        // already installed.
        let staged = target.deletingLastPathComponent()
            .appendingPathComponent(".\(source.lastPathComponent).\(UUID().uuidString)", isDirectory: true)
        do {
            try files.copyItem(at: source, to: staged)
            clearDownloadMark(staged)
            if files.fileExists(atPath: target.path) {
                // An older version still running holds the ports the new one needs.
                for app in NSWorkspace.shared.runningApplications
                where app.bundleURL?.standardizedFileURL == target.standardizedFileURL {
                    app.terminate()
                }
                try files.trashItem(at: target, resultingItemURL: nil)
            }
            try files.moveItem(at: staged, to: target)
        } catch {
            try? files.removeItem(at: staged)
            throw error
        }
        return target
    }

    /// Without this macOS would keep running the installed copy from a temporary read-only path,
    /// and this very question would come back on every launch. Gatekeeper has already checked the
    /// app by now: it is the one asking.
    private static func clearDownloadMark(_ app: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        process.arguments = ["-dr", "com.apple.quarantine", app.path]
        try? process.run()
        process.waitUntilExit()
    }

    /// Starts the new copy only once this process is gone, because both would want the same ports.
    static func relaunch(_ app: URL) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$2\"",
            "sh", String(ProcessInfo.processInfo.processIdentifier), app.path,
        ]
        try? process.run()
        NSApp.terminate(nil)
    }
}
