import AppKit
import SwiftUI

/// The few colours the app's own surfaces are made of. Everything else is text, hairlines and
/// the keys themselves, which are the only thing here that carries colour.
enum Theme {
    static let canvas = Color(light: 0xFCFCFB, dark: 0x151517)
    static let sunken = Color(light: 0xF5F5F3, dark: 0x101012)
    /// Drawn firmer for anyone who has asked macOS for more contrast.
    static let hairline = Color(nsColor: NSColor(name: nil) { appearance in
        let match = appearance.bestMatch(from: [
            .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
        ])
        let isContrasty = match == .accessibilityHighContrastAqua || match == .accessibilityHighContrastDarkAqua
        let isDark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
        return NSColor(white: isDark ? 1 : 0, alpha: isContrasty ? 0.45 : 0.09)
    })
    static let fill = Color.primary.opacity(0.055)
    /// The two ends of the mark, and used nowhere else: buttons and switches stay in the text colour.
    static let markDark = Color(hex: 0x27457A)
    static let markLight = Color(hex: 0x9CC3EA)
    static let warning = Color(light: 0x8F5F0B, dark: 0xE3B768)
    static let danger = Color(light: 0xB0342B, dark: 0xEC8C83)
    static let good = Color(light: 0x2B7A52, dark: 0x7FCBA4)
}

extension Color {
    init(hex: UInt32) {
        self.init(nsColor: NSColor(hex: hex))
    }

    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            NSColor(hex: appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light)
        })
    }
}

private extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255, alpha: 1
        )
    }
}

extension CardColor {
    /// What a card is printed on, and the ink its rosette is printed in.
    var paper: Color { Color(hex: inks.paper) }
    var ink: Color { Color(hex: inks.ink) }

    private var inks: (paper: UInt32, ink: UInt32) {
        switch self {
        case .blue: (0x16233B, 0x9DB4DC)
        case .teal: (0x122F37, 0x8FC0CB)
        case .purple: (0x2A2138, 0xB6A5D6)
        case .orange: (0x35291A, 0xD6BA88)
        case .pink: (0x3A1E30, 0xDBA5C3)
        case .green: (0x1A3024, 0x9CC8AC)
        case .graphite: (0x1E1F22, 0xC9C9C4)
        case .red: (0x3A1A1D, 0xDCA39F)
        }
    }

    var name: LocalizedStringKey {
        switch self {
        case .blue: "Blue"
        case .teal: "Teal"
        case .purple: "Purple"
        case .orange: "Orange"
        case .pink: "Pink"
        case .green: "Green"
        case .graphite: "Graphite"
        case .red: "Red"
        }
    }
}

/// The IOTA mark: a disc whose colour sweeps round a point above its centre.
struct BrandMark: View {
    var body: some View {
        Circle()
            .fill(AngularGradient(
                colors: [Theme.markLight, Theme.markDark], center: UnitPoint(x: 0.5, y: 0.25),
                startAngle: .degrees(90), endAngle: .degrees(450)
            ))
            .accessibilityHidden(true)
    }
}

struct Hairline: View {
    var body: some View {
        Rectangle().fill(Theme.hairline).frame(height: 1).accessibilityHidden(true)
    }
}

/// A button in the app's own hand. `primary` is the one thing a screen is for: black on light,
/// white on dark, so it never competes with a key's colour.
struct PlateButtonStyle: ButtonStyle {
    enum Role { case primary, quiet }

    var role = Role.quiet
    var isLarge = false
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, isLarge ? 16 : 11)
            .frame(height: isLarge ? 36 : 28)
            .foregroundStyle(role == .primary ? AnyShapeStyle(Theme.canvas) : AnyShapeStyle(.primary))
            .background(background(isPressed: configuration.isPressed), in: shape)
            .overlay { if role == .quiet { shape.strokeBorder(Theme.hairline) } }
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.38)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .onHover { isHovered = $0 }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: isLarge ? 9 : 7, style: .continuous) }

    private func background(isPressed: Bool) -> Color {
        switch role {
        case .primary: .primary.opacity(isPressed ? 0.7 : isHovered ? 0.84 : 0.94)
        case .quiet: .primary.opacity(isPressed ? 0.12 : isHovered ? 0.08 : 0.035)
        }
    }
}

extension ButtonStyle where Self == PlateButtonStyle {
    static var primaryPlate: PlateButtonStyle { PlateButtonStyle(role: .primary) }
    static var plate: PlateButtonStyle { PlateButtonStyle() }
    static var largePrimaryPlate: PlateButtonStyle { PlateButtonStyle(role: .primary, isLarge: true) }
    static var largePlate: PlateButtonStyle { PlateButtonStyle(isLarge: true) }
}

/// A full-width row that answers to the pointer. Lists and the menu bar panel are made of these.
struct RowButtonStyle: ButtonStyle {
    var isSelected = false
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color.primary.opacity(isSelected ? 0.085 : configuration.isPressed ? 0.1 : isHovered ? 0.05 : 0),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
            .onHover { isHovered = $0 }
    }
}

/// The app's switch, in the text colour rather than the system accent.
struct PlateToggleStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var showsLabel = true

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                if showsLabel {
                    configuration.label
                    Spacer(minLength: 8)
                }
                Capsule()
                    .fill(Color.primary.opacity(configuration.isOn ? 0.9 : 0.16))
                    .frame(width: 32, height: 19)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? Theme.canvas : .white).padding(2.5)
                    }
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isOn)
            }
            .frame(minHeight: showsLabel ? 26 : nil)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

/// A text field drawn as a shallow well; the outline firms up while it has the keyboard.
private struct InputWell: ViewModifier {
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        content
            .textFieldStyle(.plain)
            .focused($isFocused)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Theme.fill, in: shape)
            .overlay {
                shape.strokeBorder(isFocused ? Color.primary.opacity(0.42) : Theme.hairline)
                    .animation(.easeOut(duration: 0.12), value: isFocused)
            }
    }
}

extension View {
    func inputWell() -> some View { modifier(InputWell()) }
}

/// "Label    value" on its own ruled line, the way a certificate prints its fields.
struct FactRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                configuration.label
                    .foregroundStyle(.secondary)
                    .frame(width: 148, alignment: .leading)
                configuration.content
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 9)
            Hairline()
        }
        .font(.system(size: 13))
    }
}

/// "Label                value", for settings.
struct SettingRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            configuration.label
            Spacer(minLength: 8)
            configuration.content.foregroundStyle(.secondary)
        }
        .frame(minHeight: 26)
    }
}

/// What a screen says when it has nothing to show.
struct EmptyNote: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey

    var body: some View {
        VStack(spacing: 6) {
            GuillocheView(figure: .brand, lineWidth: 0.5)
                .foregroundStyle(.tertiary)
                .frame(width: 92, height: 92)
                .padding(.bottom, 12)
            Text(title).font(.system(size: 15, weight: .semibold))
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 340)
        }
        .padding(24)
    }
}

/// The empty part of the top bar: drags the window, and zooms it on a double click, as a title
/// bar would.
struct WindowDragRegion: NSViewRepresentable {
    final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: event) }
        }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}

/// Gives a window with a hidden title bar an empty toolbar, which is what makes macOS centre the
/// traffic lights on a bar this tall instead of tucking them into the corner.
struct TallTitlebar: NSViewRepresentable {
    static let height: CGFloat = 52

    final class ProbeView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.toolbar = NSToolbar()
            window.toolbarStyle = .unified
            window.titlebarSeparatorStyle = .none
            // The window opens with nothing focused, rather than a ring around the first tab. Tab
            // still walks the controls for anyone who uses the keyboard.
            DispatchQueue.main.async { window.makeFirstResponder(nil) }
        }
    }

    func makeNSView(context: Context) -> ProbeView { ProbeView() }
    func updateNSView(_ nsView: ProbeView, context: Context) {}
}

/// A centred column of rows divided by hairlines.
struct RuledList<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: 680)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
        }
        .frame(maxHeight: .infinity)
    }
}

extension View {
    func ruled() -> some View {
        VStack(alignment: .leading, spacing: 0) {
            frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 11)
            Hairline()
        }
    }
}

/// A group of settings: its name in the margin, its controls beside it.
struct SettingsGroup<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 24) {
                Text(title)
                    .foregroundStyle(.secondary)
                    .frame(width: 150, alignment: .leading)
                    .frame(minHeight: 26)
                VStack(alignment: .leading, spacing: 10) { content }
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 22)
            Hairline()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// The small print under a setting.
struct SettingNote: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, -5)
    }
}
