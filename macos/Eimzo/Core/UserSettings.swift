import Foundation

/// The one setting this app keeps entirely to itself, outside the core's own `Settings` record.
///
/// `extraKeyFolders` backs `MacPlatform.volumesRoots()`: folders beyond `/Volumes` the person has
/// added for key discovery (managed from `KeysView`'s folder list). It stays in `UserDefaults`
/// rather than moving into `Engine.settings()`/`updateSettings()` because there is no matching
/// field there to move it to — `Settings` (`crates/eimzo-ffi/src/types.rs`) only carries `lang`,
/// `launchAtLogin`, `developerMode`, `rememberPasswords`, `askBeforeRandseed` and
/// `keepActivityLog`, none of which is this. The core never reads this array itself either: per
/// `build_discovery` (`crates/eimzo-ffi/src/engine.rs`), it calls `Platform.volumesRoots()` fresh
/// on every `listKeys`/`rescanKeys`, and `MacPlatform.volumesRoots()` reads straight from here —
/// so this is purely a macOS-shell, `Platform`-layer detail, exactly the kind of thing
/// `UserDefaults` is for, not a setting the core has any concept of. Defaults to empty, which
/// `volumesRoots()` turns into exactly `["/Volumes"]`.
enum UserSettings {
    private static let extraKeyFoldersKey = "extraKeyFolders"
    private static let appLanguageKey = "appLanguage"
    private static let hasCompletedFirstRunKey = "hasCompletedFirstRun"
    private static let automaticUpdateChecksKey = "automaticUpdateChecks"
    private static let lastUpdateCheckKey = "lastUpdateCheck"
    private static let skippedUpdateVersionKey = "skippedUpdateVersion"

    /// Whether names and identifiers are replaced with dots until revealed.
    ///
    /// `internal`, and the only preference here exposed as a key rather than a property: the two
    /// views that use it bind through `@AppStorage`, which is what makes a change in Settings
    /// redraw the Keys list immediately — a `static var` read would not, since nothing observes
    /// it. The name lives here anyway, with every other preference name, because a literal typed
    /// into two different views is how two spellings of one preference begin.
    static let maskSensitiveDataKey = "maskSensitiveData"

    /// A key's password is typed once and opened with a fingerprint afterwards. On unless switched
    /// off, on any Mac that has Touch ID.
    static let usesTouchIDKey = "usesTouchID"
    static var usesTouchID: Bool {
        UserDefaults.standard.object(forKey: usesTouchIDKey) as? Bool ?? true
    }

    static var extraKeyFolders: [String] {
        get {
            return UserDefaults.standard.stringArray(forKey: extraKeyFoldersKey) ?? []
        }
        set {
            UserDefaults.standard.set(newValue, forKey: extraKeyFoldersKey)
        }
    }

    /// Whether `FirstRunFlow` has already been shown once. Set the moment the flow is presented,
    /// not when it is completed — someone who closes the window partway through has still "had"
    /// first run; it is a one-time welcome, not a gate that gets re-shown until every step is
    /// acted on. Defaults to `false`, so a fresh install (no value written yet) always shows it.
    static var hasCompletedFirstRun: Bool {
        get { UserDefaults.standard.bool(forKey: hasCompletedFirstRunKey) }
        set { UserDefaults.standard.set(newValue, forKey: hasCompletedFirstRunKey) }
    }

    /// Set once the original's sites and search folder have been brought over, so the setup screen
    /// does not offer it again.
    static var hasImportedOriginalSettings: Bool {
        get { UserDefaults.standard.bool(forKey: "hasImportedOriginalSettings") }
        set { UserDefaults.standard.set(newValue, forKey: "hasImportedOriginalSettings") }
    }

    /// The app's own chrome language (`AppLanguage`). This is the authority on it: the core's
    /// `Settings.uiLang` mirrors it so the pages served on `127.0.0.1` can follow it, but that
    /// mirror is written from here, not read back — it has to be, because the chrome has a
    /// language before the engine exists to be asked. `CoreEngine.refreshSettings()` reconciles
    /// the two on launch. Defaults to Russian, matching the original's own default.
    static var appLanguage: AppLanguage {
        get {
            return UserDefaults.standard.string(forKey: appLanguageKey).flatMap(AppLanguage.init(rawValue:)) ?? .ru
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: appLanguageKey)
        }
    }

    /// Whether `UpdateChecker` may ask GitHub about new releases without being told to.
    ///
    /// Defaults to **on**, and `UserDefaults.bool(forKey:)` returns `false` for a key never
    /// written — so this reads the object first and only falls back to the default when there is
    /// genuinely nothing stored. Getting that wrong would silently switch update checking off for
    /// everyone who has never opened Settings.
    ///
    /// On by default because this is a signing client: a copy that quietly goes a year out of
    /// date is a security problem, not a preference. Off is one toggle away, and the Settings row
    /// says exactly what a check sends and where, so the choice is an informed one.
    static var automaticUpdateChecks: Bool {
        get { UserDefaults.standard.object(forKey: automaticUpdateChecksKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: automaticUpdateChecksKey) }
    }

    /// When the last check ran, successful or not — it is what rate-limits the automatic ones.
    static var lastUpdateCheck: Date? {
        get { UserDefaults.standard.object(forKey: lastUpdateCheckKey) as? Date }
        set { UserDefaults.standard.set(newValue, forKey: lastUpdateCheckKey) }
    }

    /// A release the person chose not to be reminded about. Stored as its version text rather
    /// than a flag, so the next release after it is announced normally.
    static var skippedUpdateVersion: String? {
        get { UserDefaults.standard.string(forKey: skippedUpdateVersionKey) }
        set { UserDefaults.standard.set(newValue, forKey: skippedUpdateVersionKey) }
    }
}
