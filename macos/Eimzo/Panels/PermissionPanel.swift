import SwiftUI

/// Asks whether a website may call IOTA E-IMZO's functions at all — the gate a site has to
/// pass before it can even reach a password or signing prompt. Denying is the safe default:
/// it is both the "no" answer and the value used when the request is cancelled, matching
/// `InterimUiDelegate`'s own refuse-by-default behaviour.
struct PermissionPanelView: View {
    let origin: String
    let deadline: Date
    let onAnswer: (PermissionAnswer) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            RequestPanelHeader(
                subtitle: "Permission requested by",
                origin: origin,
                deadline: deadline
            )

            Text("This site wants permission to call \(AppIdentity.productName) functions.")
                .fixedSize(horizontal: false, vertical: true)

            // One under another, at full width: three answers side by side do not fit in every
            // language, and none of these may be cut short.
            VStack(spacing: 8) {
                Button { onAnswer(.allowOnce) } label: { KeyHintLabel(title: "Allow Once", hint: "⏎") }
                    .buttonStyle(.largePrimaryPlate)
                    .keyboardShortcut(.defaultAction)
                Button { onAnswer(.allowAlways) } label: { Text("Always Allow").frame(maxWidth: .infinity) }
                    .buttonStyle(.largePlate)
                Button(role: .cancel) { onAnswer(.deny) } label: { KeyHintLabel(title: "Deny", hint: "esc") }
                    .buttonStyle(.largePlate)
                    .keyboardShortcut(.cancelAction)
            }
        }
        .requestPanel(width: 380)
    }
}
