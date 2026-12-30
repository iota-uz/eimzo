<p align="center"><img src="brand/logo.png" alt="" width="128"></p>
<h1 align="center">IOTA E-IMZO</h1>
<p align="center">
  A native macOS client for Uzbekistan's e-signature keys, by <a href="https://iota.uz">IOTA</a>.<br>
  Compatible with every website that works with E-IMZO.
</p>

---

It listens on the same local ports as the original Java client, speaks the same protocol, and
signs with the same `.pfx` keys. No Java required.

> IOTA E-IMZO is not affiliated with, endorsed by, or supported by the operators of E-IMZO or any
> government agency.

## Install

1. Download [**iota.uz/eimzo**](https://iota.uz/eimzo) and drag the app onto Applications.
2. Launch it and press the setup button. It adds the app's local certificate to your login
   keychain, so that websites can reach it over `wss://127.0.0.1:64443`.
3. Drop your `.pfx` key onto the window.

Requires macOS 14 or later, Apple Silicon or Intel.

## What it does

- **Keys**: owner, organisation, PINFL or TIN and expiry at a glance, with a reminder before a key
  runs out.
- **Touch ID**: type a key's password once and sign with a fingerprint afterwards. The password is
  encrypted by a key that never leaves the Secure Enclave. It can be switched off in Settings.
- **Sites**: every website allowed to ask for signatures, and a button to take that back.
- **History**: what was signed, when, and for which site.
- **Privacy**: names and identifiers can be hidden while you share your screen.
- **Updates**: a new version is downloaded in the background, checked against our signature and
  installed with one click.
- Russian, Uzbek and English.

## For site developers: nothing changes

Every function name, argument, status code and reason string matches the original, and
`e-imzo.js` is the same file served at the same address. **A site that already works with
E-IMZO works with IOTA E-IMZO without a single line of code changing.** What changes is the app
on the person's computer, not your integration.

The one difference is the wording of some human-readable messages. Response codes are
unchanged, so checks on your side keep working. The API reference the original serves is
served here too, at `http://127.0.0.1:64646/apidoc.html` while the app is running.

## What works

- The local protocol every E-IMZO-integrated site depends on: the WebSocket RPC surface and
  static HTTP pages on `127.0.0.1`, request and response shapes, status codes and reason text
  matching the original.
- File-backed keys: PKCS#12 (`.pfx`) and the YTKS-2 container, with the same key discovery
  rules the original uses across mounted volumes and user-added folders.
- GOST R 34.10-2001 signing and verification on the CryptoPro A/B/C curves under the Uzbek
  OIDs, and GOST R 34.11-94 hashing, with constant-time scalar multiplication on the signing
  path.
- PKCS#7/CMS signing, PKCS#10 certificate requests, X.509 handling, and the `apikey`
  origin-verification flow sites use to authorise themselves.
- A native menu-bar app in place of the original's Java tray app: a management window,
  password and permission dialogs, and settings.

## What does not work yet

**Hardware tokens — ID-card, BAIK, UZGUARD — are not implemented.** The RPC functions for
them exist and answer the same way the original does when no reader or driver is present, so
a site that merely checks for their availability will not break. But there is currently no
way to actually sign with a hardware token, so if that is how you sign, keep the original
installed. This is planned, not abandoned.

Windows and Linux are not implemented. The Rust core has no macOS-specific dependencies and
every machine-specific fact already goes through one small platform interface, so the core is
close to portable; the shell is not.

## What will never come back

The original bundles an L3VPN client, a gateway mode for relaying signing requests over a
network, and a remote ID-card emulator with its own binary protocol. None of these are part
of IOTA E-IMZO and none are planned. They are deliberately dropped, not merely delayed. Legacy
alg-1 (1024-bit) key generation and signing is dropped the same way; parsing certificates that
already carry an alg-1 signature is kept, for display only.

## Building

Rust comes from `rustup` (the version is pinned in `rust-toolchain.toml`), plus Xcode.

```sh
git clone https://github.com/iota-uz/eimzo
cd eimzo
open macos/Eimzo.xcodeproj        # build the Eimzo scheme
```

The build compiles the Rust core and generates its Swift bindings on its own.

### Releasing

```sh
SIGN_IDENTITY="Developer ID Application: … (TEAMID)" NOTARY_PROFILE=eimzo scripts/build-release.sh
```

This runs the tests, builds for both architectures, signs, has Apple notarize the image, and leaves
it in `dist/IOTA-E-IMZO.dmg`. `NOTARY_PROFILE` is saved once with
`xcrun notarytool store-credentials`. Without the two variables the image is for this Mac only.

Before that, raise `CFBundleVersion` in `macos/Eimzo/Info.plist`, describe the version in
`CHANGELOG.md`, commit and push. Then

```sh
scripts/publish-release.sh
```

makes it the newest GitHub release. `iota.uz/eimzo` redirects there, so installed copies offer the
update within a day.

`scripts/make-brand.sh` redraws the icon, the logo and the installer background.

## Licence and origin

GPL-3.0-or-later, see [`LICENSE`](LICENSE). Whoever receives the app is entitled to its source under
the same licence.

IOTA E-IMZO is a modified version of the open-source project OpenImzo by Jakhongir Ganiev; what was
changed is in [`NOTICE.md`](NOTICE.md). Dependencies' licences are listed in
[`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md).
