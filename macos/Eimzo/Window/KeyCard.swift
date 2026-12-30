import SwiftUI

/// Everything a card shows, gathered once so the window, the menu bar panel, the signing prompt
/// and the history all describe the same key the same way.
struct KeyCardModel: Identifiable {
    let key: KeyEntry
    let presentation: KeyPresentation
    let style: CardStyle
    let isHidden: Bool

    var id: String { "\(key.fullPath)#\(key.alias)" }

    private var signsForCompany: Bool {
        presentation.identity.isOrganisation && !presentation.organisation.isEmpty
    }

    /// The person's own name for the card, else who it signs for. A name they typed themselves is
    /// never masked: it is there precisely to tell cards apart.
    var title: String {
        if let title = style.title { return title }
        let name = signsForCompany ? presentation.organisation : presentation.displayName(fallback: key.name)
        return SensitiveText.render(name, hidden: isHidden)
    }

    /// The person behind a company's key. On a renamed card, everything the new name covered up,
    /// company first: whose signature it is must stay visible whatever the card is called.
    var owner: String? {
        guard signsForCompany || style.title != nil else { return nil }
        let person = presentation.displayName(fallback: key.name)
        let full = signsForCompany && style.title != nil && person != presentation.organisation
            ? "\(presentation.organisation), \(person)" : person
        return SensitiveText.render(full, hidden: isHidden)
    }

    /// Only the end of a PINFL: enough to recognise, not enough to copy off a screen.
    var identifier: (label: LocalizedStringKey, value: String)? {
        guard let identifier = presentation.primaryIdentifier else { return nil }
        let value = identifier.value.count > 9 ? "•• \(identifier.value.suffix(4))" : identifier.value
        return (identifier.label, SensitiveText.render(value, hidden: isHidden))
    }

    var figure: Guilloche { Guilloche(seed: key.alias) }

    var isExpired: Bool {
        if case .expired = presentation.validity { true } else { false }
    }
}

/// The mark a key is recognised by wherever there is no room for its card.
struct KeySeal: View {
    let card: KeyCardModel?
    var size: CGFloat = 32

    var body: some View {
        let color = card?.style.color ?? .graphite
        ZStack {
            Circle().fill(color.paper)
            if let card {
                GuillocheView(figure: card.figure, detail: .seal, lineWidth: size > 26 ? 0.8 : 0.7)
                    .foregroundStyle(color.ink)
                    .padding(size * 0.1)
            }
        }
        .saturation(card?.isExpired == true ? 0.15 : 1)
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A key as a certificate: flat paper, its own engraving, and only what identifies it.
struct KeyCard: View {
    enum Size { case full, prompt }

    let card: KeyCardModel
    var size = Size.full

    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress = 1.0

    private var isFull: Bool { size == .full }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: card.title)
                .font(.system(size: isFull ? 21 : 16, weight: .semibold))
                .tracking(isFull ? -0.3 : -0.1)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let owner = card.owner {
                Text(verbatim: owner)
                    .font(.system(size: isFull ? 13 : 12))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(isFull ? 2 : 1)
                    .padding(.top, 3)
            }
            Spacer(minLength: 12)
            HStack(alignment: .bottom, spacing: isFull ? 32 : 22) {
                if let identifier = card.identifier {
                    field(identifier.label) { Text(verbatim: identifier.value) }
                }
                if let validity { field(validity.label) { validity.value } }
            }
        }
        .foregroundStyle(.white)
        .padding(isFull ? 22 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: isFull ? 218 : 136)
        .background(alignment: .trailing) {
            let diameter: CGFloat = isFull ? 340 : 214
            GuillocheView(figure: card.figure, lineWidth: 0.5, progress: progress)
                .foregroundStyle(card.style.color.ink.opacity(0.5))
                .frame(width: diameter, height: diameter)
                // Held clear of the text: the paper fades back in under the words.
                .mask {
                    LinearGradient(
                        stops: [.init(color: .black.opacity(0.35), location: 0), .init(color: .black, location: 0.4)],
                        startPoint: .leading, endPoint: .trailing
                    )
                }
                .offset(x: diameter * 0.42)
        }
        .background(card.style.color.paper)
        .saturation(card.isExpired ? 0.12 : 1)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.09)) }
        .accessibilityElement(children: .combine)
        .task(id: card.id) {
            guard !reduceMotion, isFull else { return }
            progress = 0
            withAnimation(.easeInOut(duration: 0.9)) { progress = 1 }
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: isFull ? 14 : 11, style: .continuous)
    }

    private var validity: (label: LocalizedStringKey, value: Text)? {
        let date = Text(verbatim: ReadableText.shortDate(card.presentation.validTo, locale: locale))
        return switch card.presentation.validity {
        case .valid: ("Valid to", date)
        case let .expiringSoon(days): ("Expires soon", Text(days == 0 ? "Expires today" : "\(String(days)) days left"))
        case .expired: ("Expired", date)
        case .unknown: nil
        }
    }

    private func field(_ label: LocalizedStringKey, @ViewBuilder value: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.62))
            value()
                .font(.system(size: isFull ? 13 : 12, weight: .medium).monospacedDigit())
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// A key in a list: the seal, who it is, and a word only when something is wrong with it.
struct KeyRow: View {
    let card: KeyCardModel

    var body: some View {
        HStack(spacing: 11) {
            KeySeal(card: card, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: card.title)
                    .font(.system(size: 13, weight: .medium))
                if let owner = card.owner {
                    Text(verbatim: owner).font(.system(size: 12)).foregroundStyle(.secondary)
                } else if let identifier = card.identifier {
                    HStack(spacing: 4) {
                        Text(identifier.label)
                        Text(verbatim: identifier.value).monospacedDigit()
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            Group {
                switch card.presentation.validity {
                case .valid, .unknown: EmptyView()
                case let .expiringSoon(days):
                    Text("\(String(days)) d.")
                        .foregroundStyle(Theme.warning)
                        .accessibilityLabel(days == 0 ? "Expires today" : "\(String(days)) days left")
                case .expired: Text("Expired").foregroundStyle(Theme.danger)
                }
            }
            .font(.system(size: 11, weight: .medium))
            .fixedSize()
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
        // The whole name, for when the column is too narrow for it.
        .help(Text(verbatim: [card.title, card.owner].compactMap(\.self).joined(separator: "\n")))
    }
}

/// The colour and the name, in the detail panel.
struct CardStyleEditor: View {
    let alias: String
    var styles: CardStyles
    @State private var title = ""

    var body: some View {
        LabeledContent("Card name") {
            TextField("Card name", text: $title, prompt: Text("For example, IP or Work"))
                .labelsHidden()
                .textFieldStyle(.plain)
                .onSubmit { styles.setTitle(title, alias: alias) }
                .onChange(of: title) { _, new in styles.setTitle(new, alias: alias) }
                .task(id: alias) { title = styles[alias].title ?? "" }
        }
        LabeledContent("Color") {
            HStack(spacing: 9) {
                ForEach(CardColor.allCases) { color in
                    let isSelected = styles[alias].color == color
                    Button {
                        styles.setColor(color, alias: alias)
                    } label: {
                        Circle()
                            .fill(color.paper)
                            .overlay { Circle().fill(color.ink).padding(5) }
                            .frame(width: 18, height: 18)
                            .overlay { Circle().strokeBorder(.primary, lineWidth: isSelected ? 1.5 : 0).padding(-3) }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(color.name)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }
}

/// One line of the signing history: the site, the card, the time.
struct SignatureRow: View {
    let record: SignatureRecord
    let card: KeyCardModel?
    /// Off where the rows already stand under their day.
    var showsDay = true
    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 10) {
            KeySeal(card: card, size: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: record.site).font(.system(size: 13)).lineLimit(1)
                Group {
                    if let card { Text(verbatim: card.title) } else { Text("Key no longer on this Mac") }
                }
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(verbatim: when)
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var when: String {
        let isTimeEnough = !showsDay || Calendar.current.isDateInToday(record.date)
        return record.date.formatted(Date.FormatStyle(date: isTimeEnough ? .omitted : .abbreviated, time: .shortened, locale: locale))
    }
}
