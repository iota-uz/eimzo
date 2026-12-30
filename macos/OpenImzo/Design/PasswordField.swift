import AppKit
import SwiftUI

/// A password field with an eye.
///
/// Looking at the password never costs the person their place: the caret stays where typing would
/// continue, and nothing is selected, so the next key adds a character instead of replacing
/// everything. The password covers itself again as soon as the app stops being the active one,
/// which is when a window is most likely to be on somebody else's screen.
struct PasswordField: View {
    private enum Field: Hashable { case covered, shown }

    let title: LocalizedStringKey
    @Binding var text: String
    /// Takes the keyboard as soon as its window has it.
    var focusesWithWindow = false
    /// Two fields that must match are looked at together.
    var sharedReveal: Binding<Bool>?
    /// Changes when the password was refused: the field shakes its head and takes the keyboard back.
    var refusals = 0
    var onSubmit: () -> Void = {}

    @State private var ownReveal = false
    /// The caret can only be put back once the window has the keyboard again.
    @State private var coveredWhileAway = false
    @State private var shakes = 0
    @FocusState private var focus: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isShown: Bool { sharedReveal?.wrappedValue ?? ownReveal }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        HStack(spacing: 4) {
            Group {
                if isShown {
                    TextField(title, text: $text)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .shown)
                } else {
                    SecureField(title, text: $text)
                        .focused($focus, equals: .covered)
                }
            }
            .textFieldStyle(.plain)
            .privacySensitive()
            .accessibilityLabel(title)
            .onSubmit(onSubmit)

            Button(action: toggle) {
                Image(systemName: isShown ? "eye.slash" : "eye")
                    .font(.system(size: 13))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 30, height: 34)
                    .contentShape(Rectangle())
            }
            .buttonStyle(GlyphButtonStyle())
            .help(isShown ? "Hide password" : "Show password")
            .accessibilityLabel(isShown ? "Hide password" : "Show password")
        }
        .padding(.leading, 12)
        .padding(.trailing, 3)
        .frame(height: 36)
        .background(Theme.fill, in: shape)
        .overlay {
            shape.strokeBorder(focus != nil ? Color.primary.opacity(0.42) : Theme.hairline)
                .animation(.easeOut(duration: 0.12), value: focus != nil)
        }
        .keyframeAnimator(initialValue: 0.0, trigger: shakes) { content, offset in
            content.offset(x: offset)
        } keyframes: { _ in
            KeyframeTrack {
                CubicKeyframe(-7, duration: 0.06)
                CubicKeyframe(6, duration: 0.09)
                CubicKeyframe(-4, duration: 0.09)
                CubicKeyframe(2, duration: 0.08)
                CubicKeyframe(0, duration: 0.08)
            }
        }
        .background {
            if focusesWithWindow {
                WindowKeyObserver {
                    if focus == nil { focus = isShown ? .shown : .covered }
                    if refusals > 0, shakes == 0 { shake() }
                }
            }
        }
        .onChange(of: refusals) { _, _ in
            focus = isShown ? .shown : .covered
            shake()
        }
        // The partner of a shared pair flips too, and must not lose the keyboard while it does.
        .onChange(of: isShown) { old, _ in
            if focus == (old ? .shown : .covered) { moveFocus() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            guard isShown else { return }
            coveredWhileAway = true
            setShown(false)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard coveredWhileAway else { return }
            coveredWhileAway = false
            if focus != nil { placeCaretAtEnd() }
        }
    }

    private func shake() {
        if !reduceMotion { shakes += 1 }
    }

    private func toggle() {
        let hadFocus = focus != nil
        setShown(!isShown)
        if !hadFocus { moveFocus() }
    }

    private func setShown(_ shown: Bool) {
        if let sharedReveal { sharedReveal.wrappedValue = shown } else { ownReveal = shown }
    }

    private func moveFocus() {
        DispatchQueue.main.async {
            focus = isShown ? .shown : .covered
            placeCaretAtEnd()
        }
    }

    /// AppKit selects everything in a field that gains the keyboard.
    private func placeCaretAtEnd() {
        DispatchQueue.main.async {
            guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return }
            editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
            // What a covered field does by itself: only Latin layouts, so that showing the
            // password does not change what the same keys type.
            editor.allowedInputSourceLocales = [NSAllRomanInputSourcesLocaleIdentifier]
        }
    }
}

/// A bare symbol that firms up under the pointer.
struct GlyphButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary.opacity(configuration.isPressed ? 0.95 : isHovered ? 0.75 : 0.42))
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// A button title that gives way to a spinner without changing the button's size.
struct BusyLabel: View {
    let title: LocalizedStringKey
    let isBusy: Bool

    var body: some View {
        Text(title)
            .opacity(isBusy ? 0 : 1)
            .overlay { if isBusy { ProgressView().controlSize(.small) } }
    }
}

/// Copies one value, and says so for a moment in place.
struct CopyButton: View {
    let label: LocalizedStringKey
    let value: String
    @State private var copies = 0
    @State private var isDone = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            copies += 1
        } label: {
            Image(systemName: isDone ? "checkmark" : "doc.on.doc")
                .font(.system(size: 11, weight: isDone ? .semibold : .regular))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 22, height: 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(GlyphButtonStyle())
        .help(isDone ? "Copied" : "Copy")
        // Which value, because a row of buttons all called "Copy" is no help to VoiceOver.
        .accessibilityLabel(Text(isDone ? "Copied" : "Copy") + Text(verbatim: ": ") + Text(label))
        .task(id: copies) {
            guard copies > 0 else { return }
            isDone = true
            try? await Task.sleep(for: .seconds(1.4))
            if !Task.isCancelled { isDone = false }
        }
    }
}
