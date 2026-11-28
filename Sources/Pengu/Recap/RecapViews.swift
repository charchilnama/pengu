import SwiftUI

/// Panel page "Recap": Today / This week toggle, one plain-language line, and the numbers behind it.
struct RecapPage: View {
    @ObservedObject private var recorder = RecapRecorder.shared
    @AppStorage(RecapPrefs.enabledKey) private var enabled = true
    @State private var range: RecapRange = .today

    var body: some View {
        let s = recorder.stats(range)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "Recap", subtitle: "What your agents did, kept privately on this Mac")
                Picker("", selection: $range) {
                    ForEach(RecapRange.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)

                if !enabled {
                    Text("Recap is off, so nothing new is being recorded.").font(.system(size: 12)).foregroundStyle(.orange)
                }
                Text(RecapText.summary(s)).font(.system(size: 16, weight: .semibold)).fixedSize(horizontal: false, vertical: true)

                RecapStatsBody(stats: s)
                RecapSettingsSection()
            }
            .padding(22)
        }
    }
}

/// The tiles and breakdowns (shared by the page; the card uses a smaller layout).
struct RecapStatsBody: View {
    let stats: RecapStats

    var body: some View {
        let s = stats
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                tile("Tasks finished", "\(s.tasks)")
                tile("Working time", s.workSeconds >= 60 ? RecapText.duration(s.workSeconds) : "-")
                tile("Streak", s.streakDays > 0 ? "\(s.streakDays) day\(s.streakDays == 1 ? "" : "s")" : "-")
                tile("Errors", "\(s.errors)")
            }
            if s.range == .week, !s.days.isEmpty { weekBars(s) }
            PanelGroup {
                row("Busiest project", s.busiest.map { "\($0.project) (\(RecapText.plural($0.tasks, "task", "tasks")))" } ?? "-")
                row("Longest task", s.longest.map { RecapText.duration($0.seconds) + ($0.project.map { " in \($0)" } ?? "") } ?? "-")
                row("Sessions", "\(s.sessions)")
                row("Permissions", "\(s.approved) approved, \(s.denied) denied")
            }
            toolsGroup(s)
        }
    }

    private func tile(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.system(size: 20, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).lineLimit(1).truncationMode(.middle)
        }
    }

    private func weekBars(_ s: RecapStats) -> some View {
        let top = max(1, s.days.map(\.tasks).max() ?? 1)
        return PanelGroup {
            Label("Tasks per day", systemImage: "calendar").font(.system(size: 13, weight: .semibold))
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(s.days, id: \.start) { d in
                    VStack(spacing: 4) {
                        Text("\(d.tasks)").font(.system(size: 10.5)).foregroundStyle(.secondary)
                        RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(d.tasks > 0 ? 0.8 : 0.15))
                            .frame(height: max(4, 54 * CGFloat(d.tasks) / CGFloat(top)))
                        Text(d.start.formatted(.dateTime.weekday(.abbreviated))).font(.system(size: 10.5)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 88, alignment: .bottom)
        }
    }

    private func toolsGroup(_ s: RecapStats) -> some View {
        let items = RecapToolKind.allCases.compactMap { k in s.toolsByKind[k].map { (k, $0) } }.sorted { $0.1 > $1.1 }
        let top = max(1, items.first?.1 ?? 1)
        return PanelGroup {
            Label("Tools used", systemImage: "wrench.and.screwdriver").font(.system(size: 13, weight: .semibold))
            if items.isEmpty {
                Text("No tool use recorded.").foregroundStyle(.secondary)
            } else {
                ForEach(items, id: \.0) { k, n in
                    HStack(spacing: 8) {
                        Text(k.title).frame(width: 60, alignment: .leading)
                        GeometryReader { g in
                            RoundedRectangle(cornerRadius: 3).fill(Color.accentColor.opacity(0.7))
                                .frame(width: max(3, g.size.width * CGFloat(n) / CGFloat(top)))
                        }
                        .frame(height: 8)
                        Text("\(n)").monospacedDigit().foregroundStyle(.secondary).frame(width: 44, alignment: .trailing)
                    }
                }
            }
        }
    }
}

/// The small card Pengu shows (once a day in the evening, or from the menu).
struct RecapCardView: View {
    let stats: RecapStats
    let onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(stats.isBigDay ? "What a day!" : "Today's recap").font(.system(size: 13, weight: .bold))
                Spacer()
                Button(action: onClose) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
            }
            Text(RecapText.summary(stats)).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                mini("\(stats.tasks)", "tasks")
                mini(stats.workSeconds >= 60 ? RecapText.duration(stats.workSeconds) : "-", "working")
                if stats.streakDays > 1 { mini("\(stats.streakDays)", "day streak") }
                if stats.errors > 0 { mini("\(stats.errors)", "errors") }
            }
        }
        .padding(14)
        .frame(width: RecapCardController.cardSize.width, height: RecapCardController.cardSize.height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        .padding(RecapCardController.shadowPad)
    }

    private func mini(_ v: String, _ t: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(v).font(.system(size: 15, weight: .bold)).lineLimit(1)
            Text(t).font(.system(size: 10.5)).foregroundStyle(.secondary)
        }
    }
}
