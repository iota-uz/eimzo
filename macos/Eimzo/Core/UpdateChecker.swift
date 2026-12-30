import AppKit
import Security

/// Keeps the app current: asks iota.uz for the newest version, downloads it in the background and,
/// once the person says so, swaps the app for it and starts the new copy.
///
/// The server is not trusted. What decides whether a download may replace this app is Apple's
/// signature check, for our identifier and our team, on the very copy that will be installed. A
/// taken-over site can withhold an update but cannot supply one of its own, nor an older one.
@MainActor
@Observable
final class UpdateChecker {
    enum State: Equatable {
        case idle
        case checking
        case downloading(version: String)
        /// Verified and waiting for a click.
        case ready(version: String)
        /// Newer, but this copy cannot replace itself: another user owns it, or it runs from the image.
        case manual(version: String)
        case upToDate
        /// Already in the app's language.
        case failed(String)
    }

    private static let checkInterval: TimeInterval = 24 * 60 * 60
    /// After a failure, usually a Mac that has just woken without a network.
    private static let retryInterval: TimeInterval = 60 * 60

    private(set) var state: State = .idle
    private(set) var lastChecked: Date? = UserSettings.lastUpdateCheck

    var automaticChecks: Bool = UserSettings.automaticUpdateChecks {
        didSet { UserSettings.automaticUpdateChecks = automaticChecks }
    }

    var isBusy: Bool {
        switch state {
        case .checking, .downloading: true
        default: false
        }
    }

    /// The version worth a line in the menu and the main window.
    var offeredVersion: String? {
        switch state {
        case let .ready(version), let .manual(version): version
        default: nil
        }
    }

    /// Runs for the life of the app: it sits in the menu bar for weeks, often with no window opened.
    func runAutomaticChecks() async {
        // A development build would otherwise replace itself with the released one.
        #if DEBUG
            guard AppIdentity.isUpdateSourceOverridden else { return }
        #endif
        while !Task.isCancelled {
            if automaticChecks, isDue { await check() }
            try? await Task.sleep(for: .seconds(Self.retryInterval))
        }
    }

    private var isDue: Bool {
        switch state {
        // Nothing is staged after a launch, so the date of the last check says nothing yet.
        case .idle, .failed: return true
        case .checking, .downloading: return false
        case .ready, .manual, .upToDate:
            return lastChecked.map { Date.now.timeIntervalSince($0) >= Self.checkInterval } ?? true
        }
    }

    func check() async {
        guard !isBusy else { return }
        let previous = state
        state = .checking
        do {
            guard let current = AppVersion.current else { throw UpdateError.unreadable }
            let latest = try await UpdatePackage.latestVersion()
            lastChecked = .now
            UserSettings.lastUpdateCheck = lastChecked
            if latest <= current {
                state = .upToDate
            } else if !UpdatePackage.canReplaceApp {
                state = .manual(version: latest.text)
            } else if previous == .ready(version: latest.text) {
                state = previous
            } else {
                state = .downloading(version: latest.text)
                let staged = try await UpdatePackage.prepare(newerThan: current)
                state = .ready(version: staged.text)
            }
        } catch {
            state = .failed(describe(error))
        }
    }

    /// Replaces the app and restarts it, or opens the download when it cannot do that itself.
    func install() {
        if case .manual = state {
            NSWorkspace.shared.open(AppIdentity.downloadURL)
            return
        }
        guard case .ready = state, let current = AppVersion.current else { return }
        do {
            try UpdatePackage.install(newerThan: current)
            AppRelocator.relaunch(Bundle.main.bundleURL)
        } catch {
            state = .failed(describe(error))
        }
    }

    private func describe(_ error: Error) -> String {
        let locale = UserSettings.appLanguage.locale
        return switch error {
        case UpdateError.untrusted:
            locale.localizedAppString("The downloaded update is not signed by IOTA, so it was not installed.")
        case is UpdateError, is DecodingError:
            locale.localizedAppString("The update could not be read. Try again later.")
        default:
            error.localizedDescription
        }
    }
}

private enum UpdateError: Error {
    case unreadable
    case untrusted
}

/// The files behind an update. Nothing here touches the interface, so it stays off the main actor.
private enum UpdatePackage {
    private struct Manifest: Decodable { let version: String }

    private static let team = "NHKAT58H4S"
    private static let developerID = "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists "
        + "and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = \"\(team)\""

    private static var folder: URL {
        // Not the temporary folder, which macOS empties under an app that has run for days.
        URL.cachesDirectory.appendingPathComponent("uz.iota.eimzo/update", isDirectory: true)
    }

    private static var stagedApp: URL {
        folder.appendingPathComponent("\(AppIdentity.productName).app", isDirectory: true)
    }

    static var canReplaceApp: Bool {
        let app = Bundle.main.bundleURL
        return !AppRelocator.isTemporaryLocation(app.path)
            && FileManager.default.isWritableFile(atPath: app.path)
            && FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    static func latestVersion() async throws -> AppVersion {
        var request = URLRequest(url: AppIdentity.updateManifestURL, timeoutInterval: 20)
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let version = AppVersion(try JSONDecoder().decode(Manifest.self, from: data).version)
        else { throw UpdateError.unreadable }
        return version
    }

    /// Leaves a verified copy of the newest app in `stagedApp`.
    static func prepare(newerThan current: AppVersion) async throws -> AppVersion {
        let (download, response) = try await URLSession.shared.download(from: AppIdentity.downloadURL)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.unreadable }

        let files = FileManager.default
        try? files.removeItem(at: folder)
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let image = folder.appendingPathComponent("update.dmg")
        try files.moveItem(at: download, to: image)
        defer { try? files.removeItem(at: image) }
        // Before mounting: an image is parsed by the kernel, so only ours gets that far.
        try verify(image, developerID)

        let mount = folder.appendingPathComponent("image", isDirectory: true)
        try await run("/usr/bin/hdiutil", "attach", image.path, "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path)
        do {
            try files.copyItem(at: mount.appendingPathComponent(stagedApp.lastPathComponent), to: stagedApp)
        } catch {
            try? await run("/usr/bin/hdiutil", "detach", mount.path, "-force")
            throw error
        }
        try? await run("/usr/bin/hdiutil", "detach", mount.path, "-force")
        return try verifyStagedApp(newerThan: current)
    }

    static func install(newerThan current: AppVersion) throws {
        // Again, because the copy may have been waiting for days.
        _ = try verifyStagedApp(newerThan: current)
        _ = try FileManager.default.replaceItemAt(Bundle.main.bundleURL, withItemAt: stagedApp)
    }

    private static func verifyStagedApp(newerThan current: AppVersion) throws -> AppVersion {
        try verify(stagedApp, "identifier \"uz.iota.eimzo\" and " + developerID)
        // Read from the file: `Bundle` would answer from its cache for a path it has seen before.
        let info = NSDictionary(contentsOf: stagedApp.appendingPathComponent("Contents/Info.plist"))
        guard let version = (info?["CFBundleVersion"] as? String).flatMap(AppVersion.init), version > current
        else { throw UpdateError.unreadable }
        return version
    }

    private static func verify(_ file: URL, _ rule: String) throws {
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCreateWithPath(file as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
        else { throw UpdateError.untrusted }
    }

    private static func run(_ tool: String, _ arguments: String...) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let status = try await withCheckedThrowingContinuation { (done: CheckedContinuation<Int32, Error>) in
            process.terminationHandler = { done.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch { done.resume(throwing: error) }
        }
        guard status == 0 else { throw UpdateError.unreadable }
    }
}
