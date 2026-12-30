import AppKit
import SwiftUI

/// Replaces a value with dots while masking is on.
///
/// The mask is a fixed run, never the length of what it hides. A mask that grows and shrinks with
/// its value leaks the length of a name and the number of digits in an identifier — and for a
/// national identifier, whose format is public and whose length is fixed, length plus format is
/// most of the way to knowing its shape. Eight dots for everything, always.
enum SensitiveText {
    static let mask = "••••••••"

    static func render(_ value: String, hidden: Bool) -> String {
        guard hidden, !value.isEmpty else { return value }
        return mask
    }
}

/// A key file's alias is all lower case and its dates are machine-written. This is only about how
/// they look: nothing here is ever compared, stored or sent back to the core.
enum ReadableText {
    private static let legalForms: Set<String> = ["mchj", "ooo", "xk", "aj", "ao", "yatt", "ip", "qk", "sp", "dk", "duk"]

    /// Capitals for text that has none. Anything already containing one is left as it was written.
    static func name(_ value: String) -> String {
        guard value == value.lowercased() else { return value }
        return value.split(separator: " ", omittingEmptySubsequences: false).map { word in
            let letters = word.filter(\.isLetter)
            if legalForms.contains(String(letters)) { return word.uppercased() }
            guard let first = word.firstIndex(where: \.isLetter) else { return String(word) }
            return word[..<first] + word[first].uppercased() + word[word.index(after: first)...]
        }.joined(separator: " ")
    }

    /// "2028.01.10 23:59:59" as "10 января 2028 г.". Anything else comes back unchanged.
    static func date(_ value: String, locale: Locale) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy.MM.dd HH:mm:ss"
        guard let date = parser.date(from: value) else { return value }
        return date.formatted(Date.FormatStyle(date: .long, time: .omitted, locale: locale))
    }
}

extension ReadableText {
    /// The same date, short enough for the corner of a card.
    static func shortDate(_ value: String, locale: Locale) -> String {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy.MM.dd HH:mm:ss"
        guard let date = parser.date(from: value) else { return value }
        return date.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: locale))
    }
}

/// How a key's validity reads at a glance.
///
/// `unknown` is a real state and not a synonym for "fine": a locked PFX whose alias carries no
/// `validto` has no expiry date to judge, and a badge that quietly said "Valid" for it would be
/// asserting something nobody has checked.
enum KeyValidity {
    case unknown
    case valid(daysRemaining: Int64)
    case expiringSoon(daysRemaining: Int64)
    case expired

    /// Expired or about to be. A key that is simply fine needs no badge.
    var needsAttention: Bool {
        switch self {
        case .expired, .expiringSoon: true
        case .valid, .unknown: false
        }
    }

    /// A month. Long enough that someone can still get a new key issued before the old one stops
    /// working, which is the only thing this warning is for.
    static let soonThresholdDays: Int64 = 30

    init(hasValidity: Bool, expired: Bool, daysRemaining: Int64) {
        if !hasValidity {
            self = .unknown
        } else if expired {
            self = .expired
        } else if daysRemaining <= Self.soonThresholdDays {
            self = .expiringSoon(daysRemaining: daysRemaining)
        } else {
            self = .valid(daysRemaining: daysRemaining)
        }
    }
}

struct ValidityBadge: View {
    let validity: KeyValidity

    var body: some View {
        switch validity {
        case .unknown: Text("Unknown").foregroundStyle(.secondary)
        case .expired: Text("Expired").foregroundStyle(Theme.danger)
        case .expiringSoon: Text("Expires soon").foregroundStyle(Theme.warning)
        case .valid: Text("Valid").foregroundStyle(Theme.good)
        }
    }
}

/// Everything one row of the Keys list shows, resolved once.
///
/// The certificate summary, when the person has unlocked this key this session, wins over what
/// the row was scanned with — that is the whole point of unlocking one.
struct KeyPresentation {
    let identity: KeyIdentity
    let validity: KeyValidity
    let validFrom: String
    let validTo: String
    let issuerName: String
    let serialNumber: String
    let publicKeyAlgName: String
    let subjectName: String
    /// True only for a PFX still waiting on its password. A YKS with nothing to show cannot be
    /// unlocked, so it never offers to be.
    let isLocked: Bool

    init(_ key: KeyEntry, unlocked: CertificateSummary?) {
        identity = unlocked?.identity ?? key.identity
        issuerName = unlocked?.issuerName ?? key.issuerName
        serialNumber = unlocked?.serialNumber ?? key.serialNumber
        publicKeyAlgName = unlocked?.publicKeyAlgName ?? key.publicKeyAlgName
        subjectName = unlocked?.subjectName ?? key.subjectName
        isLocked = unlocked == nil && key.locked
        if let unlocked {
            validFrom = unlocked.validFrom
            validTo = unlocked.validTo
            validity = KeyValidity(hasValidity: true, expired: unlocked.expired, daysRemaining: unlocked.daysRemaining)
        } else {
            validFrom = key.validFrom
            validTo = key.validTo
            validity = KeyValidity(hasValidity: key.hasValidity, expired: key.expired, daysRemaining: key.daysRemaining)
        }
    }

    /// What to call this key. The alias names the person even when the certificate cannot be
    /// read, which is why a locked PFX is not anonymous; the file name is the last resort.
    func displayName(fallback: String) -> String {
        if !identity.commonName.isEmpty { return ReadableText.name(identity.commonName) }
        if !identity.organisation.isEmpty { return organisation }
        return fallback
    }

    var organisation: String { ReadableText.name(identity.organisation) }

    /// The national identifier to show in the list, with the label the original uses for it.
    /// An organisation's key leads with the organisation's tax number; a person's with PINFL.
    var primaryIdentifier: (label: LocalizedStringKey, value: String)? {
        if identity.isOrganisation, !identity.tinOrganisation.isEmpty {
            return ("TIN", identity.tinOrganisation)
        }
        if !identity.pinfl.isEmpty { return ("PINFL", identity.pinfl) }
        if !identity.tinIndividual.isEmpty { return ("TIN", identity.tinIndividual) }
        if !identity.tinOrganisation.isEmpty { return ("TIN", identity.tinOrganisation) }
        return nil
    }
}

/// Everything that can be done to a key, the same in the row's context menu and the detail panel.
private struct KeyActions: View {
    let key: KeyEntry
    let isLocked: Bool
    /// The detail panel has the two everyday ones as buttons already.
    var isInDetail = false
    @Binding var activeSheet: KeysView.ActiveSheet?
    let onRemove: () -> Void

    var body: some View {
        let isPfxKey = key.format == "PFX"
        if !isInDetail {
            Button("Change Password…") { activeSheet = .changePassword(key) }
            Button("Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: key.fullPath)])
            }
            Divider()
        }
        if isPfxKey {
            if isLocked {
                Button("Read Certificate…") { activeSheet = .unlock(key) }
            }
            Button("Export QR-key…") { activeSheet = .exportQrKey(key) }
        }
        Button(isPfxKey ? "Convert to YKS…" : "Convert to PFX…") { activeSheet = .convert(key) }
        // Only for keys in the app's own folder. A key on a stick or in the person's own folder
        // is theirs to manage.
        if KeyLibrary.contains(path: key.fullPath) {
            Divider()
            Button("Move to Trash…", role: .destructive, action: onRemove)
        }
    }
}

/// One label-and-value line in the detail panel. Left out entirely when the value is empty,
/// rather than shown as a dash: a panel of twenty rows where half read "—" hides the six that
/// say something.
private struct DetailRow: View {
    let label: LocalizedStringKey
    let value: String
    /// A second, dimmer line under the value — the OID an identifier came from, say.
    var note: String?
    /// Whether this particular field is one of the ones masking covers. The note is never
    /// masked: an OID is a public constant, and hiding it would hide what the row means rather
    /// than what it says.
    var sensitive: Bool = false
    var isHidden: Bool = false
    /// Offers to copy the value while the pointer is on the row.
    var copies = true
    @State private var isHovered = false

    var body: some View {
        if !value.isEmpty {
            LabeledContent {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    VStack(alignment: .leading, spacing: 1) {
                        // Two branches rather than one `Text` with a conditional modifier:
                        // `.textSelection(_:)` is generic over the selectability type, so
                        // `cond ? .disabled : .enabled` is two different types in one expression and
                        // does not compile. Selection is off while masked so the real value cannot
                        // be copied out of a row that is showing dots.
                        if sensitive && isHidden {
                            Text(verbatim: SensitiveText.mask)
                                .textSelection(.disabled)
                        } else {
                            Text(verbatim: value)
                                .textSelection(.enabled)
                        }
                        if let note, !note.isEmpty {
                            Text(verbatim: note)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Spacer(minLength: 4)
                    if copies, !(sensitive && isHidden) {
                        CopyButton(label: label, value: value).opacity(isHovered ? 1 : 0)
                    }
                }
            } label: {
                Text(label)
            }
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
        }
    }
}

/// The selected key: its certificate, what can be done with it, and its fields.
struct KeyDetailPanel: View {
    let key: KeyEntry
    var coreEngine: CoreEngine
    @Binding var activeSheet: KeysView.ActiveSheet?
    let isHidden: Bool
    let onToggleReveal: () -> Void
    let maskingEnabled: Bool
    /// Set by `KeysView` after a successful password change, which deletes the saved password
    /// without altering `key`'s path or alias below — the value itself is unused here beyond
    /// forcing the `.task(id:)` it is folded into to re-run.
    let savedPasswordRefresh: Int
    let onRemove: () -> Void

    @Environment(\.locale) private var locale
    @State private var hasSavedPassword = false
    @State private var showingTechnical = false

    var body: some View {
        let shown = KeyPresentation(key, unlocked: coreEngine.unlockedSummary(for: key))
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                KeyCard(card: coreEngine.card(for: key, isHidden: isHidden))

                HStack(spacing: 8) {
                    Button("Change Password…") { activeSheet = .changePassword(key) }
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: key.fullPath)])
                    }
                    if maskingEnabled {
                        Button(isHidden ? "Show" : "Hide", action: onToggleReveal)
                            .help(isHidden ? "Show this key's details" : "Hide this key's details")
                    }
                    Spacer(minLength: 0)
                    Menu {
                        KeyActions(
                            key: key, isLocked: shown.isLocked, isInDetail: true,
                            activeSheet: $activeSheet, onRemove: onRemove
                        )
                    } label: {
                        Image(systemName: "ellipsis").accessibilityLabel("Actions")
                    }
                    .menuIndicator(.hidden)
                    .menuStyle(.button)
                    .fixedSize()
                }
                .buttonStyle(.plate)
                .padding(.top, 14)
                .padding(.bottom, 18)

                facts(shown)
            }
            .labeledContentStyle(FactRowStyle())
            .frame(maxWidth: 520)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .task(id: "\(key.fullPath)\u{0}\(key.alias)\u{0}\(savedPasswordRefresh)") {
            // Re-read whenever the selected key changes, not just on first appearance: the panel
            // is reused across selections, so a stale value from the previously selected key
            // would otherwise decide whether this one shows a saved-password row. Also re-read
            // when `savedPasswordRefresh` is bumped, since a password change forgets the saved
            // password without changing the path or alias this id is otherwise keyed on.
            hasSavedPassword = SavedPasswordStore.hasSavedPassword(path: key.fullPath, alias: key.alias)
        }
    }

    @ViewBuilder private func facts(_ shown: KeyPresentation) -> some View {
        DetailRow(label: "Owner", value: shown.displayName(fallback: key.name), sensitive: true, isHidden: isHidden)
        DetailRow(label: "Organisation", value: shown.organisation, sensitive: true, isHidden: isHidden)
        DetailRow(label: "Position", value: ReadableText.name(shown.identity.position))
        DetailRow(label: "PINFL", value: shown.identity.pinfl, sensitive: true, isHidden: isHidden)
        DetailRow(label: "Tax number (person)", value: shown.identity.tinIndividual, sensitive: true, isHidden: isHidden)
        DetailRow(label: "Tax number (organisation)", value: shown.identity.tinOrganisation, sensitive: true, isHidden: isHidden)
        LabeledContent("Status") { ValidityBadge(validity: shown.validity) }
        DetailRow(label: "Valid from", value: ReadableText.date(shown.validFrom, locale: locale), copies: false)
        DetailRow(label: "Valid to", value: ReadableText.date(shown.validTo, locale: locale), copies: false)
        CardStyleEditor(alias: key.alias, styles: coreEngine.cardStyles)

        if hasSavedPassword {
            LabeledContent("Saved password") {
                HStack {
                    Text("Kept behind Touch ID")
                    Spacer()
                    Button("Forget Saved Password") {
                        SavedPasswordStore.forget(path: key.fullPath, alias: key.alias)
                        hasSavedPassword = false
                    }
                    .buttonStyle(.plate)
                }
            }
        }

        Button { showingTechnical.toggle() } label: {
            HStack(spacing: 6) {
                Text("Technical details")
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(showingTechnical ? 90 : 0))
                    .accessibilityHidden(true)
                Spacer()
            }
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        if showingTechnical {
            DetailRow(label: "Certificate serial", value: shown.serialNumber, sensitive: true, isHidden: isHidden)
            DetailRow(label: "Subject serial", value: shown.identity.aliasSerialNumber, note: "SERIALNUMBER", sensitive: true, isHidden: isHidden)
            DetailRow(label: "Key algorithm", value: shown.publicKeyAlgName)
            DetailRow(label: "Issuer", value: shown.issuerName)
            // The whole subject DN, which contains the name and every identifier above. Masking
            // the parts and leaving the string they came from in the clear would be a mask with
            // a hole in it.
            DetailRow(label: "Subject", value: shown.subjectName, sensitive: true, isHidden: isHidden)
            DetailRow(label: "Format", value: key.format, copies: false)
            // The file name of an Uzbek key file is the identifier with an extension on it, and
            // the path contains the file name, so both are masked.
            DetailRow(label: "File name", value: key.name, sensitive: true, isHidden: isHidden)
            DetailRow(label: "Full path", value: key.fullPath, sensitive: true, isHidden: isHidden)
            if shown.isLocked {
                Button("Read Certificate…") { activeSheet = .unlock(key) }
                    .buttonStyle(.plate)
                    .padding(.top, 12)
            }
        }
    }
}

/// Asks for one password and runs `perform` with it — shared by Convert and Export QR-key, which
/// (unlike Change Password) both only ever need the file's existing password.
///
/// `title` and `confirmTitle` are `LocalizedStringKey`, not `String`: a plain `String` field fed
/// into `Text`/`Button` renders verbatim, in whatever language the literal at the call site
/// happened to be written in, never looked up in the string catalogue — `subject` stays `String`
/// deliberately, since it is `key.name`, the core's own data, not chrome text.
private struct PasswordPromptSheet: View {
    let title: LocalizedStringKey
    let subject: String
    let confirmTitle: LocalizedStringKey
    let perform: (String) async throws -> Void
    let onDone: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var password = ""
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var refusals = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(subject)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)

            PasswordField(title: "Password", text: $password, focusesWithWindow: true, refusals: refusals)

            if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(Theme.danger)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .buttonStyle(.plate)
                    .keyboardShortcut(.cancelAction)
                Button(action: submit) { BusyLabel(title: confirmTitle, isBusy: isWorking) }
                    .buttonStyle(.primaryPlate)
                    .keyboardShortcut(.defaultAction)
                    .disabled(password.isEmpty || isWorking)
            }
        }
        .padding(20)
        .frame(width: 360)
        .background(Theme.canvas)
        .disabled(isWorking)
    }

    private func submit() {
        errorMessage = nil
        isWorking = true
        Task {
            do {
                try await perform(password)
                isWorking = false
                dismiss()
                onDone()
            } catch let error as EngineError {
                isWorking = false
                errorMessage = error.userMessage(locale: locale)
                refusals += 1
            } catch {
                isWorking = false
                errorMessage = error.localizedDescription
                refusals += 1
            }
        }
    }
}

private struct ChangePasswordSheet: View {
    let key: KeyEntry
    var coreEngine: CoreEngine
    let onDone: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var oldPassword = ""
    @State private var newPassword = ""
    @State private var confirmPassword = ""
    @State private var showsNewPasswords = false
    @State private var isWorking = false
    @State private var errorMessage: String?
    @State private var refusals = 0

    private var canSubmit: Bool {
        !oldPassword.isEmpty && !newPassword.isEmpty && newPassword == confirmPassword
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Change Password").font(.system(size: 15, weight: .semibold))
            Text(key.name)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            PasswordField(title: "Current password", text: $oldPassword, focusesWithWindow: true, refusals: refusals)
            VStack(spacing: 8) {
                PasswordField(title: "New password", text: $newPassword, sharedReveal: $showsNewPasswords)
                PasswordField(title: "Confirm new password", text: $confirmPassword, sharedReveal: $showsNewPasswords)
            }

            if !confirmPassword.isEmpty, newPassword != confirmPassword {
                Text("Passwords do not match")
                    .font(.callout)
                    .foregroundStyle(Theme.danger)
            } else if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(Theme.danger)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .buttonStyle(.plate)
                    .keyboardShortcut(.cancelAction)
                Button(action: submit) { BusyLabel(title: "Change", isBusy: isWorking) }
                    .buttonStyle(.primaryPlate)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSubmit || isWorking)
            }
        }
        .padding(20)
        .frame(width: 360)
        .background(Theme.canvas)
        .disabled(isWorking)
    }

    private func submit() {
        errorMessage = nil
        isWorking = true
        Task {
            do {
                try await coreEngine.changePassword(path: key.fullPath, old: oldPassword, new: newPassword)
                // A PFX password is per FILE, not per alias, so every alias of this path is now
                // wrong — forget them all, not just the one the row happened to be showing.
                for entry in coreEngine.keys where entry.fullPath == key.fullPath {
                    SavedPasswordStore.forget(path: entry.fullPath, alias: entry.alias)
                }
                isWorking = false
                dismiss()
                onDone()
            } catch let error as EngineError {
                isWorking = false
                errorMessage = error.userMessage(locale: locale)
                refusals += 1
            } catch {
                isWorking = false
                errorMessage = error.localizedDescription
                refusals += 1
            }
        }
    }
}

/// The list of folders `MacPlatform.volumesRoots()` searches, beyond the fixed `/Volumes`: add
/// or remove one and this both writes `UserSettings.extraKeyFolders` and rescans, so the list on
/// screen and what the core just searched never disagree.
private struct FoldersPopover: View {
    @Binding var extraFolders: [String]
    let onChange: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Key Search Folders").font(.system(size: 13, weight: .semibold))

            Label("/Volumes", systemImage: "externaldrive")
                .font(.callout)
                .foregroundStyle(.secondary)

            if extraFolders.isEmpty {
                Text("No extra folders added.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(extraFolders, id: \.self) { folder in
                    HStack {
                        Text(folder)
                            .font(.callout)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 8)
                        Button {
                            remove(folder)
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }

            Divider()

            Button("Add Folder…", action: addFolder).buttonStyle(.plate)
        }
        .padding(14)
        .frame(width: 320)
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.begin { response in
            guard response == .OK else { return }
            var updated = extraFolders
            for url in panel.urls where !updated.contains(url.path) {
                updated.append(url.path)
            }
            extraFolders = updated
            UserSettings.extraKeyFolders = updated
            onChange()
        }
    }

    private func remove(_ folder: String) {
        extraFolders.removeAll { $0 == folder }
        UserSettings.extraKeyFolders = extraFolders
        onChange()
    }
}

/// Key file, subject, national identifier, organisation, validity, and disk — the design spec's
/// own list for this screen — plus change password, convert, export QR-key, reveal in Finder,
/// add or remove a search folder, and rescan.
struct KeysView: View {
    enum ActiveSheet: Identifiable {
        case changePassword(KeyEntry)
        case convert(KeyEntry)
        case exportQrKey(KeyEntry)
        case unlock(KeyEntry)

        var id: String {
            switch self {
            case let .changePassword(key): "change-\(key.fullPath)"
            case let .convert(key): "convert-\(key.fullPath)"
            case let .exportQrKey(key): "export-\(key.fullPath)"
            case let .unlock(key): "unlock-\(key.fullPath)-\(key.alias)"
            }
        }
    }

    var coreEngine: CoreEngine

    @Environment(\.locale) private var locale
    @AppStorage(UserSettings.maskSensitiveDataKey) private var maskSensitiveData = false
    /// Keys the person has chosen to show while masking is on, by file path. In memory only:
    /// a reveal is meant to last as long as you are looking at it, not to quietly undo the
    /// setting for good.
    @State private var revealedKeys: Set<String> = []
    @State private var activeSheet: ActiveSheet?
    /// Bumped after a successful password change, which deletes the saved password for every
    /// alias of the file without altering the path or alias `KeyDetailPanel`'s `.task(id:)` keys
    /// on. Passed down so that task re-runs: without it, the inspector would keep claiming a
    /// password is saved after the app itself has just forgotten it.
    @State private var savedPasswordRefresh = 0
    @State private var extraFolders = UserSettings.extraKeyFolders
    @State private var showingFolders = false
    @State private var selectedKeyPath: String?
    @State private var exportedQrData: Data?
    @State private var search = ""
    @FocusState private var isListFocused: Bool
    @State private var isDropTargeted = false
    @State private var addMessage: String?
    @State private var keyToRemove: KeyEntry?

    /// The selected key, else the first — resolved from `coreEngine` on every read rather than
    /// held as a copy, so a rescan that changes a key's details updates the panel with it.
    private var selectedKey: KeyEntry? {
        coreEngine.keys.first { $0.fullPath == selectedKeyPath } ?? visibleCards.first?.key
    }

    var body: some View {
        Group {
            if coreEngine.keys.isEmpty {
                VStack(spacing: 8) {
                    EmptyNote(title: "Add your first key", detail: "Keys on a connected USB stick appear here by themselves.")
                    KeyDropArea(coreEngine: coreEngine).frame(maxWidth: 440)
                }
                .padding(24)
            } else {
                HStack(spacing: 0) {
                    list
                        .frame(width: 280)
                        .background(Theme.sunken)
                    Rectangle().fill(Theme.hairline).frame(width: 1)
                    if let selectedKey {
                        KeyDetailPanel(
                            key: selectedKey,
                            coreEngine: coreEngine,
                            activeSheet: $activeSheet,
                            isHidden: isHidden(selectedKey),
                            onToggleReveal: { toggleReveal(selectedKey) },
                            maskingEnabled: maskSensitiveData,
                            savedPasswordRefresh: savedPasswordRefresh,
                            onRemove: { keyToRemove = selectedKey }
                        )
                    } else {
                        Spacer()
                    }
                }
                .dropDestination(for: URL.self) { urls, _ in
                    add(urls)
                    return true
                } isTargeted: { isDropTargeted = $0 }
                .overlay {
                    if isDropTargeted {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(.primary.opacity(0.5), lineWidth: 1.5)
                            .padding(6)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .alert(
            "Could not add the key",
            isPresented: Binding(get: { addMessage != nil }, set: { if !$0 { addMessage = nil } }),
            presenting: addMessage
        ) { _ in
            Button("OK") {}
        } message: { Text(verbatim: $0) }
        .confirmationDialog(
            "Move this key to the Trash?",
            isPresented: Binding(get: { keyToRemove != nil }, set: { if !$0 { keyToRemove = nil } }),
            presenting: keyToRemove
        ) { key in
            Button("Move to Trash", role: .destructive) { remove(key) }
        } message: { _ in
            Text("If this is your only copy, you will not be able to sign once the Trash is emptied.")
        }
        .onAppear {
            adoptPendingSelection()
            adoptPendingMessage()
        }
        .onChange(of: coreEngine.pendingKeyMessage) { _, _ in adoptPendingMessage() }
        .onChange(of: coreEngine.pendingKeySelection) { _, _ in adoptPendingSelection() }
        .sheet(item: $activeSheet) { sheet in
            // `Group { switch ... }.environment(...)`, not the environment modifier on each
            // case: a sheet is its own attached window — running the app and reading each of
            // these three sheets in each language (task 6's own verification requirement) showed
            // none of them inherit `\.locale` from `KeysView` the way an ordinary child view
            // would, so it needs restating here, once, for the sheet as a whole.
            Group {
                switch sheet {
                case let .changePassword(key):
                    ChangePasswordSheet(
                        key: key,
                        coreEngine: coreEngine,
                        onDone: { savedPasswordRefresh += 1 }
                    )
                case let .convert(key):
                    PasswordPromptSheet(
                        title: isPfx(key) ? "Convert to YKS" : "Convert to PFX",
                        subject: key.name,
                        confirmTitle: "Convert",
                        perform: { password in
                            if isPfx(key) {
                                try await coreEngine.convertPfxToYks(path: key.fullPath, password: password)
                            } else {
                                try await coreEngine.convertYksToPfx(path: key.fullPath, password: password)
                            }
                        },
                        onDone: { Task { await coreEngine.refreshKeys() } }
                    )
                case let .exportQrKey(key):
                    PasswordPromptSheet(
                        title: "Export QR-key",
                        subject: key.name,
                        confirmTitle: "Export",
                        perform: { password in
                            exportedQrData = try await coreEngine.exportQrKey(path: key.fullPath, password: password)
                        },
                        onDone: { presentSavePanel(for: key) }
                    )
                case let .unlock(key):
                    PasswordPromptSheet(
                        title: "Unlock Key",
                        subject: key.name,
                        confirmTitle: "Unlock",
                        perform: { password in
                            try await coreEngine.unlockKey(key, password: password)
                        },
                        onDone: {}
                    )
                }
            }
            .environment(\.locale, locale)
        }
    }

    /// Whether this key's name and identifiers are dots right now: masking is on and nobody has
    /// asked for this particular one back.
    private func isHidden(_ key: KeyEntry) -> Bool {
        maskSensitiveData && !revealedKeys.contains(key.fullPath)
    }

    /// Reveals one key, or hides it again. Switching masking off entirely is Settings' job; this
    /// is only ever about the row in front of you.
    private func toggleReveal(_ key: KeyEntry) {
        if revealedKeys.contains(key.fullPath) {
            revealedKeys.remove(key.fullPath)
        } else {
            revealedKeys.insert(key.fullPath)
        }
    }

    /// The core already decided this from the file's extension (`KeyEntry.format`), so this asks
    /// it rather than deciding again from the path and risking the two disagreeing.
    private func isPfx(_ key: KeyEntry) -> Bool {
        key.format == "PFX"
    }

    /// Past this many, a list needs a way to find one.
    private static let searchThreshold = 7

    private var visibleCards: [KeyCardModel] {
        let cards = coreEngine.keys.count > Self.searchThreshold ? coreEngine.cards.filter(matchesSearch) : coreEngine.cards
        return cards.map { coreEngine.card(for: $0.key, isHidden: isHidden($0.key)) }
    }

    private func matchesSearch(_ card: KeyCardModel) -> Bool {
        guard !search.isEmpty else { return true }
        let identity = card.presentation.identity
        return [card.title, card.owner ?? "", identity.commonName, identity.organisation, identity.pinfl, identity.tinOrganisation, identity.tinIndividual]
            .contains { $0.localizedCaseInsensitiveContains(search) }
    }

    private var list: some View {
        VStack(spacing: 0) {
            if coreEngine.keys.count > Self.searchThreshold {
                TextField("Name, company or number", text: $search)
                    .inputWell()
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(visibleCards) { card in row(card).id(card.key.fullPath) }
                        if visibleCards.isEmpty {
                            Text("Nothing found")
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                                .padding(.top, 24)
                        }
                    }
                    .padding(10)
                }
                .focusable()
                .focusEffectDisabled()
                .focused($isListFocused)
                .onKeyPress(.downArrow) { moveSelection(by: 1, proxy) }
                .onKeyPress(.upArrow) { moveSelection(by: -1, proxy) }
                .onAppear {
                    // After the window has cleared its first responder; see `TallTitlebar`.
                    DispatchQueue.main.async { DispatchQueue.main.async { isListFocused = true } }
                }
            }
            Hairline()
            HStack(spacing: 8) {
                Button("Add Key…") { Task { add(await KeyPicker.pick()) } }
                    .keyboardShortcut("n")
                Spacer()
                Menu {
                    Button("Rescan") { Task { await coreEngine.rescanKeys() } }
                    Button("Folders") { showingFolders = true }
                } label: {
                    Image(systemName: "ellipsis").accessibilityLabel("More")
                }
                .menuIndicator(.hidden)
                .menuStyle(.button)
                .fixedSize()
                .popover(isPresented: $showingFolders) {
                    FoldersPopover(extraFolders: $extraFolders) {
                        Task { await coreEngine.rescanKeys() }
                    }
                    // A popover is its own window and does not inherit `\.locale`.
                    .environment(\.locale, locale)
                }
            }
            .buttonStyle(.plate)
            .padding(10)
        }
    }

    private func moveSelection(by offset: Int, _ proxy: ScrollViewProxy) -> KeyPress.Result {
        let paths = visibleCards.map(\.key.fullPath)
        guard let current = paths.firstIndex(where: { $0 == selectedKey?.fullPath }),
              paths.indices.contains(current + offset) else { return .handled }
        selectedKeyPath = paths[current + offset]
        proxy.scrollTo(paths[current + offset])
        return .handled
    }

    private func row(_ card: KeyCardModel) -> some View {
        let isSelected = selectedKey?.fullPath == card.key.fullPath
        return Button { selectedKeyPath = card.key.fullPath; isListFocused = true } label: { KeyRow(card: card) }
            .buttonStyle(RowButtonStyle(isSelected: isSelected))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .contextMenu {
                KeyActions(
                    key: card.key,
                    isLocked: card.presentation.isLocked,
                    activeSheet: $activeSheet,
                    onRemove: { keyToRemove = card.key }
                )
            }
    }

    private func add(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task { addMessage = await coreEngine.addKeys(urls).message(locale: locale) }
    }

    private func remove(_ key: KeyEntry) {
        Task {
            do {
                try await coreEngine.removeKey(key)
                selectedKeyPath = nil
            } catch {
                addMessage = error.localizedDescription
            }
        }
    }

    private func adoptPendingMessage() {
        guard let pending = coreEngine.pendingKeyMessage else { return }
        addMessage = pending
        coreEngine.pendingKeyMessage = nil
    }

    private func adoptPendingSelection() {
        guard let pending = coreEngine.pendingKeySelection else { return }
        selectedKeyPath = pending
        coreEngine.pendingKeySelection = nil
    }

    private func presentSavePanel(for key: KeyEntry) {
        guard let data = exportedQrData else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(key.name).qrkey"
        panel.begin { response in
            defer { exportedQrData = nil }
            guard response == .OK, let url = panel.url else { return }
            try? data.write(to: url)
        }
    }
}
