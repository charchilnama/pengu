import SwiftUI

enum PanelPage: String, CaseIterable, Identifiable {
    case home, reactions, agents, recap, pet, couple, general, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: "Home"
        case .reactions: "Reactions"
        case .agents: "Agents"
        case .recap: "Recap"
        case .pet: "Pet"
        case .couple: "Couple"
        case .general: "General"
        case .about: "About"
        }
    }
    var symbol: String {
        switch self {
        case .home: "house"
        case .reactions: "face.smiling"
        case .agents: "sparkles"
        case .recap: "chart.bar.doc.horizontal"
        case .pet: "pawprint"
        case .couple: "heart"
        case .general: "gearshape"
        case .about: "info.circle"
        }
    }
}

@MainActor
final class PanelNavigation: ObservableObject {
    @Published var page: PanelPage = .home
}

struct PanelRoot: View {
    @ObservedObject var nav: PanelNavigation

    var body: some View {
        NavigationSplitView {
            List(PanelPage.allCases, selection: Binding<PanelPage?>(get: { nav.page }, set: { if let p = $0 { nav.page = p } })) { page in
                Label(page.title, systemImage: page.symbol).tag(page)
            }
            .navigationSplitViewColumnWidth(min: 150, ideal: 170, max: 220)
        } detail: {
            Group {
                switch nav.page {
                case .home: HomePage(nav: nav)
                case .reactions: ReactionsPage()
                case .agents: AgentsPage()
                case .recap: RecapPage()
                case .pet: PetPage(onOpenCouple: { nav.page = .couple })
                case .couple: CouplePage()
                case .general: GeneralPage()
                case .about: AboutPage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 700, minHeight: 460)
    }
}

/// Section header used by the pages.
struct PageHeader: View {
    let title: String
    var subtitle: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 22, weight: .bold))
            if let subtitle { Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary) }
        }
        .padding(.bottom, 6)
    }
}

/// A rounded group box for settings rows.
struct PanelGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}
