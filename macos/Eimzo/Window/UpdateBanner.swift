import SwiftUI

/// The strip across the top of the main window once a newer version is ready.
struct UpdateBanner: View {
    let version: String
    let updateChecker: UpdateChecker
    let coreEngine: CoreEngine

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("Version \(String(version)) is available")
                    .font(.system(size: 13, weight: .medium))
                Spacer(minLength: 8)
                UpdateButton(updateChecker: updateChecker, coreEngine: coreEngine)
                    .buttonStyle(.primaryPlate)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 11)
            Hairline()
        }
        .background(Theme.sunken)
    }
}

/// Restarts into the new version, or opens the download where the app cannot replace itself.
struct UpdateButton: View {
    let updateChecker: UpdateChecker
    let coreEngine: CoreEngine

    var body: some View {
        Button(isManual ? "Download" : "Update and Restart") { updateChecker.install() }
            // A website waiting for a signature would lose its answer.
            .disabled(coreEngine.isRequestInFlight)
    }

    private var isManual: Bool {
        if case .manual = updateChecker.state { true } else { false }
    }
}
