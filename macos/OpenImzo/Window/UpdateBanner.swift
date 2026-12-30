import SwiftUI

/// The strip across the top of the main window when a newer release exists.
///
/// A banner rather than an alert: an alert interrupts whatever a person opened the window to do,
/// and an update is not urgent enough to earn that. This waits where it will be read, and both
/// ways out of it — download, or skip this version — are one click, so it never becomes something
/// people learn to dismiss without reading.
struct UpdateBanner: View {
    let version: String
    let page: URL
    let onSkip: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    // `String(version)`: interpolation needs a `String` argument to reliably
                    // produce a `%@` catalogue placeholder.
                    Text("Version \(String(version)) is available")
                        .font(.system(size: 13, weight: .medium))
                    Text("Opens the release page in your browser. Nothing is installed automatically.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button("Skip This Version", action: onSkip)
                Link("Download", destination: page)
                    .buttonStyle(.primaryPlate)
            }
            .buttonStyle(.plate)
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
            Hairline()
        }
        .background(Theme.sunken)
    }
}
