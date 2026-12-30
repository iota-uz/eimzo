import Foundation

/// The product's own name, in one place, never translated. The other two copies are `PRODUCT_NAME`
/// in the Xcode project and `AppDirectories.folderName`, which names folders already on disk.
enum AppIdentity {
    static let productName = "IOTA E-IMZO"

    static let repositoryLabel = "github.com/iota-uz/eimzo"
    static let repositoryURL = URL(string: "https://\(repositoryLabel)")

    /// Where people download the app and where it looks for updates. iota.uz passes both on to the
    /// newest GitHub release, so publishing one is all it takes (`scripts/publish-release.sh`).
    static let updateManifestURL = updateSource.appendingPathComponent("latest.json")
    static let downloadURL = updateSource.appendingPathComponent("IOTA-E-IMZO.dmg")

    private static let updateSource: URL = {
        #if DEBUG
            if let override = updateSourceOverride { return override }
        #endif
        return URL(string: "https://iota.uz/eimzo")!
    }()

    #if DEBUG
        private static let updateSourceOverride =
            ProcessInfo.processInfo.environment["EIMZO_UPDATES"].flatMap(URL.init(string:))
        static let isUpdateSourceOverridden = updateSourceOverride != nil
    #endif
}
