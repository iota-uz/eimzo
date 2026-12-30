import Foundation

/// Where this app keeps its own files: data under `~/Library/Application Support/IOTA E-IMZO`,
/// logs under `~/Library/Logs/IOTA E-IMZO`.
///
/// `CoreEngine` uses this to build the `EngineConfig` it constructs the `Engine` with, and
/// `InterimPlatform` uses the same helper for its `appSupportDir()`/`logsDir()` methods, so the
/// two can never disagree about where these directories live. Both callers ask for the
/// directory the same way and then check `exists(_:)` for themselves, since what to do about a
/// creation failure differs: `CoreEngine` turns it into a visible problem state, while
/// `Platform`'s protocol methods are synchronous and non-throwing and can only report the
/// intended path either way.
enum AppDirectories {
    static let folderName = "IOTA E-IMZO"

    /// `~/Library/Application Support/IOTA E-IMZO`. Creates it if absent,
    /// and the directory may still not exist afterward if creation failed (read-only or missing
    /// volume, say). Check `exists(_:)` if that matters to the caller.
    static func appSupportDirectory() -> URL {
        ensuredDirectory(searchPath: .applicationSupportDirectory, extraComponents: [])
    }

    /// `~/Library/Logs/IOTA E-IMZO`, same creation caveat as `appSupportDirectory()`.
    static func logsDirectory() -> URL {
        ensuredDirectory(searchPath: .libraryDirectory, extraComponents: ["Logs"])
    }

    static func exists(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        let found = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
        return found && isDirectory.boolValue
    }

    private static func ensuredDirectory(searchPath: FileManager.SearchPathDirectory, extraComponents: [String]) -> URL {
        // `FileManager` not knowing its own `Library` domain would be a broken installation,
        // not something this app can repair — falls back to a plain path under the home
        // directory so callers still get *something* to report rather than a crash.
        let fallback = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent("Library", isDirectory: true)
        var base = FileManager.default.urls(for: searchPath, in: .userDomainMask).first ?? fallback
        for component in extraComponents {
            base.appendPathComponent(component, isDirectory: true)
        }
        let url = base.appendingPathComponent(folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
