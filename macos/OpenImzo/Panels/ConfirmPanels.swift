import SwiftUI

/// Confirms using a suggested (modern) algorithm in place of one a website requested. `true`
/// means "use the suggested algorithm"; `false` — including on cancel — keeps the algorithm the
/// site originally asked for, matching `InterimUiDelegate`'s own refuse-by-default value: doing
/// nothing must never silently substitute a different algorithm than the one requested.
struct LegacyAlgorithmPanelView: View {
    let origin: String
    let requested: String
    let suggested: String
    let deadline: Date
    let onAnswer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            RequestPanelHeader(
                subtitle: "Legacy signing algorithm requested by",
                origin: origin,
                deadline: deadline
            )

            VStack(alignment: .leading, spacing: 4) {
                Text("Requested: \(requested)")
                Text("Suggested: \(suggested)")
            }

            Text("Using the suggested algorithm is the modern, recommended choice.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                Button { onAnswer(true) } label: { KeyHintLabel(title: "Use Suggested", hint: "⏎") }
                    .buttonStyle(.largePrimaryPlate)
                    .keyboardShortcut(.defaultAction)
                Button(role: .cancel) { onAnswer(false) } label: { KeyHintLabel(title: "Keep Requested", hint: "esc") }
                    .buttonStyle(.largePlate)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .requestPanel(width: 380)
    }
}

/// Consents to a website contributing randomness to key generation on this computer
/// (`Settings.askBeforeRandseed`). Denying is the safe default, matching cancellation and
/// `InterimUiDelegate`'s own refusal.
struct RandseedPanelView: View {
    let origin: String
    let deadline: Date
    let onAnswer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            RequestPanelHeader(
                subtitle: "Random seed requested by",
                origin: origin,
                deadline: deadline
            )

            Text("This site wants to contribute randomness to key generation on this computer.")
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button(role: .cancel) { onAnswer(false) } label: { KeyHintLabel(title: "Deny", hint: "esc") }
                    .buttonStyle(.largePlate)
                    .keyboardShortcut(.cancelAction)
                Button { onAnswer(true) } label: { KeyHintLabel(title: "Allow", hint: "⏎") }
                    .buttonStyle(.largePrimaryPlate)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .requestPanel(width: 380)
    }
}
