import SwiftUI

/// The screens of the main window, in the order of its tabs.
enum MainWindowSection: String, CaseIterable, Identifiable, Hashable {
    case keys, activity, sites, settings

    var id: String { rawValue }

    /// `LocalizedStringKey`, not `String`, so it is looked up in the string catalogue.
    var title: LocalizedStringKey {
        switch self {
        case .keys: "Keys"
        case .activity: "History"
        case .sites: "Sites"
        case .settings: "Settings"
        }
    }

    fileprivate var shortcut: KeyEquivalent {
        switch self {
        case .keys: "1"
        case .activity: "2"
        case .sites: "3"
        case .settings: "4"
        }
    }
}

/// The window a person opens from the menu bar: four words across the top and the screen they
/// name. No sidebar, because four destinations do not need a column of their own.
struct MainWindow: View {
    /// The `Window` scene id this is registered under in `OpenImzoApp`, reused by
    /// `MenuBarContent` so the two never disagree about which window "Open OpenImzo" opens.
    static let id = "main"

    var coreEngine: CoreEngine
    var updateChecker: UpdateChecker

    @State private var selection = MainWindowSection.keys
    @Namespace private var tabs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            // Above the screen below it: a scroll view reaches up under a hidden title bar, and
            // would otherwise take every click meant for the tabs.
            VStack(spacing: 0) {
                topBar
                Hairline()
            }
            .zIndex(1)
            if let update = updateChecker.pendingUpdate {
                UpdateBanner(
                    version: update.version,
                    page: update.page,
                    onSkip: { updateChecker.skipPendingVersion() }
                )
            }
            Group {
                switch selection {
                case .keys: KeysView(coreEngine: coreEngine)
                case .activity: ActivityView(coreEngine: coreEngine)
                case .sites: SitesView(coreEngine: coreEngine)
                case .settings: SettingsView(coreEngine: coreEngine, updateChecker: updateChecker)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 820, minHeight: 500)
        .background(Theme.canvas)
        .background(TallTitlebar())
        .ignoresSafeArea(.container, edges: .top)
        .onChange(of: selection) { _, _ in
            // Whatever held the keyboard went away with its screen, and AppKit would hand it to the
            // first tab, ring and all. The list of keys takes it back for itself.
            DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
        .onAppear(perform: adoptPendingSection)
        .onChange(of: coreEngine.pendingSection) { _, _ in adoptPendingSection() }
        // Where the automatic check actually happens. This is a menu-bar app that spends most of
        // its life with no window open, so the moment a window opens is both the first moment a
        // banner could be seen and a moment a person is already waiting on the app — see
        // `UpdateChecker.checkAutomaticallyIfDue()` for why there is no timer.
        .task { await updateChecker.checkAutomaticallyIfDue() }
        // The last status may predate the listeners coming up.
        .task { _ = await coreEngine.waitForListeners() }
        .onChange(of: coreEngine.pendingKeySelection) { _, newValue in
            // The menu bar panel sets this just before opening this window, wanting that key
            // selected rather than just landing on the list — see `KeysView`.
            guard newValue != nil else { return }
            selection = .keys
        }
    }

    private var topBar: some View {
        ZStack {
            WindowDragRegion()
            HStack(spacing: 2) {
                ForEach(MainWindowSection.allCases) { section in tab(section) }
            }
            // Only the plate behind the word slides; the screens themselves change at once.
            .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: selection)
            HStack {
                Spacer()
                StatusButton(coreEngine: coreEngine)
            }
            .padding(.trailing, 14)
        }
        .frame(height: TallTitlebar.height)
    }

    private func tab(_ section: MainWindowSection) -> some View {
        let isSelected = selection == section
        return Button { selection = section } label: {
            Text(section.title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isSelected ? .primary : .secondary)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Theme.fill)
                            .matchedGeometryEffect(id: "tab", in: tabs)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(section.shortcut)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func adoptPendingSection() {
        guard let pending = coreEngine.pendingSection else { return }
        selection = pending
        coreEngine.pendingSection = nil
    }
}

/// Whether websites can sign right now, in a dot and a word. When they cannot, the word is the
/// button that fixes it.
struct StatusButton: View {
    var coreEngine: CoreEngine

    private var isStarting: Bool { coreEngine.status == nil && coreEngine.constructionError == nil }
    private var needsAttention: Bool { coreEngine.needsSetup || coreEngine.constructionError != nil }

    var body: some View {
        if needsAttention {
            Button("Finish setup") {
                if coreEngine.constructionError != nil {
                    coreEngine.pendingSection = .settings
                } else {
                    FirstRunFlow.present(coreEngine: coreEngine)
                }
            }
            .buttonStyle(.primaryPlate)
            .help("Websites cannot ask you to sign yet.")
        } else {
            HStack(spacing: 6) {
                Circle()
                    .fill(isStarting ? Color.secondary : Theme.good)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(isStarting ? "Starting…" : "Ready to sign")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(.trailing, 4)
        }
    }
}
