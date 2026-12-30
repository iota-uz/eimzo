import SwiftUI

/// The three icon states the menu bar item can show, computed from `CoreEngine`'s real data —
/// never guessed. `idle` needs both listeners up and no request in flight; anything else that
/// isn't a request in progress counts as a problem, including not knowing yet (`status == nil`,
/// e.g. before the first refresh completes).
@MainActor
enum MenuBarIconState {
    case idle
    case requestInFlight
    case problem

    init(coreEngine: CoreEngine) {
        if coreEngine.constructionError != nil {
            self = .problem
        } else if coreEngine.isRequestInFlight {
            self = .requestInFlight
        } else if let status = coreEngine.status, status.ws, status.wss {
            self = .idle
        } else {
            self = .problem
        }
    }

    /// `LocalizedStringKey`, not `String`: a plain `String` here would make
    /// `.accessibilityLabel(state.accessibilityDescription)` render verbatim in whatever
    /// language this literal was written in, never looked up in the string catalogue.
    var accessibilityDescription: LocalizedStringKey {
        switch self {
        case .idle: "\(AppIdentity.productName) is running"
        case .requestInFlight: "\(AppIdentity.productName) has a request in progress"
        case .problem: "\(AppIdentity.productName) has a problem"
        }
    }
}

/// The IOTA disc as a menu bar glyph: half filled when all is well, filled right up while a website
/// is waiting, and with a dot beside it when something needs fixing.
@MainActor
private enum MenuBarGlyph {
    static let idle = image(.idle)
    static let requestInFlight = image(.requestInFlight)
    static let problem = image(.problem)
    static let signed: NSImage = {
        let symbol = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold)) ?? idle
        symbol.isTemplate = true
        return symbol
    }()

    private static func image(_ state: MenuBarIconState) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { bounds in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let disc = bounds.insetBy(dx: 2, dy: 2)
            context.setLineWidth(1.4)
            context.strokeEllipse(in: disc.insetBy(dx: 0.7, dy: 0.7))
            context.saveGState()
            context.clip(to: CGRect(x: bounds.midX, y: 0, width: bounds.width / 2, height: bounds.height))
            context.fillEllipse(in: disc)
            context.restoreGState()
            switch state {
            case .idle: break
            case .requestInFlight:
                context.fillEllipse(in: disc)
            case .problem:
                let dot = CGRect(x: 11, y: 11, width: 6.5, height: 6.5)
                context.setBlendMode(.clear)
                context.fillEllipse(in: dot.insetBy(dx: -1.5, dy: -1.5))
                context.setBlendMode(.normal)
                context.fillEllipse(in: dot)
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// The menu bar item's label (the glyph shown in the menu bar itself).
struct MenuBarIcon: View {
    var coreEngine: CoreEngine
    @State private var hasJustSigned = false

    var body: some View {
        let state = MenuBarIconState(coreEngine: coreEngine)
        Image(nsImage: hasJustSigned ? MenuBarGlyph.signed : glyph(state))
            .accessibilityLabel(state.accessibilityDescription)
            // The prompt closes before the signature exists. This is where it says it worked.
            .onChange(of: coreEngine.signatures.records.first?.id) { old, new in
                guard let new, let first = coreEngine.signatures.records.first, first.id == new, new != old,
                      first.date.timeIntervalSinceNow > -5 else { return }
                hasJustSigned = true
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    hasJustSigned = false
                }
            }
    }

    private func glyph(_ state: MenuBarIconState) -> NSImage {
        switch state {
        case .idle: MenuBarGlyph.idle
        case .requestInFlight: MenuBarGlyph.requestInFlight
        case .problem: MenuBarGlyph.problem
        }
    }
}

/// What opens under the menu bar icon: is it working, which keys are here, what was signed last.
/// Everything a person needs on an ordinary day, without the main window.
struct MenuBarContent: View {
    private static let keyLimit = 5
    private static let signatureLimit = 3

    var coreEngine: CoreEngine
    var updateChecker: UpdateChecker

    @Environment(\.openWindow) private var openWindow
    @Environment(\.locale) private var locale
    /// Read so the rows redraw when masking is switched; `CoreEngine.card(for:)` applies it.
    @AppStorage(UserSettings.maskSensitiveDataKey) private var maskSensitiveData = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                BrandMark().frame(width: 16, height: 16)
                Text(verbatim: AppIdentity.productName)
                    .font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                StatusButton(coreEngine: coreEngine)
                    .fixedSize()
            }
            .padding(.leading, 14)
            .padding(.trailing, 10)
            .frame(height: 46)
            Hairline()
            if let version = updateChecker.offeredVersion {
                HStack(spacing: 8) {
                    Text("Version \(String(version)) is available")
                        .font(.system(size: 12))
                    Spacer(minLength: 0)
                    UpdateButton(updateChecker: updateChecker, coreEngine: coreEngine)
                        .buttonStyle(.primaryPlate)
                        .fixedSize()
                }
                .padding(.leading, 14)
                .padding(.trailing, 10)
                .padding(.vertical, 8)
                Hairline()
            }
            keys.padding(6)
            signatures
            Hairline()
            VStack(spacing: 0) {
                command("Open \(AppIdentity.productName)", key: "o", hint: "⌘O") { open(.keys) }
                command("Add Key…", key: "n", hint: "⌘N") { Task { await add() } }
                command("Settings", key: ",", hint: "⌘,") { open(.settings) }
                command("Quit \(AppIdentity.productName)", key: "q", hint: "⌘Q") { NSApplication.shared.terminate(nil) }
            }
            .padding(6)
        }
        .frame(width: 312)
        .task {
            await coreEngine.refreshStatus()
            await coreEngine.refreshKeys()
        }
    }

    private func command(
        _ title: LocalizedStringKey, key: KeyEquivalent, hint: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: hint).foregroundStyle(.tertiary).accessibilityHidden(true)
            }
            .font(.system(size: 13))
            .frame(height: 28)
        }
        .buttonStyle(RowButtonStyle())
        .keyboardShortcut(key)
    }

    @ViewBuilder private var keys: some View {
        let all = coreEngine.cards
        if all.isEmpty {
            KeyDropArea(coreEngine: coreEngine).padding(6)
        } else {
            VStack(spacing: 0) {
                ForEach(all.prefix(Self.keyLimit)) { card in
                    Button {
                        coreEngine.pendingKeySelection = card.key.fullPath
                        open(.keys)
                    } label: {
                        KeyRow(card: card)
                    }
                    .buttonStyle(RowButtonStyle())
                }
                if all.count > Self.keyLimit {
                    Button { open(.keys) } label: {
                        Text("All keys: \(String(all.count))")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .frame(height: 26)
                    }
                    .buttonStyle(RowButtonStyle())
                }
            }
        }
    }

    @ViewBuilder private var signatures: some View {
        let records = coreEngine.signatures.records
        if !records.isEmpty {
            Hairline()
            VStack(alignment: .leading, spacing: 0) {
                Text("Recent signatures")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.top, 6)
                    .padding(.bottom, 2)
                ForEach(records.prefix(Self.signatureLimit)) { record in
                    Button { open(.activity) } label: {
                        SignatureRow(record: record, card: coreEngine.cardsById[record.card]).padding(.vertical, 5)
                    }
                    .buttonStyle(RowButtonStyle())
                }
            }
            .padding(6)
        }
    }

    private func add() async {
        let urls = await KeyPicker.pick()
        guard !urls.isEmpty else { return }
        coreEngine.pendingKeyMessage = await coreEngine.addKeys(urls).message(locale: locale)
        open(.keys)
    }

    /// An app without a Dock icon is not raised by `openWindow` alone, hence the `activate`.
    private func open(_ section: MainWindowSection) {
        coreEngine.pendingSection = section
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: MainWindow.id)
    }
}
