# Changelog

Versions are dates, not semantic versions (`YYYY.MM.DD`). An installed app has no API to promise
stability for; the only question worth answering is how old the copy you are running is. Dates are
zero-padded so a string sort matches a date sort.

## 2026.12.30

### Changed

- **IOTA E-IMZO.** New name, icon, colours and bundle identifier (`uz.iota.eimzo`). See `NOTICE.md`.
- The whole interface was redrawn: keys, history, sites, settings, menu bar and request windows.
- **Touch ID works by default** on any Mac that has it. A password is typed once and opened with a
  fingerprint afterwards, from behind a Secure Enclave key instead of a keychain item.
- Rust dependencies updated: 17 of 18 known vulnerabilities are gone. The last one, in `rsa`, concerns
  decryption, which this app does not do with it.

### Added

- **Updates.** A new version is downloaded from iota.uz in the background, checked against our Apple
  signature and installed with one click.
- Adding keys by drag and drop, sorting, a history of signatures and expiry reminders.
- A button that shows the password being typed.
- `scripts/build-release.sh`, which signs and notarizes the disk image.

### Fixed

- Issuing a new key no longer replaces a file with the same name: the old one is kept as `name-2.pfx`.
- The local TLS certificate is one macOS accepts, and renews itself before it expires.

## 2026.09.15

### Added

- **Touch ID for saved passwords.** Off by default. Once switched on in Settings → Passwords, the
  password prompt offers to remember a key's password, and later prompts for that key can be
  answered with a fingerprint instead of typing it. The prompt still appears, still names the site
  that asked, and still needs a deliberate press — only the typing goes away.
- **Forget a saved password**, per key from the Keys tab, or all of them at once from Settings.
- Changing a key's password now forgets any password saved for that file, for every alias in it.

### Known limitation — the feature does not work in an unsigned build

macOS refuses to store an item behind a biometric access control unless the app carries a keychain
entitlement backed by a real Apple Team ID: `SecItemAdd` returns `-34018`
(`errSecMissingEntitlement`). This build is ad-hoc signed and has no Team ID, so **saving a password
silently fails and Touch ID is never offered**. Signing this app with an Apple Developer identity is
what turns the feature on; nothing in the code can substitute for it.

### Changed

- The core now tells the app which key file a password prompt belongs to, so a saved password can
  never be offered for a different key — including two different aliases inside one PFX.
- Whether a saved password may be offered is now decided independently of the six-hour in-memory
  password cache. Turning that cache off no longer disables Touch ID, which was backwards: someone
  who declines a plaintext cache in RAM is precisely who wants a hardware-gated one instead.
- Settings now states only what the code can actually guarantee about a saved password: that it is
  never sent anywhere and never syncs to iCloud. An earlier draft claimed it never leaves this Mac,
  which is not true of the file-based login keychain — Time Machine copies that file and Migration
  Assistant carries it to a new Mac.

### Not yet verified

Two properties of the storage cannot be settled by reading code and are recorded in the source as
unverified rather than asserted: whether macOS honours `.biometryCurrentSet` in this keychain domain
(so that enrolling a new fingerprint invalidates every saved password) and whether the access
control is bound to this Mac's Secure Enclave. Both need testing on real hardware with a signed
build.

## 2026.09.11

First public release. A native macOS client for Uzbekistan's national e-signature system,
compatible with E-IMZO.

- The full RPC surface websites use, over `ws://127.0.0.1:64646` and `wss://127.0.0.1:64443`. Every
  function, plugin name, argument and status code is identical to E-IMZO's, and `e-imzo.js` is the
  same file at the same address, so a site that already works needs no change at all.
- GOST R 34.11-94, GOST 28147-89 and GOST R 34.10-2001 on the CryptoPro curves, with constant-time
  scalar multiplication on the signing path.
- Menu bar app with Keys, Sites, Activity, Settings and About, and request panels for password,
  permission, new key, legacy algorithm and seeding.
- The Keys list reads each key's owner, national identifiers and validity straight from the file,
  without needing its password.
- A privacy switch that replaces every name and identifier on screen with dots, with an eye on each
  key to reveal just that one.
- Three interface languages — Russian, Uzbek and English. The two pages served on `127.0.0.1`
  follow whichever the menu bar is set to, including the API reference's own content.
- Update checking: a switch in Settings, a Check Now button, and a banner when a newer release
  exists. It never installs anything by itself.
- Reproducible builds: the published unsigned artifact can be rebuilt from source and compared by
  hash. See `docs/verifying-a-release.md`.
