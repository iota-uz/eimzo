import LocalAuthentication
import SwiftUI

/// Asks for the password that opens a key. The most common of the five requests, and the one
/// the design spec's own dialog semantics (retry loop, 60 s auto-cancel) describe in the most
/// detail.
///
/// The password lives only in `password`, this view's own `@State`, for exactly as long as the
/// panel is on screen: it is handed to `onSubmit` and never copied anywhere else, never logged,
/// and is dropped along with this view the moment `MacUiDelegate` releases the panel that owns
/// it.
struct PasswordPanelView: View {
    let request: PasswordRequest
    /// `nil` when the request is not about a key in the list, such as choosing a new password.
    let card: KeyCardModel?
    let deadline: Date
    let offer: SavedPasswordStore.Offer
    let touchID: LAContext
    let onSubmit: (PasswordAnswer) -> Void
    let onCancel: () -> Void

    @State private var password = ""
    @State private var remember = false
    @State private var isAuthenticating = false
    @State private var hasAskedForFinger = false
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            RequestPanelHeader(subtitle: "Request from website", origin: request.origin, deadline: deadline)

            if let card {
                KeyCard(card: card, size: .prompt)
            } else {
                Text(request.subject)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }

            VStack(alignment: .leading, spacing: 10) {
                PasswordField(
                    title: "Key password", text: $password, focusesWithWindow: true,
                    refusals: request.error == nil ? 0 : 1, onSubmit: submit
                )

                // `request.error` is treated as a boolean, not displayed — per task 6's
                // controller addendum, this is the one core-sourced string that reaches a
                // panel (`crates/openimzo-rpc/src/plugins/keystore.rs`'s
                // `key.password.is.incorrect.or.key.file.is.corrupted`, in whichever of the
                // core's own two languages it's currently running in). `error != nil` means only
                // "the previous attempt was rejected"; the message shown is this app's own,
                // translated the same way as everything else in this panel, not the core's.
                if request.error != nil {
                    Text("The password was incorrect, or the key file is corrupted.")
                        .foregroundStyle(Theme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if offer == .use {
                    Button(action: unlockWithTouchID) { Label("Use Touch ID", systemImage: "touchid") }
                        .buttonStyle(.plate)
                        .disabled(isAuthenticating)
                }

                if request.allowRemember {
                    Toggle("Remember for 6 hours", isOn: $remember)
                        .toggleStyle(PlateToggleStyle())
                }
                if offer == .save {
                    Label("Next time, a fingerprint is enough", systemImage: "touchid")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 8) {
                Button(role: .cancel) { onCancel() } label: { KeyHintLabel(title: "Cancel", hint: "esc") }
                    .buttonStyle(.largePlate)
                    .keyboardShortcut(.cancelAction)
                Button(action: submit) { KeyHintLabel(title: "Confirm", hint: "⏎") }
                    .buttonStyle(.largePrimaryPlate)
                    .keyboardShortcut(.defaultAction)
                    // Matches the original: an empty password does nothing rather than being
                    // treated as an answer, so there is nothing to submit yet.
                    .disabled(password.isEmpty)
            }
        }
        .requestPanel()
        .background(WindowKeyObserver {
            // Once: the system's prompt gives the keyboard back when it closes, and a person who
            // dismissed it wants to type.
            guard offer == .use, request.error == nil, !hasAskedForFinger else { return }
            hasAskedForFinger = true
            unlockWithTouchID()
        })
    }

    private func submit() {
        guard !password.isEmpty else { return }
        if offer == .save, let key = request.key {
            _ = SavedPasswordStore.save(password: password, path: key.path, alias: key.alias)
        }
        onSubmit(PasswordAnswer(password: password, remember: remember))
    }

    /// A fingerprint in place of typing. It is an answer to this request and no other: the panel
    /// has named the site, and the system's prompt names it again.
    private func unlockWithTouchID() {
        guard let key = request.key, !isAuthenticating else { return }
        isAuthenticating = true
        Task {
            let reason = locale.localizedAppString("use your key on %@", request.origin)
            let saved = await SavedPasswordStore.load(path: key.path, alias: key.alias, reason: reason, context: touchID)
            isAuthenticating = false
            if let saved { onSubmit(PasswordAnswer(password: saved, remember: remember)) }
        }
    }
}
