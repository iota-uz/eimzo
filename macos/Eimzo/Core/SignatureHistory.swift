import Foundation
import Observation

/// One signature this Mac made: which site, which card, when. The site never says what the
/// document was, so neither can this.
struct SignatureRecord: Codable, Identifiable, Equatable {
    let id: UUID
    let date: Date
    let site: String
    /// `CardStyles.id(alias:)`, never the alias itself: the file stays readable to this app and
    /// says nothing about anyone to whoever else opens it.
    let card: String
}

/// Kept across launches, unlike the technical activity log, because "did I sign that, and with
/// which key" is a question that comes up weeks later.
@MainActor
@Observable
final class SignatureHistory {
    private static let limit = 1000
    /// Newest first.
    private(set) var records: [SignatureRecord] = []
    private var fileURL: URL?

    func open(directory: URL) {
        let url = directory.appendingPathComponent("signatures.json")
        fileURL = url
        guard let data = try? Data(contentsOf: url) else { return }
        records = (try? JSONDecoder().decode([SignatureRecord].self, from: data)) ?? []
    }

    func add(origin: String, alias: String) {
        let site = URL(string: origin)?.host() ?? origin
        records.insert(SignatureRecord(id: UUID(), date: .now, site: site, card: CardStyles.id(alias: alias)), at: 0)
        records = Array(records.prefix(Self.limit))
        save()
    }

    func clear() {
        records = []
        save()
    }

    private func save() {
        guard let fileURL, let data = try? JSONEncoder().encode(records) else { return }
        try? data.write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
