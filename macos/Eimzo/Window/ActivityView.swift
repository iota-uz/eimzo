import SwiftUI

private struct ActivityRow: View {
    let entry: ActivityEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(verbatim: entry.at)
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 170, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.origin)
                    .font(.system(size: 13))
                Text(entry.function)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(entry.outcome)
                .font(.system(size: 12))
                .foregroundStyle(entry.outcome.lowercased() == "ok" ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.warning))
        }
        .padding(.vertical, 2)
    }
}

/// One request per completed call (`Event.activity`), always shown live for as long as the app
/// has been running — there is no "fetch the last N" call on the core, so this is the only
/// history there is unless `Settings.keepActivityLog` is on, in which case `CoreEngine` also
/// reads `activity.jsonl` back at launch. Log lines (`Event.log`) appear here too, but only
/// while that same setting is on — see `CoreEngine.appendLogLine`.
///
/// Signatures come first and on their own: they are what a person looks for here. Everything else
/// a site called is one switch away.
struct ActivityView: View {
    private enum Mode: Hashable { case signatures, requests }

    var coreEngine: CoreEngine
    @Environment(\.locale) private var locale
    @State private var mode = Mode.signatures

    private var isPersisting: Bool { coreEngine.settings?.keepActivityLog == true }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                modeButton("Signatures", .signatures)
                modeButton("All requests", .requests)
                Spacer()
                Button("Clear") { isConfirmingClear = true }
                    .buttonStyle(.plate)
                    .disabled(isEmpty)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 14)
            .frame(maxWidth: 680)
            Hairline().frame(maxWidth: 680)
            switch mode {
            case .signatures: signatures
            case .requests: requests
            }
        }
        .padding(.horizontal, 24)
        .confirmationDialog("Clear this history?", isPresented: $isConfirmingClear) {
            Button("Clear", role: .destructive) {
                switch mode {
                case .signatures: coreEngine.signatures.clear()
                case .requests: coreEngine.clearActivity()
                }
            }
        }
    }

    @State private var isConfirmingClear = false

    private var isEmpty: Bool {
        switch mode {
        case .signatures: coreEngine.signatures.records.isEmpty
        case .requests: coreEngine.activity.isEmpty && coreEngine.logLines.isEmpty
        }
    }

    /// Newest day first, as the records already are.
    private func days(_ records: [SignatureRecord]) -> [[SignatureRecord]] {
        records.reduce(into: []) { days, record in
            if let last = days.last?.last, Calendar.current.isDate(last.date, inSameDayAs: record.date) {
                days[days.count - 1].append(record)
            } else {
                days.append([record])
            }
        }
    }

    /// "Today" and "Yesterday" in the app's language, then plain dates.
    private func dayTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        formatter.doesRelativeDateFormatting = true
        let title = formatter.string(from: date)
        return title.prefix(1).uppercased(with: locale) + title.dropFirst()
    }

    private func modeButton(_ title: LocalizedStringKey, _ value: Mode) -> some View {
        Button { mode = value } label: {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(mode == value ? .primary : .secondary)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }

    @ViewBuilder private var signatures: some View {
        let records = coreEngine.signatures.records
        if records.isEmpty {
            EmptyNote(title: "No signatures yet", detail: "Each signature you confirm will be listed here with its site and key.")
                .frame(maxHeight: .infinity)
        } else {
            let cards = coreEngine.cardsById
            RuledList {
                ForEach(days(records), id: \.first?.id) { day in
                    if let date = day.first?.date {
                        Text(verbatim: dayTitle(date))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.top, 20)
                            .padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(day) { record in
                        SignatureRow(record: record, card: cards[record.card], showsDay: false).ruled()
                    }
                }
            }
        }
    }

    @ViewBuilder private var requests: some View {
        if coreEngine.activity.isEmpty && coreEngine.logLines.isEmpty {
            EmptyNote(title: "No Activity Yet", detail: "Calls a website makes to \(AppIdentity.productName) will appear here.")
                .frame(maxHeight: .infinity)
        } else {
            RuledList {
                if !isPersisting {
                    Text("Activity persistence is off — showing only what has arrived since this app started. Turn it on in Settings to keep history across launches.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .ruled()
                }
                ForEach(Array(coreEngine.activity.reversed().enumerated()), id: \.offset) { _, entry in
                    ActivityRow(entry: entry).ruled()
                }
                if isPersisting, !coreEngine.logLines.isEmpty {
                    Text("Log").font(.system(size: 13, weight: .medium)).padding(.top, 14).ruled()
                    ForEach(Array(coreEngine.logLines.reversed().enumerated()), id: \.offset) { _, line in
                        Text(verbatim: line)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .ruled()
                    }
                }
            }
        }
    }
}
