import CryptoKit
import Foundation
@preconcurrency import LocalAuthentication
import os

/// Key passwords, typed once and opened with a fingerprint from then on.
///
/// A PKCS#12 file's password *is* the key that decrypts it, so it cannot be done away with, only
/// typed for the person. Each one is encrypted to a key made inside this Mac's Secure Enclave,
/// which will use that key only after a fingerprint and never lets it out. What lies on disk is
/// therefore ciphertext that no other Mac can open, and this one cannot open alone.
///
/// The Enclave directly, not the Keychain: macOS refuses an app without a Developer ID any
/// Keychain item protected by biometry (`errSecMissingEntitlement`), and that is how this app is
/// built today. Without that signature macOS also cannot tie a saved password to this app alone:
/// another program on the same Mac could ask for a fingerprint of its own. It still could not get
/// anything without one.
///
/// Biometry only, never the Mac's own password: someone who knows how to log in must not be able
/// to sign as its owner. The way around a missing finger is typing the key's password.
enum SavedPasswordStore {
    /// What a password prompt can do with Touch ID. Settled before the prompt opens, because its
    /// window is measured once.
    enum Offer { case unavailable, save, use }

    private struct Sealed: Codable {
        /// The Enclave's own wrapped form of its key. Only this Mac's Enclave can read it.
        let enclaveKey: Data
        let senderKey: Data
        let box: Data
    }

    private static let logger = Logger(subsystem: "uz.iota.openimzo", category: "saved-password")

    private static let directory = AppDirectories.appSupportDirectory()
        .appendingPathComponent("TouchID", isDirectory: true)

    /// The password handed to the core last, if it was read from here or saved here just then. If
    /// the core asks again, that password was wrong. A mistyped one says nothing about ours.
    @MainActor private static var unproven: String?

    /// Prompts in a row for one request. The core gives up after `lastAttempt`.
    @MainActor private static var attempt = 0
    private static let lastAttempt = 3

    /// The SHA-256 of the key's path and alias, never those strings themselves: an Uzbek key
    /// file's name is the owner's national identifier. `\0` cannot occur in either part, so no
    /// two pairs hash alike.
    private static func account(path: String, alias: String) -> String {
        SHA256.hash(data: Data("\(path)\u{0}\(alias)".utf8)).map { String(format: "%02x", $0) }.joined()
    }

    private static func fileURL(_ account: String) -> URL {
        directory.appendingPathComponent("\(account).json")
    }

    /// False without a sensor, without an enrolled finger, and while a keyboard that has the
    /// sensor is disconnected.
    static func isBiometryAvailable() -> Bool {
        SecureEnclave.isAvailable
            && LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }

    static func hasSavedPassword(path: String, alias: String) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(account(path: path, alias: alias)).path)
    }

    /// Called once per prompt, before it opens. `isRetry` means the previous answer was refused;
    /// if that answer was the saved password, it goes, or Touch ID would keep offering it.
    @MainActor
    static func offer(path: String, alias: String, isRetry: Bool) -> Offer {
        let account = account(path: path, alias: alias)
        if isRetry, unproven == account { forget(path: path, alias: alias) }
        unproven = nil
        attempt = isRetry ? attempt + 1 : 1
        guard UserSettings.usesTouchID, isBiometryAvailable() else { return .unavailable }
        if hasSavedPassword(path: path, alias: alias) { return .use }
        // A wrong password is always followed by another prompt, which cleans up as above. Nothing
        // follows a wrong last one, so that is not saved.
        return attempt < lastAttempt ? .save : .unavailable
    }

    /// Needs no fingerprint: anything may be locked in, only taking it out is guarded.
    @MainActor
    static func save(password: String, path: String, alias: String) -> Bool {
        let account = account(path: path, alias: alias)
        do {
            guard let access = SecAccessControlCreateWithFlags(
                nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, [.privateKeyUsage, .biometryAny], nil
            ) else { throw CocoaError(.featureUnsupported) }
            let enclaveKey = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: access)
            let sender = P256.KeyAgreement.PrivateKey()
            let key = symmetricKey(try sender.sharedSecretFromKeyAgreement(with: enclaveKey.publicKey), account)
            let box = try AES.GCM.seal(Data(password.utf8), using: key, authenticating: Data(account.utf8))
            let sealed = Sealed(
                enclaveKey: enclaveKey.dataRepresentation,
                senderKey: sender.publicKey.x963Representation,
                box: box.combined!
            )
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
            let url = fileURL(account)
            try JSONEncoder().encode(sealed).write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            unproven = account
            return true
        } catch {
            logger.error("could not save a password: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Asks for a fingerprint and returns the saved password, or `nil` for every other outcome:
    /// the caller then does the same thing in all of them, which is leave the field to be typed in.
    /// `context` is the caller's, so that it can take the system's prompt down with its own.
    @MainActor
    static func load(path: String, alias: String, reason: String, context: LAContext) async -> String? {
        // Empty, not nil: this removes the button that would accept the Mac's password instead.
        context.localizedFallbackTitle = ""
        let approved = try? await context.evaluatePolicy(
            .deviceOwnerAuthenticationWithBiometrics, localizedReason: reason
        )
        guard approved == true else { return nil }

        let account = account(path: path, alias: alias)
        let url = fileURL(account)
        let password = await Task.detached(priority: .userInitiated) { () -> String? in
            do {
                let sealed = try JSONDecoder().decode(Sealed.self, from: Data(contentsOf: url))
                let enclaveKey = try SecureEnclave.P256.KeyAgreement.PrivateKey(
                    dataRepresentation: sealed.enclaveKey, authenticationContext: context
                )
                let sender = try P256.KeyAgreement.PublicKey(x963Representation: sealed.senderKey)
                let key = symmetricKey(try enclaveKey.sharedSecretFromKeyAgreement(with: sender), account)
                let data = try AES.GCM.open(
                    AES.GCM.SealedBox(combined: sealed.box), using: key, authenticating: Data(account.utf8)
                )
                return String(data: data, encoding: .utf8)
            } catch {
                logger.error("could not read a saved password: \(error.localizedDescription, privacy: .public)")
                return nil
            }
        }.value
        // Approved and still unreadable will not get better: better to be asked to save it again.
        if password == nil { forget(path: path, alias: alias) } else { unproven = account }
        return password
    }

    /// Silent when there was none.
    static func forget(path: String, alias: String) {
        try? FileManager.default.removeItem(at: fileURL(account(path: path, alias: alias)))
    }

    static func forgetAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    private static func symmetricKey(_ secret: SharedSecret, _ account: String) -> SymmetricKey {
        secret.hkdfDerivedSymmetricKey(
            using: SHA256.self, salt: Data("openimzo.touchid.v1".utf8), sharedInfo: Data(account.utf8), outputByteCount: 32
        )
    }
}
