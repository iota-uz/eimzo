import CryptoKit
import Foundation
@preconcurrency import LocalAuthentication
import Security
import os

/// Passwords a person chose to save behind Touch ID, in the login Keychain.
///
/// This does not make signing passwordless, and cannot: a PKCS#12 file's password *is* the key
/// that decrypts it, so there is nothing to replace it with. What this replaces is the typing.
/// The request panel still appears, still names the site that asked, still counts down — only the
/// `SecureField` is swapped for a fingerprint.
///
/// Three deliberate choices, each of which would be a security regression if changed:
///
/// * `.biometryCurrentSet`, not `.biometryAny`: the intent is that adding a fingerprint to the
///   Mac invalidates every item stored here, since someone who can enrol a finger could
///   otherwise grant themselves every saved signing password. Whether this storage domain
///   actually honours it is unverified — see the note on `service` below.
/// * `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` states the intent that this secret is
///   device-bound. Be precise about what actually delivers it today: this app does not pass
///   `kSecUseDataProtectionKeychain`, so items live in the file-based login keychain, where
///   `kSecAttrAccessible*` is inert. What genuinely keeps the secret off iCloud is
///   `kSecAttrSynchronizable` being unset, which defaults to false, plus that keychain not
///   participating in iCloud Keychain at all. The attribute is kept so the policy is already
///   correct on the day this app can opt into the data protection keychain — which needs a
///   keychain-access-group entitlement, an embedded provisioning profile and a real Team ID.
/// * `.deviceOwnerAuthenticationWithBiometrics`, never `.deviceOwnerAuthentication`: no passcode
///   fallback. The fallback is typing the real password, which is strictly stronger than letting a
///   laptop login password stand in for a signing key's own.
enum SavedPasswordStore {
    /// UNVERIFIED on this storage domain, and deliberately recorded rather than assumed: whether
    /// `.biometryCurrentSet` is honoured here (a new fingerprint must invalidate every saved
    /// password) or silently degraded to `.biometryAny`, and whether the access control is bound to
    /// this Mac's Secure Enclave. Both are guaranteed in the data protection keychain; neither is
    /// established in the file-based one. Until a hardware test settles it, no user-facing text may
    /// promise that the stored secret cannot be recovered on another Mac.
    ///
    /// One service for every saved password; the account distinguishes them.
    private static let service = "io.github.ganiyevuz.openimzo.saved-password"

    private static let logger = Logger(subsystem: "io.github.ganiyevuz.openimzo", category: "saved-password")

    /// The account a key's password is filed under: the SHA-256 of its path and alias, never
    /// those strings themselves.
    ///
    /// Hashed because Keychain Access shows account names in plain sight, and an Uzbek key
    /// file's name is the owner's national identifier with an extension on it — the very thing
    /// `maskSensitiveData` exists to keep off a shared screen. The hash identifies the key to
    /// this app and to nobody reading over a shoulder.
    ///
    /// `\0` between the two because it cannot occur in either: without a separator that can't
    /// appear in the parts, `/a/b` + `c` and `/a` + `bc` would hash identically.
    private static func account(path: String, alias: String) -> String {
        let joined = Data("\(path)\u{0}\(alias)".utf8)
        return SHA256.hash(data: joined).map { String(format: "%02x", $0) }.joined()
    }

    /// Whether this Mac has biometry the person has actually enrolled. False on a Mac with no
    /// Touch ID sensor, and false on one whose owner has never recorded a fingerprint — the
    /// Settings toggle reads this to disable itself rather than offering something that can only
    /// fail at the moment it is needed.
    static func isBiometryAvailable() -> Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }

    /// Whether a password is on file for this key — **without** prompting for a fingerprint.
    ///
    /// `kSecUseAuthenticationUISkip` is what makes that possible: it asks the Keychain to fail
    /// rather than present UI. `errSecInteractionNotAllowed` is therefore a *success* answer to
    /// the question being asked here — it means "this item exists and would need authentication",
    /// which is exactly what a caller deciding whether to *offer* Touch ID wants to know.
    /// Treating it as "no" would hide the button on every key that actually has a saved password.
    static func hasSavedPassword(path: String, alias: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(path: path, alias: alias),
            kSecReturnData as String: false,
            kSecUseAuthenticationUI as String: kSecUseAuthenticationUISkip,
        ]
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        return status == errSecSuccess || status == errSecInteractionNotAllowed
    }

    /// Files `password` under this key, replacing any earlier one. Returns whether it stuck —
    /// callers show nothing on failure rather than claiming a password was saved that wasn't.
    static func save(password: String, path: String, alias: String) async -> Bool {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: saveSync(password: password, path: path, alias: alias))
            }
        }
    }

    private static func saveSync(password: String, path: String, alias: String) -> Bool {
        var accessError: Unmanaged<CFError>?
        guard let access = SecAccessControlCreateWithFlags(
            nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            .biometryCurrentSet,
            &accessError
        ) else {
            logger.error("could not build the access control for a saved password")
            return false
        }

        // Delete first rather than SecItemUpdate: an item's access control is set at creation,
        // so updating one stored under an older policy would silently keep that older policy.
        forget(path: path, alias: alias)

        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(path: path, alias: alias),
            kSecValueData as String: Data(password.utf8),
            kSecAttrAccessControl as String: access,
        ]
        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status != errSecSuccess {
            logger.error("could not save a password: OSStatus \(status, privacy: .public)")
            return false
        }
        return true
    }

    /// Asks for a fingerprint and, on success, returns the saved password. `nil` for every other
    /// outcome — cancelled, no finger recognised, nothing on file, biometry unavailable — because
    /// the caller does the same thing in all of them: leave the password field for the person to
    /// type in.
    ///
    /// Two steps rather than one: `LAContext.evaluatePolicy` presents the prompt with a reason
    /// this app controls and translates, then the already-authenticated context is handed to the
    /// Keychain. Doing it in one step would mean `kSecUseOperationPrompt`, which is deprecated
    /// and takes a string this app cannot localize through its own catalogue.
    static func load(path: String, alias: String, reason: String) async -> String? {
        let context = LAContext()
        // Empty, not nil: this is what removes the "Enter Password" fallback button from the
        // system prompt. With a fallback, macOS would accept the login password in place of a
        // fingerprint — see this type's own doc comment for why that is not acceptable here.
        context.localizedFallbackTitle = ""

        do {
            let approved = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: reason
            )
            guard approved else { return nil }
        } catch {
            // Includes the ordinary cancel, which is not an error worth logging as one.
            return nil
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let query: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: service,
                    kSecAttrAccount as String: account(path: path, alias: alias),
                    kSecReturnData as String: true,
                    kSecUseAuthenticationContext as String: context,
                ]
                var item: CFTypeRef?
                let status = SecItemCopyMatching(query as CFDictionary, &item)
                guard status == errSecSuccess, let data = item as? Data else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: String(data: data, encoding: .utf8))
            }
        }
    }

    /// Removes this key's saved password. Silent when there was none — callers use it that way,
    /// including `saveSync` above, which calls it unconditionally before storing.
    static func forget(path: String, alias: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account(path: path, alias: alias),
        ]
        SecItemDelete(query as CFDictionary)
    }

    /// Removes every password this app has saved, for the Settings button of the same name.
    /// Scoped by `kSecAttrService`, so it can only ever delete this app's own items.
    static func forgetAll() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
