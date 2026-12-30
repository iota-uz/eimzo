import SwiftUI

/// "Drop a key here, or choose one", plus what came of it. Used by the setup screen and by the
/// Keys screen while it is empty.
struct KeyDropArea: View {
    var coreEngine: CoreEngine

    @Environment(\.locale) private var locale
    @State private var isTargeted = false
    @State private var isAdding = false
    @State private var message: String?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(coreEngine.keys.isEmpty ? "Drop your key here" : "Keys found: \(String(coreEngine.keys.count))")
                    .font(.system(size: 13, weight: .medium))
                Group {
                    if let message {
                        Text(verbatim: message).foregroundStyle(Theme.warning).lineLimit(2)
                    } else {
                        Text("A .pfx file or a USB stick. The original stays where it is.").foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Choose…") {
                Task { await add(await KeyPicker.pick()) }
            }
            .buttonStyle(.plate)
            .disabled(isAdding)
        }
        .padding(14)
        .background(Color.primary.opacity(isTargeted ? 0.09 : 0.03), in: shape)
        .overlay { shape.strokeBorder(isTargeted ? Color.primary.opacity(0.5) : Theme.hairline) }
        .dropDestination(for: URL.self) { urls, _ in
            Task { await add(urls) }
            return true
        } isTargeted: { isTargeted = $0 }
    }

    private func add(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        isAdding = true
        message = await coreEngine.addKeys(urls).message(locale: locale)
        isAdding = false
    }
}
