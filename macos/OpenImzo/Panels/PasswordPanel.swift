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
    let deadline: Date
    let onSubmit: (PasswordAnswer) -> Void
    let onCancel: () -> Void

    @State private var password = ""
    @State private var remember = false
    @FocusState private var passwordFocused: Bool
    @AppStorage(UserSettings.touchIDUnlockKey) private var touchIDUnlock = false
    @State private var saveForTouchID = false
    @State private var hasSaved = false
    @State private var isAuthenticating = false
    @State private var isSaving = false
    @Environment(\.locale) private var locale

    /// Touch ID is offered only for a prompt that opens a key file (`request.key`), only when the
    /// core says a saved password is acceptable for this call (`allowSaved` — false for
    /// `verify_password`, which by contract always asks), and only when the person switched it on
    /// and this Mac actually has enrolled biometry.
    ///
    /// Deliberately `allowSaved`, not `allowRemember`: the latter is also false whenever the
    /// six-hour in-memory cache is switched off, which would silently disable this feature for
    /// exactly the people who most want it.
    private var mayUseTouchID: Bool {
        touchIDUnlock && request.allowSaved && request.key != nil && SavedPasswordStore.isBiometryAvailable()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            RequestPanelHeader(
                symbolName: "lock.shield",
                subtitle: "Password requested by",
                origin: request.origin,
                deadline: deadline
            )

            VStack(alignment: .leading, spacing: 8) {
                Text(request.subject)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)

                SecureField("Password", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .focused($passwordFocused)
                    .privacySensitive()
                    .onSubmit(submit)

                // `request.error` is treated as a boolean, not displayed — per task 6's
                // controller addendum, this is the one core-sourced string that reaches a
                // panel (`crates/openimzo-rpc/src/plugins/keystore.rs`'s
                // `key.password.is.incorrect.or.key.file.is.corrupted`, in whichever of the
                // core's own two languages it's currently running in). `error != nil` means only
                // "the previous attempt was rejected"; the message shown is this app's own,
                // translated the same way as everything else in this panel, not the core's.
                if request.error != nil {
                    Label("The password was incorrect, or the key file is corrupted.", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.red)
                }

                if mayUseTouchID, hasSaved {
                    Button {
                        unlockWithTouchID()
                    } label: {
                        Label("Use Touch ID", systemImage: "touchid")
                    }
                    .disabled(isAuthenticating)
                }

                if request.allowRemember {
                    Toggle("Remember for 6 hours", isOn: $remember)
                        .toggleStyle(.checkbox)
                }
                // Offered only when there is nothing saved yet: with a password already on file,
                // the useful control is Touch ID above, not a second way to store the same thing.
                // `request.error == nil` restricts saving to a FIRST attempt, and that is what
                // makes the compensating `forget()` in `.task` above sufficient. The core retries
                // at most three times and shows no panel after the last failure
                // (`keystore.rs`'s `for _ in 0..3`, falling through to `PasswordEnterCanceled`),
                // so a password saved on the final attempt would have nothing left to clean it
                // up. Only attempt 1 can save, and any failure of attempt 1 is always followed by
                // another panel that deletes it.
                if mayUseTouchID, !hasSaved, request.error == nil {
                    Toggle("Save for Touch ID", isOn: $saveForTouchID)
                        .toggleStyle(.checkbox)
                }
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { onCancel() }
                    .keyboardShortcut(.cancelAction)
                Button("OK", action: submit)
                    .keyboardShortcut(.defaultAction)
                    // Matches the original: an empty password does nothing rather than being
                    // treated as an answer, so there is nothing to submit yet.
                    .disabled(password.isEmpty || isSaving)
            }
        }
        .padding(20)
        .frame(width: 380)
        // Set focus when the window actually becomes key, not on a timing guess — see
        // `WindowKeyObserver`. This exact bug (keystrokes not reaching the field) was found
        // twice already with the runloop-hop version this replaced.
        .background(WindowKeyObserver { passwordFocused = true })
        .task {
            // A retry means the previous attempt was rejected. If that password came from the
            // Keychain it is now known to be wrong, so it goes — otherwise Touch ID would keep
            // confidently offering a password that cannot open this file, and the person would
            // have no way to get past it but to turn the feature off.
            if touchIDUnlock, request.error != nil, let key = request.key {
                SavedPasswordStore.forget(path: key.path, alias: key.alias)
            }
            guard mayUseTouchID, let key = request.key else { return }
            hasSaved = SavedPasswordStore.hasSavedPassword(path: key.path, alias: key.alias)
        }
    }

    private func submit() {
        guard !password.isEmpty else { return }
        let answer = PasswordAnswer(password: password, remember: remember)
        guard saveForTouchID, let key = request.key else {
            onSubmit(answer)
            return
        }
        // Awaited before answering, not fire-and-forget: the compensating `forget()` in the next
        // panel's `.task` can only undo a save that has already landed. Answering first would
        // race a local Keychain write against the core's wrong-password round trip, and on the
        // losing side the bad password would survive the very cleanup meant to remove it.
        let password = password
        isSaving = true
        Task {
            _ = await SavedPasswordStore.save(password: password, path: key.path, alias: key.alias)
            isSaving = false
            onSubmit(answer)
        }
    }

    /// Fills the field from the Keychain after a fingerprint, then answers with it.
    ///
    /// Deliberately still an explicit answer rather than an automatic one: the panel has already
    /// named the site that asked, and a person pressing this button is consenting to this
    /// request, not to every future one. Nothing here bypasses the panel.
    private func unlockWithTouchID() {
        guard let key = request.key else { return }
        isAuthenticating = true
        Task {
            let reason = locale.localizedAppString("Unlock the password for this key")
            let saved = await SavedPasswordStore.load(path: key.path, alias: key.alias, reason: reason)
            isAuthenticating = false
            guard let saved else { return }
            onSubmit(PasswordAnswer(password: saved, remember: remember))
        }
    }
}
