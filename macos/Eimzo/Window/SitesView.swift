import SwiftUI

private struct SiteRow: View {
    let site: Site
    let onRevoke: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: site.origin)
                    .font(.system(size: 13, weight: .medium))
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    if site.registered { Text("Verified") }
                    if site.allowedAlways { Text("Always Allowed") }
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Button("Revoke", role: .destructive, action: onRevoke)
                .buttonStyle(.plate)
        }
    }
}

/// Every site that has either a verified API key cached or a standing "always allow" decision,
/// with a way to revoke both at once — `ApikeyService::forget_site` on the core side doesn't
/// distinguish, so neither does this screen.
struct SitesView: View {
    var coreEngine: CoreEngine

    var body: some View {
        Group {
            if coreEngine.sites.isEmpty {
                EmptyNote(title: "No Sites Yet", detail: "Sites that verify an API key or that you've allowed will appear here.")
            } else {
                RuledList {
                    ForEach(coreEngine.sites, id: \.origin) { site in
                        SiteRow(site: site) {
                            Task { await coreEngine.forgetSite(site.origin) }
                        }
                        .ruled()
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
            }
        }
        .task { await coreEngine.refreshSites() }
    }
}
