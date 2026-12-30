import AppKit
import ServiceManagement
import SwiftUI

/// Everything between "just installed" and "websites can sign", on one screen with one button.
///
/// Opens by itself on the first launch, and again from the main window's banner, the menu or
/// Settings whenever something needs fixing, which is why every row reads the real state instead
/// of assuming a fresh Mac.
enum FirstRunFlow {
    @MainActor
    static func presentIfNeeded(coreEngine: CoreEngine) {
        guard !UserSettings.hasCompletedFirstRun else { return }
        UserSettings.hasCompletedFirstRun = true
        present(coreEngine: coreEngine)
    }

    @MainActor
    static func present(coreEngine: CoreEngine) {
        SetupWindowController.show(coreEngine: coreEngine)
    }
}

/// A plain `NSWindow` rather than a `Scene`: this app has no Dock icon, and `openWindow` does not
/// reliably raise an accessory app's window. The size is fixed and measured once, before the
/// window shows; a reactive resize of a visible window is what `RequestPanelController`'s own doc
/// comment records as having crashed this app.
@MainActor
private final class SetupWindowController: NSObject, NSWindowDelegate {
    private static var current: SetupWindowController?
    private var window: NSWindow?

    static func show(coreEngine: CoreEngine) {
        if let current {
            NSApp.activate(ignoringOtherApps: true)
            current.window?.makeKeyAndOrderFront(nil)
            return
        }
        let controller = SetupWindowController()
        current = controller
        // Which rows there are decides the window's height, so that is settled before it opens.
        Task {
            _ = await coreEngine.waitForListeners()
            var found: ImportedPreferences?
            if !UserSettings.hasImportedOriginalSettings {
                let imported = await Task.detached(priority: .userInitiated) { PreferencesImporter.find() }.value
                found = imported.flatMap { $0.apiKeys.isEmpty && $0.pfxSearchFolder == nil ? nil : $0 }
            }
            controller.open(coreEngine: coreEngine, found: found)
        }
    }

    private func open(coreEngine: CoreEngine, found: ImportedPreferences?) {
        let portsAreUp = coreEngine.status.map { $0.ws && $0.wss } ?? true
        let hasQuitRow = !portsAreUp || MacPlatform().isLegacyClientProcessRunning()
        let height: CGFloat = 470 + (hasQuitRow ? 58 : 0) + (found == nil ? 0 : 54)
        let hostingView = NSHostingView(
            rootView: SetupRoot(
                coreEngine: coreEngine, found: found, height: height,
                onFinished: { [weak self] in self?.window?.close() }
            )
        )
        let size = hostingView.fittingSize
        hostingView.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = AppIdentity.productName
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        window.isReleasedWhenClosed = false
        window.contentView = hostingView
        window.center()
        window.delegate = self
        self.window = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        // Otherwise the first focus ring lands on "Choose…" and competes with the main button.
        window.makeFirstResponder(nil)
    }

    func windowWillClose(_ notification: Notification) {
        Self.current = nil
    }
}

/// Re-reads the app language on every change, so the picker on this very screen takes effect here.
private struct SetupRoot: View {
    var coreEngine: CoreEngine
    let found: ImportedPreferences?
    let height: CGFloat
    var onFinished: () -> Void

    var body: some View {
        SetupView(coreEngine: coreEngine, found: found, height: height, onFinished: onFinished)
            .environment(\.locale, coreEngine.appLanguage.locale)
    }
}

private enum SetupStepState: Equatable {
    case todo, working, done, failed
}

struct SetupView: View {
    var coreEngine: CoreEngine
    /// What there is to bring over from the original, if anything.
    let found: ImportedPreferences?
    /// Decided once, before the window opens; see `SetupWindowController`.
    let height: CGFloat
    var onFinished: () -> Void

    @Environment(\.locale) private var locale
    @State private var originalWasRunning = MacPlatform().isLegacyClientProcessRunning()
    @State private var quitState = SetupStepState.todo
    @State private var trustState = SetupStepState.todo
    @State private var loginState = SetupStepState.todo
    @State private var importState = SetupStepState.todo
    @State private var wantsLaunchAtLogin = true
    @State private var importedSites = 0
    @State private var isWorking = false

    private var isTrusted: Bool { coreEngine.status?.tlsTrusted ?? false }

    /// The ports are taken but the original's own bundle is not running: some other copy of it,
    /// which this app can name but cannot quit.
    private var portsTakenByOther: Bool {
        guard !originalWasRunning, let status = coreEngine.status else { return false }
        return !status.ws || !status.wss
    }

    private var isReady: Bool {
        guard let status = coreEngine.status else { return false }
        return status.ws && status.wss && status.tlsTrusted
            && (loginState == .done || !wantsLaunchAtLogin)
            && (found == nil || importState == .done)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            VStack(spacing: 0) {
                if originalWasRunning {
                    SetupRow(
                        state: quitState,
                        title: "Quit E-IMZO",
                        detail: quitState == .failed
                            ? "Quit it yourself, then try again."
                            : "Only one of the two can answer websites at a time. It stays installed."
                    )
                } else if portsTakenByOther {
                    SetupRow(
                        state: .failed,
                        title: "Another E-IMZO is running",
                        detail: "Quit it yourself, then try again."
                    )
                }
                SetupRow(
                    state: isTrusted ? .done : trustState,
                    title: "Let websites connect",
                    detail: trustState == .failed && !isTrusted
                        ? "macOS did not confirm it. Try again and enter this Mac's password."
                        : "macOS will ask for this Mac's password once."
                )
                SetupRow(
                    state: loginState,
                    title: "Start with this Mac",
                    detail: loginState == .failed
                        ? "macOS did not allow it. You can switch it on later in Settings."
                        : "Websites can sign without you opening the app first."
                ) {
                    Toggle("Start with this Mac", isOn: $wantsLaunchAtLogin)
                        .labelsHidden()
                        .toggleStyle(PlateToggleStyle(showsLabel: false))
                        .disabled(isWorking || loginState == .done)
                }
                if let found {
                    SetupRow(
                        state: importState,
                        title: "Bring over E-IMZO settings",
                        detail: importState == .done
                            ? "Sites: \(String(importedSites))"
                            : "Sites: \(String(found.apiKeys.count))"
                    )
                }
            }
            .padding(.horizontal, 32)

            KeyDropArea(coreEngine: coreEngine)
                .padding(.horizontal, 32)
                .padding(.top, 20)

            Spacer(minLength: 0)
            footer
        }
        .frame(width: 480, height: height)
        .background(Theme.canvas.ignoresSafeArea())
        .task {
            loginState = SMAppService.mainApp.status == .enabled ? .done : .todo
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            GuillocheView(figure: .brand, lineWidth: 0.6)
                .frame(width: 76, height: 76)
                .padding(.bottom, 14)
            Text(isReady ? "Everything is ready" : "Set up \(AppIdentity.productName)")
                .font(.system(size: 22, weight: .semibold))
                .tracking(-0.3)
            Text(isReady ? "Websites can now ask you to sign." : "One button, about a minute.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 32)
        .padding(.top, 16)
        .padding(.bottom, 16)
        .overlay(alignment: .topTrailing) {
            Picker("Language", selection: Binding(
                get: { coreEngine.appLanguage },
                set: { language in Task { await coreEngine.setAppLanguage(language) } }
            )) {
                ForEach(AppLanguage.allCases) { Text(verbatim: $0.displayName).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            .controlSize(.small)
            .padding(.trailing, 32)
            .padding(.top, 16)
        }
    }

    private var footer: some View {
        HStack {
            if !isReady {
                Button("Later", action: onFinished)
                    .buttonStyle(.largePlate)
                    .keyboardShortcut(.cancelAction)
                    .disabled(isWorking)
            }
            Spacer()
            if isWorking { ProgressView().controlSize(.small) }
            if isReady {
                Button("Done", action: onFinished)
                    .buttonStyle(.largePrimaryPlate)
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Set Up") { Task { await setUp() } }
                    .buttonStyle(.largePrimaryPlate)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isWorking)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 24)
    }

    /// Every unfinished row, in the order they depend on each other: the ports have to be free
    /// before there is a connection to trust, and importing sites goes through that connection.
    /// Safe to press again after a failure; whatever is already done is skipped.
    private func setUp() async {
        isWorking = true
        defer { isWorking = false }

        originalWasRunning = originalWasRunning || MacPlatform().isLegacyClientProcessRunning()
        if originalWasRunning, quitState != .done {
            quitState = .working
            quitState = await OriginalClient.quit() ? .done : .failed
            // Best effort: without it E-IMZO comes back at the next login and takes the ports.
            if quitState == .done { await LoginItemRemover.removeOriginalLoginItem() }
        }
        await coreEngine.restartListeners()

        if !isTrusted {
            trustState = .working
            await coreEngine.installTlsTrust()
            await coreEngine.refreshStatus()
            trustState = isTrusted ? .done : .failed
        }

        if wantsLaunchAtLogin, loginState != .done {
            loginState = .working
            do {
                try SMAppService.mainApp.register()
                loginState = .done
            } catch {
                loginState = .failed
                wantsLaunchAtLogin = false
            }
            if var settings = coreEngine.settings {
                settings.launchAtLogin = loginState == .done
                await coreEngine.updateSettings(settings)
            }
        }

        if let found, importState != .done, let status = coreEngine.status, status.ws {
            importState = .working
            await bringOver(found, wsPort: status.wsPort)
            importState = .done
            UserSettings.hasImportedOriginalSettings = true
        }
    }

    /// The search folder and the sites. Each site's key is checked again by the core's own
    /// signature check, one call per pair: a preferences file is not a trusted source, and the
    /// bulk form of the call stops at the first bad pair.
    private func bringOver(_ imported: ImportedPreferences, wsPort: UInt16) async {
        if let folder = imported.pfxSearchFolder, folder != "/Volumes",
           !UserSettings.extraKeyFolders.contains(folder) {
            UserSettings.extraKeyFolders.append(folder)
            await coreEngine.rescanKeys()
        }
        importedSites = 0
        for pair in imported.apiKeys {
            if await ApiKeyImporter.verify(domain: pair.domain, key: pair.key, wsPort: wsPort) == .verified {
                importedSites += 1
            }
        }
        await coreEngine.refreshSites()
    }
}

/// One line of the checklist: what it is, why, and how it went.
private struct SetupRow<Accessory: View>: View {
    let state: SetupStepState
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    @ViewBuilder var accessory: Accessory

    var body: some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .medium))
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(state == .failed ? AnyShapeStyle(Theme.danger) : AnyShapeStyle(.secondary))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                switch state {
                case .todo: accessory
                case .working: ProgressView().controlSize(.small)
                case .done:
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.good)
                        .accessibilityLabel("Done")
                case .failed:
                    Image(systemName: "exclamationmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.danger)
                        .accessibilityLabel("Needs attention")
                }
            }
            .padding(.vertical, 11)
        }
    }
}

extension SetupRow where Accessory == EmptyView {
    init(state: SetupStepState, title: LocalizedStringKey, detail: LocalizedStringKey) {
        self.init(state: state, title: title, detail: detail) { EmptyView() }
    }
}

private enum OriginalClient {
    private static func running() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { $0.bundleIdentifier == MacPlatform.legacyBundleIdentifier }
    }

    /// Asks it to quit, the ordinary way, and waits a few seconds for that to happen.
    @MainActor
    static func quit() async -> Bool {
        for app in running() { app.terminate() }
        for _ in 0..<20 where !running().isEmpty {
            try? await Task.sleep(for: .milliseconds(250))
        }
        return running().isEmpty
    }
}

/// Removes the original's own classic "Login Item" — confirmed against a real install: it is
/// registered as `tell application "System Events" to make new login item at end with
/// properties {path:"/Applications/E-IMZO.app", …}`, not as a `LaunchAgent`. Undoing that means asking System Events for whichever login item's path
/// matches the original's actual installed location — found via `NSWorkspace`, never assumed to
/// be `/Applications/E-IMZO.app` for every install — and deleting that one entry.
///
/// `false` covers every way this can fail to happen — the original isn't installed at all, no
/// login item matches, the person has never granted (or has denied) this app's own Automation
/// permission for System Events, or System Events simply doesn't answer — uniformly, and always
/// without throwing: per the controller addendum, this is reported as "could not find it" and
/// the rest of first run keeps working, never a failure of the flow itself. The very first call a
/// person ever makes into this raises the OS's own Automation permission prompt — another
/// OS-owned window this app cannot and must not script past, the same category as `Engine
/// .installTlsTrust`'s keychain prompt.
private enum LoginItemRemover {
    @discardableResult
    static func removeOriginalLoginItem() async -> Bool {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: MacPlatform.legacyBundleIdentifier) else {
            return false
        }
        let escapedPath = appURL.path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let script = """
        tell application "System Events"
            set matchingItems to every login item whose path is "\(escapedPath)"
            repeat with oneItem in matchingItems
                delete oneItem
            end repeat
            return (count of matchingItems) as string
        end tell
        """
        let output = await run(script)
        return (Int(output.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0) > 0
    }

    /// `NSAppleScript` runs synchronously and can block for as long as System Events takes to
    /// answer (including the time a person spends looking at the Automation permission prompt),
    /// so it runs off the main actor rather than freezing this window's UI while that happens.
    private static func run(_ source: String) async -> String {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var error: NSDictionary?
                let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
                continuation.resume(returning: result?.stringValue ?? "")
            }
        }
    }
}

/// What `PreferencesImporter` found in a throwaway copy of the original's preferences — nothing
/// has been verified or applied yet.
struct ImportedPreferences: Sendable {
    /// `/uz/yt/eimzo/websocket/server`'s `lang` leaf — `"ru"` or `"uz"`, exactly as stored.
    var lang: String?
    /// `/uz/yt/eimzo/websocket/server/menu/ext`'s `pfx.search.folder` leaf.
    var pfxSearchFolder: String?
    /// Every `(domain, apikey)` pair under `/uz/yt/eimzo/websocket/server/endpoint`, sorted by
    /// domain only for a stable display order — nothing about verification depends on the order.
    var apiKeys: [(domain: String, key: String)]

    var isEmpty: Bool { lang == nil && pfxSearchFolder == nil && apiKeys.isEmpty }
}

/// Reads the original's own preferences — never trusting anything in them beyond what
/// `SetupView` re-verifies through the core — from whichever of the two files a Java
/// preferences implementation on macOS is known to write them to (the controller addendum):
/// `~/Library/Preferences/uz.yt.eimzo.plist`, the original's own dedicated file, or — on other
/// JDKs — the shared `~/Library/Preferences/com.the original.util.prefs.plist` every Java
/// process's "user root" preferences can land in. `nil` covers the ordinary case: neither file
/// exists, or neither has anything under `/uz/yt/eimzo` — most people running this for the first
/// time never installed the original at all.
///
/// **Never reads the live file's path directly.** Each candidate is first copied to a throwaway
/// location under the system temporary directory and only the copy is ever opened — parsed, then
/// deleted again — so nothing this app does can be mistaken by `java.util.prefs` (or anything
/// else) for a write to the live file. The original's own preferences are read-only from this
/// app's point of view: someone may still want to run the original while they try this one.
///
/// **Never called from the main actor.** `find()` is a plain synchronous function — its caller
/// (`SetupView`) runs it inside `Task.detached`, off the main actor, before ever touching
/// `@State`. This is not only about a hostile symlink (`isRegularFile` below closes that case on
/// its own, by refusing to open anything the live path resolves to that isn't a plain file); an
/// entirely ordinary stalled or slow network home directory — not unusual in exactly the
/// institutional settings this app targets — would otherwise hang the very first screen anyone
/// ever sees, with no attacker involved at all.
enum PreferencesImporter {
    private static let candidateRelativePaths = [
        "Library/Preferences/uz.yt.eimzo.plist",
        "Library/Preferences/com.the original.util.prefs.plist",
    ]

    static func find() -> ImportedPreferences? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        for relativePath in candidateRelativePaths {
            let liveURL = home.appendingPathComponent(relativePath)
            guard isRegularFile(liveURL) else { continue }
            guard let copyURL = copyToThrowawayLocation(liveURL) else { continue }
            defer { try? FileManager.default.removeItem(at: copyURL) }
            guard let top = readPlistDictionary(copyURL), let root = legacyRoot(in: top) else { continue }
            let imported = extract(from: root)
            if !imported.isEmpty { return imported }
        }
        return nil
    }

    /// True only for a plain regular file at `url` — never a symlink (which could point
    /// anywhere, including a device file like `/dev/zero` that never reaches end-of-file) and
    /// never any other special file type. Checked with `attributesOfItem`, which — unlike
    /// `fileExists`, which follows a symlink to whatever it points at — reports on the item
    /// found at `url` itself.
    private static func isRegularFile(_ url: URL) -> Bool {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return false }
        return (attributes[.type] as? FileAttributeType) == .typeRegular
    }

    private static func copyToThrowawayLocation(_ liveURL: URL) -> URL? {
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("openimzo-import-\(UUID().uuidString).plist")
        do {
            try FileManager.default.copyItem(at: liveURL, to: destination)
            return destination
        } catch {
            return nil
        }
    }

    private static func readPlistDictionary(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        return object as? [String: Any]
    }

    /// Descends `path`, one node segment at a time (each stored as `"<segment>/"`, `java.util
    /// .prefs`'s own on-disk convention — see the controller addendum for the real, observed
    /// shape of both candidate files), returning the dictionary of leaf key/value pairs and
    /// further child nodes found there, or `nil` the moment a segment along the way is missing.
    private static func descend(_ node: [String: Any], _ path: [String]) -> [String: Any]? {
        guard let first = path.first else { return node }
        guard let next = node["\(first)/"] as? [String: Any] else { return nil }
        return descend(next, Array(path.dropFirst()))
    }

    /// The `/uz/yt/eimzo` node, whichever of the two file shapes `top` is: the dedicated file
    /// stores it under one key holding the whole absolute path; the shared file decomposes the
    /// same path one segment at a time from its own `"/"` root (that file's own top-level
    /// `java.util.prefs` "user root", shared by every Java process that lands in it).
    private static func legacyRoot(in top: [String: Any]) -> [String: Any]? {
        if let dedicated = top["/uz/yt/eimzo/"] as? [String: Any] {
            return dedicated
        }
        guard let sharedRoot = top["/"] as? [String: Any] else { return nil }
        return descend(sharedRoot, ["uz", "yt", "eimzo"])
    }

    private static func extract(from legacyRoot: [String: Any]) -> ImportedPreferences {
        guard let server = descend(legacyRoot, ["websocket", "server"]) else {
            return ImportedPreferences(lang: nil, pfxSearchFolder: nil, apiKeys: [])
        }
        let lang = server["lang"] as? String
        let folder = descend(server, ["menu", "ext"])?["pfx.search.folder"] as? String
        let apiKeys = (descend(server, ["endpoint"]) ?? [:])
            .compactMap { domain, value in (value as? String).map { (domain: domain, key: $0) } }
            .sorted { $0.domain < $1.domain }
        return ImportedPreferences(lang: lang, pfxSearchFolder: folder, apiKeys: apiKeys)
    }
}

/// Re-verifies one `(domain, apikey)` pair the exact way a real website would: a single `apikey`
/// RPC call over this engine's own plain WebSocket listener (`EngineStatus.wsPort`) — the one
/// place the core's real signature check (`openimzo_crypto::apikey::verify_domain`, reached through
/// `ApikeyService::register`) actually runs. A verified pair is cached and persisted by the core
/// itself as a side effect of this same call (`sites.json`), exactly as it would be for a real
/// site's own `apikey` call, so there is nothing further this app needs to persist on success.
///
/// The plain listener, not the TLS one: verifying an api key needs no encryption of its own (the
/// core generates the TLS certificate itself, and trusting it is step 2's own separate concern,
/// possibly not even done yet by the time this step runs), and connecting plain sidesteps every
/// certificate-trust question entirely.
enum ApiKeyImporter {
    enum Outcome { case verified, rejected, networkFailure }

    static func verify(domain: String, key: String, wsPort: UInt16) async -> Outcome {
        guard let url = URL(string: "ws://127.0.0.1:\(wsPort)/service/cryptapi") else { return .networkFailure }
        var request = URLRequest(url: url)
        request.setValue("https://\(domain)", forHTTPHeaderField: "Origin")
        let task = URLSession.shared.webSocketTask(with: request)
        task.resume()
        defer { task.cancel(with: .normalClosure, reason: nil) }

        let payload: [String: Any] = ["plugin": "", "name": "apikey", "arguments": [domain, key]]
        guard let body = try? JSONSerialization.data(withJSONObject: payload),
              let text = String(data: body, encoding: .utf8) else {
            return .networkFailure
        }

        do {
            try await task.send(.string(text))
            let message = try await withTimeout(seconds: 5) { try await task.receive() }
            guard case .string(let reply) = message,
                  let data = reply.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let success = object["success"] as? Bool
            else {
                return .networkFailure
            }
            return success ? .verified : .rejected
        } catch {
            return .networkFailure
        }
    }
}

/// `operation()`'s result, or a thrown `CancellationError` if `seconds` elapses first. Guards
/// `ApiKeyImporter.verify`'s own `receive()` against ever hanging this step indefinitely — every
/// real call the local dispatcher answers is fast (`apikey` is pure in-process signature
/// verification, no network lookup of its own), so this bound only ever matters when something
/// is actually wrong.
private func withTimeout<T: Sendable>(seconds: Double, operation: @escaping () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(for: .seconds(seconds))
            throw CancellationError()
        }
        // `next()` only returns `nil` once every task has already been consumed, which cannot
        // yet be true for the first call on a group that was just given two — but the project
        // rule is no force-unwrap reachable at runtime regardless of provable safety, so this is
        // a plain `guard` rather than `!`.
        guard let result = try await group.next() else {
            throw CancellationError()
        }
        group.cancelAll()
        return result
    }
}
