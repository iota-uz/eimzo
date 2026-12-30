import Foundation

/// The product's own name, in one place, never translated. The other two copies are `PRODUCT_NAME`
/// in the Xcode project and `AppDirectories.folderName`, which names folders already on disk.
enum AppIdentity {
    static let productName = "IOTA E-IMZO"

    /// Where this app is published. Two literals rather than one address,
    /// because two different addresses are built from them — the page a person
    /// visits and the API `UpdateChecker` asks — and a project that moved with
    /// only one of them updated would either link nowhere or check the wrong
    /// repository for updates, silently.
    static let repositoryOwner = "iota-uz"
    static let repositoryName = "eimzo"

    /// `Optional` rather than force-unwrapped, and constructed from fixed
    /// literals this file owns rather than anything a person types or a server
    /// sends: `nil` could only ever mean this file itself was edited into an
    /// invalid address, which is a mistake to notice while editing, not a
    /// reason to crash a shipped app. Callers leave the row or the check out.
    static let repositoryURL = URL(string: "https://github.com/\(repositoryOwner)/\(repositoryName)")

    /// The newest published, non-draft, non-prerelease release. GitHub's own
    /// `/releases/latest` already excludes the other two, so nothing here has
    /// to filter them out and get that filter wrong.
    ///
    /// `nil`: the repository is private, so there is nothing an app without credentials could ask.
    /// Point it at a public address once releases have one; the checks and their section in
    /// Settings come back with it.
    static let latestReleaseEndpoint: URL? = nil

    /// What the repository looks like written down, for a link's own text.
    static let repositoryLabel = "github.com/\(repositoryOwner)/\(repositoryName)"
}
