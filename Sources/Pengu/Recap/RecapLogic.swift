import Foundation

// Pure logic for the local Recap (no UI, no I/O, no network; compiled standalone by Tests/test-recap.sh).
//
// PRIVACY CONTRACT: a `RecapEvent` has no free-text field. It holds a timestamp, a kind, an optional project folder
// name (last path component of the working directory, sanitised and length-capped), an optional duration in seconds and
// an optional tool kind (read/edit/run/...). Prompt text, assistant text, commands, file paths, file contents, tool
// inputs, error messages and MCP tool names are never read by `RecapIngest` and so can never be stored.

// MARK: - Events

enum RecapToolKind: String, Codable, CaseIterable, Sendable {
    case read, edit, run, search, web, agent, other

    var title: String {
        switch self {
        case .read: "Read"
        case .edit: "Edit"
        case .run: "Run"
        case .search: "Search"
        case .web: "Web"
        case .agent: "Agents"
        case .other: "Other"
        }
    }

    /// Maps a Claude Code tool name to a kind. Unknown and MCP tools are `.other` (their names are never stored).
    static func from(toolName: String) -> RecapToolKind {
        switch toolName {
        case "Read", "LS": .read
        case "Edit", "MultiEdit", "NotebookEdit", "Write": .edit
        case "Bash": .run
        case "Grep", "Glob": .search
        case "WebFetch", "WebSearch": .web
        case "Task", "Agent", "TodoWrite": .agent
        default: .other
        }
    }
}

enum RecapEventKind: String, Codable, Sendable {
    case sessionStart = "start"
    case sessionEnd = "end"
    /// A turn finished successfully (`seconds` = how long it took, when known).
    case turnDone = "done"
    case toolUsed = "tool"
    /// One tool call failed (not an interrupt).
    case toolError = "toolErr"
    /// The whole turn failed.
    case turnError = "turnErr"
    case permissionApproved = "allow"
    case permissionDenied = "deny"
}

struct RecapEvent: Codable, Equatable, Sendable {
    /// Unix seconds.
    var t: Int
    var k: RecapEventKind
    /// Project folder name only.
    var p: String?
    /// Duration in whole seconds (turnDone only).
    var d: Int?
    /// Tool kind (toolUsed only).
    var u: RecapToolKind?

    var date: Date { Date(timeIntervalSince1970: TimeInterval(t)) }

    init(at date: Date, _ kind: RecapEventKind, project: String? = nil, seconds: Int? = nil, tool: RecapToolKind? = nil) {
        t = Int(date.timeIntervalSince1970.rounded(.down)); k = kind; p = project; d = seconds; u = tool
    }
}

enum RecapLimits {
    static let maxAgeDays = 30
    static let maxEvents = 30_000
    /// A turn longer than this is treated as abandoned (laptop closed, forgotten session): its time is capped.
    static let maxTurnSeconds = 3 * 3600
    static let maxProjectNameLength = 60
    /// "Big day" thresholds for the celebration.
    static let bigDayTasks = 8
    static let bigDaySeconds = 2 * 3600
}

// MARK: - Ingest (hook payload -> events; the only place that looks at the payload)

struct RecapIngest {
    private var turnStart: [String: Date] = [:]
    private var projects: [String: String] = [:]
    private var known: Set<String> = []
    private static let maxTracked = 64

    init() {}

    /// Last path component of a working directory, sanitised. "Session" when unknown (same fallback as SessionStore).
    static func projectName(fromCwd cwd: String?) -> String? {
        guard let cwd, !cwd.isEmpty else { return nil }
        return sanitizeProject(URL(fileURLWithPath: cwd).lastPathComponent)
    }

    static func sanitizeProject(_ raw: String) -> String? {
        var s = String(raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0) })
        s = s.trimmingCharacters(in: .whitespaces)
        if s.isEmpty || s == "/" || s == "." { return nil }
        if s.count > RecapLimits.maxProjectNameLength { s = String(s.prefix(RecapLimits.maxProjectNameLength)) }
        return s
    }

    /// Turns one hook event into zero or more compact events. Reads ONLY: hook_event_name (given), session_id /
    /// conversation_id, cwd, pengu_env.cwd, tool_name, is_interrupt. Nothing else in `payload` is looked at.
    mutating func events(hook name: String, payload p: [String: Any], at now: Date) -> [RecapEvent] {
        let sid = (p["session_id"] as? String) ?? (p["conversation_id"] as? String) ?? "unknown"
        let env = p["pengu_env"] as? [String: Any] ?? [:]
        let cwd = (p["cwd"] as? String) ?? (env["cwd"] as? String)
        if let proj = Self.projectName(fromCwd: cwd) { projects[sid] = proj }
        let project = projects[sid]
        var out: [RecapEvent] = []

        func noteSession() {
            if known.insert(sid).inserted { out.append(RecapEvent(at: now, .sessionStart, project: project)) }
        }
        func startTurn() {
            if turnStart.count >= Self.maxTracked, turnStart[sid] == nil { turnStart.removeAll() }
            turnStart[sid] = now
        }

        switch name {
        case "SessionStart":
            noteSession()
        case "UserPromptSubmit":
            noteSession()
            startTurn()   // the prompt text itself is never read
        case "PreToolUse":
            guard let tool = p["tool_name"] as? String, tool != "AskUserQuestion" else { break }
            noteSession()
            if turnStart[sid] == nil { startTurn() }
            out.append(RecapEvent(at: now, .toolUsed, project: project, tool: RecapToolKind.from(toolName: tool)))
        case "PostToolUseFailure":
            if p["is_interrupt"] as? Bool != true { out.append(RecapEvent(at: now, .toolError, project: project)) }
        case "Stop":
            noteSession()
            var secs: Int?
            if let s = turnStart[sid] { secs = max(0, min(RecapLimits.maxTurnSeconds, Int(now.timeIntervalSince(s)))) }
            turnStart[sid] = nil
            out.append(RecapEvent(at: now, .turnDone, project: project, seconds: secs))
        case "StopFailure":
            turnStart[sid] = nil
            out.append(RecapEvent(at: now, .turnError, project: project))
        case "Interrupt":
            turnStart[sid] = nil
        case "SessionEnd":
            turnStart[sid] = nil
            known.remove(sid)
            out.append(RecapEvent(at: now, .sessionEnd, project: project))
            projects[sid] = nil
        default:
            break
        }
        if known.count > Self.maxTracked { known.removeAll() }
        return out
    }
}

// MARK: - Store rules (cap by age and size, lenient decode)

enum RecapStoreRules {
    /// Drops events older than 30 days (and ones dated more than a day in the future: clock jumps), then keeps only the
    /// newest `maxEvents`. Input order is preserved.
    static func pruned(_ events: [RecapEvent], now: Date, maxAgeDays: Int = RecapLimits.maxAgeDays,
                       maxEvents: Int = RecapLimits.maxEvents) -> [RecapEvent] {
        let oldest = Int(now.timeIntervalSince1970) - maxAgeDays * 86_400
        let newest = Int(now.timeIntervalSince1970) + 86_400
        var kept = events.filter { $0.t >= oldest && $0.t <= newest }
        if kept.count > maxEvents { kept.removeFirst(kept.count - maxEvents) }
        return kept
    }

    private struct File: Codable { var version: Int; var events: [Lossy] }
    private struct Lossy: Codable {
        var event: RecapEvent?
        init(_ e: RecapEvent) { event = e }
        init(from decoder: Decoder) throws { event = try? RecapEvent(from: decoder) }
        func encode(to encoder: Encoder) throws { try event?.encode(to: encoder) }
    }

    static func encode(_ events: [RecapEvent]) -> Data? {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return try? enc.encode(File(version: 1, events: events.map(Lossy.init)))
    }

    /// Unreadable data gives an empty list; single bad events are skipped.
    static func decode(_ data: Data, now: Date) -> [RecapEvent] {
        guard let f = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        let sanitized = f.events.compactMap(\.event).map { e -> RecapEvent in
            var e = e
            e.p = e.p.flatMap(RecapIngest.sanitizeProject)
            if let d = e.d { e.d = max(0, min(RecapLimits.maxTurnSeconds, d)) }
            return e
        }
        return pruned(sanitized, now: now)
    }
}

// MARK: - Builder

enum RecapRange: String, CaseIterable, Sendable {
    case today, week
    var title: String { self == .today ? "Today" : "This week" }
}

struct RecapStats: Equatable, Sendable {
    struct Busiest: Equatable, Sendable { var project: String; var tasks: Int; var seconds: Int }
    struct Longest: Equatable, Sendable { var seconds: Int; var project: String? }
    struct Day: Equatable, Sendable { var start: Date; var tasks: Int }

    var range: RecapRange
    var tasks = 0
    var workSeconds = 0
    var sessions = 0
    var busiest: Busiest?
    var longest: Longest?
    var toolsByKind: [RecapToolKind: Int] = [:]
    var toolTotal: Int { toolsByKind.values.reduce(0, +) }
    var errors = 0
    var approved = 0
    var denied = 0
    /// Consecutive days with at least one finished task, ending today (or yesterday while today has none yet).
    var streakDays = 0
    var tasksToday = 0
    var tasksThisWeek = 0
    /// One entry per day of the calendar week (week range only).
    var days: [Day] = []

    var isEmpty: Bool { tasks == 0 && toolTotal == 0 && errors == 0 && approved + denied == 0 }
    /// Today-only judgement used for the celebration.
    var isBigDay: Bool { tasks >= RecapLimits.bigDayTasks || workSeconds >= RecapLimits.bigDaySeconds }
}

enum RecapBuilder {
    /// Day / week boundaries come from `calendar` (its time zone and first weekday), so the caller controls both.
    static func build(events: [RecapEvent], range: RecapRange, now: Date, calendar: Calendar) -> RecapStats {
        let cal = calendar
        let todayStart = cal.startOfDay(for: now)
        let weekInterval = cal.dateInterval(of: .weekOfYear, for: now)
        let weekStart = weekInterval?.start ?? todayStart
        let weekEnd = weekInterval?.end ?? (cal.date(byAdding: .day, value: 1, to: todayStart) ?? now)
        let tomorrow = cal.date(byAdding: .day, value: 1, to: todayStart) ?? now
        let (from, to) = range == .today ? (todayStart, tomorrow) : (weekStart, weekEnd)

        var s = RecapStats(range: range)
        var projTasks: [String: Int] = [:], projSecs: [String: Int] = [:]
        let tasksDays = Set(events.filter { $0.k == .turnDone }.map { cal.startOfDay(for: $0.date) })

        for e in events {
            let d = e.date
            if e.k == .turnDone {
                if d >= todayStart && d < tomorrow { s.tasksToday += 1 }
                if d >= weekStart && d < weekEnd { s.tasksThisWeek += 1 }
            }
            guard d >= from && d < to else { continue }
            switch e.k {
            case .sessionStart: s.sessions += 1
            case .sessionEnd: break
            case .turnDone:
                s.tasks += 1
                let secs = e.d ?? 0
                s.workSeconds += secs
                if let p = e.p { projTasks[p, default: 0] += 1; projSecs[p, default: 0] += secs }
                if secs > 0, secs > (s.longest?.seconds ?? 0) { s.longest = .init(seconds: secs, project: e.p) }
            case .toolUsed: s.toolsByKind[e.u ?? .other, default: 0] += 1
            case .toolError, .turnError: s.errors += 1
            case .permissionApproved: s.approved += 1
            case .permissionDenied: s.denied += 1
            }
        }
        // Busiest: most working time, then most tasks, then name (stable).
        if let top = projTasks.keys.sorted(by: { a, b in
            let (sa, sb) = (projSecs[a] ?? 0, projSecs[b] ?? 0)
            if sa != sb { return sa > sb }
            if projTasks[a]! != projTasks[b]! { return projTasks[a]! > projTasks[b]! }
            return a < b
        }).first {
            s.busiest = .init(project: top, tasks: projTasks[top]!, seconds: projSecs[top] ?? 0)
        }
        s.streakDays = streak(daysWithTasks: tasksDays, today: todayStart, calendar: cal)
        if range == .week {
            var day = weekStart
            while day < weekEnd, s.days.count < 7 {
                let next = cal.date(byAdding: .day, value: 1, to: day) ?? weekEnd
                let n = events.filter { $0.k == .turnDone && $0.date >= day && $0.date < next }.count
                s.days.append(.init(start: day, tasks: n))
                day = next
            }
        }
        return s
    }

    static func streak(daysWithTasks: Set<Date>, today: Date, calendar: Calendar) -> Int {
        var day = today
        if !daysWithTasks.contains(day) { day = calendar.date(byAdding: .day, value: -1, to: day) ?? day }
        var n = 0
        while daysWithTasks.contains(day) {
            n += 1
            guard let prev = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = prev
        }
        return n
    }
}

// MARK: - Plain-language text

enum RecapText {
    static func duration(_ seconds: Int) -> String {
        if seconds < 60 { return "under a minute" }
        let m = seconds / 60
        if m < 60 { return "\(m) min" }
        let h = m / 60, r = m % 60
        return r == 0 ? "\(h) h" : "\(h) h \(r) min"
    }

    static func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    /// One deterministic sentence, e.g. "Today you finished 5 tasks in 2 h 10 min, mostly in my-app."
    static func summary(_ s: RecapStats) -> String {
        let when = s.range == .today ? "today" : "this week"
        let When = s.range == .today ? "Today" : "This week"
        if s.tasks == 0 {
            return s.isEmpty ? "Nothing to recap \(when) yet. Pengu is ready when your agents are."
                             : "\(When) your agents are busy, but no task has finished yet."
        }
        var out = "\(When) you finished \(plural(s.tasks, "task", "tasks"))"
        if s.workSeconds >= 60 { out += " in \(duration(s.workSeconds))" }
        if let b = s.busiest, s.tasks >= 2 { out += ", mostly in \(b.project)" }
        else if let b = s.busiest { out += " in \(b.project)" }
        out += "."
        if s.errors > 0 { out += " \(plural(s.errors, "thing", "things")) went wrong along the way." }
        return out
    }
}

// MARK: - Prefs and the once-a-day card

enum RecapPrefs {
    static let enabledKey = "pengu.pref.recapEnabled"
    static let dailyCardKey = "pengu.pref.recapDailyCard"
    /// Not a preference: the local day (yyyy-MM-dd) the card was last shown automatically.
    static let lastCardDayKey = "pengu.recap.lastCardDay"
    /// Recording and everything else: default on.
    static func enabled(_ d: UserDefaults = .standard) -> Bool { d.object(forKey: enabledKey) as? Bool ?? true }
    /// Show the card once on the first interaction of the evening: default on (needs recap on).
    static func dailyCard(_ d: UserDefaults = .standard) -> Bool { d.object(forKey: dailyCardKey) as? Bool ?? true }
    static func reset(_ d: UserDefaults = .standard) {
        d.removeObject(forKey: enabledKey); d.removeObject(forKey: dailyCardKey)
    }
}

enum RecapCardPolicy {
    static let eveningHour = 18

    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Show the card by itself: recap and the daily card are on, it is evening (from 18:00 local), work finished today,
    /// and it was not shown yet today.
    static func shouldShow(now: Date, calendar: Calendar, enabled: Bool, dailyCard: Bool,
                           lastShownDay: String?, tasksToday: Int) -> Bool {
        guard enabled, dailyCard, tasksToday > 0 else { return false }
        guard calendar.component(.hour, from: now) >= eveningHour else { return false }
        return lastShownDay != dayKey(now, calendar: calendar)
    }

    /// Which reaction clip goes with the card ("celebrate" and "love" exist in the reaction catalog).
    static func reactionClip(_ s: RecapStats) -> String? {
        if s.isBigDay { return "celebrate" }
        return s.tasks > 0 ? "love" : nil
    }
}
