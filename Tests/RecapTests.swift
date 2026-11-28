import Foundation

nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ msg: String) {
    if ok { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
}

func cal(_ tz: String, firstWeekday: Int = 2) -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: tz)!
    c.firstWeekday = firstWeekday
    return c
}
func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ mi: Int = 0, _ c: Calendar) -> Date {
    c.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: mi))!
}
func done(_ d: Date, _ proj: String?, _ secs: Int?) -> RecapEvent { RecapEvent(at: d, .turnDone, project: proj, seconds: secs) }

@main enum RecapTests {
    static func main() {
        let utc = cal("UTC")
        // 2026-11-27 is a Friday; the week starts Monday 23 Nov.
        let now = date(2026, 11, 27, 20, 0, utc)

        // --- ingest: turn duration, tools by kind, errors, sessions
        var ing = RecapIngest()
        let t0 = date(2026, 11, 27, 10, 0, utc)
        var evs: [RecapEvent] = []
        evs += ing.events(hook: "SessionStart", payload: ["session_id": "s1", "cwd": "/Users/me/code/my-app"], at: t0)
        evs += ing.events(hook: "UserPromptSubmit", payload: ["session_id": "s1", "cwd": "/Users/me/code/my-app", "prompt": "SECRET-PROMPT sk-abc123"], at: t0.addingTimeInterval(5))
        evs += ing.events(hook: "PreToolUse", payload: ["session_id": "s1", "tool_name": "Bash", "tool_input": ["command": "echo SECRET-CMD"]], at: t0.addingTimeInterval(10))
        evs += ing.events(hook: "PreToolUse", payload: ["session_id": "s1", "tool_name": "Edit", "tool_input": ["file_path": "/etc/SECRET-PATH", "old_string": "SECRET-OLD", "new_string": "x"]], at: t0.addingTimeInterval(20))
        evs += ing.events(hook: "PreToolUse", payload: ["session_id": "s1", "tool_name": "mcp__secretserver__dothing"], at: t0.addingTimeInterval(21))
        evs += ing.events(hook: "PreToolUse", payload: ["session_id": "s1", "tool_name": "AskUserQuestion"], at: t0.addingTimeInterval(22))
        evs += ing.events(hook: "PostToolUseFailure", payload: ["session_id": "s1", "tool_name": "Bash", "error": "SECRET-ERR"], at: t0.addingTimeInterval(30))
        evs += ing.events(hook: "PostToolUseFailure", payload: ["session_id": "s1", "is_interrupt": true], at: t0.addingTimeInterval(31))
        evs += ing.events(hook: "Stop", payload: ["session_id": "s1", "last_assistant_message": "SECRET-REPLY"], at: t0.addingTimeInterval(65))
        evs += ing.events(hook: "SessionEnd", payload: ["session_id": "s1"], at: t0.addingTimeInterval(70))
        check(evs.filter { $0.k == .sessionStart }.count == 1, "one session start (later events do not duplicate)")
        check(evs.filter { $0.k == .toolUsed }.map(\.u) == [.run, .edit, .other], "tools by kind; AskUserQuestion skipped; mcp is other")
        check(evs.filter { $0.k == .toolError }.count == 1, "tool failure counted, interrupt not")
        check(evs.first { $0.k == .turnDone }?.d == 60, "turn duration = Stop - UserPromptSubmit (60 s)")
        check(evs.allSatisfy { $0.p == nil || $0.p == "my-app" }, "project is the folder name only")
        check(evs.last?.k == .sessionEnd && evs.last?.p == "my-app", "session end keeps project")

        // privacy: serialised output contains none of the secrets and only allow-listed keys
        let json = String(decoding: RecapStoreRules.encode(evs)!, as: UTF8.self)
        for secret in ["SECRET", "sk-abc123", "/etc", "/Users", "echo", "secretserver"] {
            check(!json.contains(secret), "privacy: stored JSON has no '\(secret)'")
        }
        let obj = try! JSONSerialization.jsonObject(with: RecapStoreRules.encode(evs)!) as! [String: Any]
        let keys = Set((obj["events"] as! [[String: Any]]).flatMap { $0.keys })
        check(keys.isSubset(of: ["t", "k", "p", "d", "u"]), "privacy: event keys are only t,k,p,d,u (got \(keys.sorted()))")
        check(Set(Mirror(reflecting: evs[0]).children.map { $0.label ?? "" }) == ["t", "k", "p", "d", "u"], "privacy: RecapEvent has exactly 5 fields, no text field")

        // turn without a start: no duration; very long turn capped; interrupt clears
        var i2 = RecapIngest()
        check(i2.events(hook: "Stop", payload: ["session_id": "x"], at: t0).first { $0.k == .turnDone }?.d == nil, "Stop without a start: no duration")
        _ = i2.events(hook: "UserPromptSubmit", payload: ["session_id": "y"], at: t0)
        let long = i2.events(hook: "Stop", payload: ["session_id": "y"], at: t0.addingTimeInterval(20 * 3600)).first { $0.k == .turnDone }
        check(long?.d == RecapLimits.maxTurnSeconds, "abandoned turn capped at 3 h")
        _ = i2.events(hook: "UserPromptSubmit", payload: ["session_id": "z"], at: t0)
        _ = i2.events(hook: "Interrupt", payload: ["session_id": "z"], at: t0.addingTimeInterval(5))
        check(i2.events(hook: "Stop", payload: ["session_id": "z"], at: t0.addingTimeInterval(50)).first { $0.k == .turnDone }?.d == nil, "interrupt clears the running turn")
        check(i2.events(hook: "StopFailure", payload: ["session_id": "z", "error": "SECRET"], at: t0).map(\.k) == [.turnError], "StopFailure -> turn error")
        check(i2.events(hook: "Notification", payload: ["session_id": "z", "message": "SECRET"], at: t0).isEmpty, "unrelated hook events record nothing")
        let ctl = RecapIngest.projectName(fromCwd: "/a/b\nc\u{7}d")
        check(ctl != nil && !ctl!.contains("\n") && !ctl!.contains("\u{7}"), "control characters stripped from project names")
        check(RecapIngest.projectName(fromCwd: "/") == nil && RecapIngest.projectName(fromCwd: "") == nil && RecapIngest.projectName(fromCwd: nil) == nil, "no project for empty / root cwd")
        check((RecapIngest.projectName(fromCwd: "/x/" + String(repeating: "a", count: 300))?.count ?? 0) == RecapLimits.maxProjectNameLength, "project name length capped")

        // --- store caps
        let old = RecapEvent(at: now.addingTimeInterval(-31 * 86_400), .turnDone, project: "o", seconds: 1)
        let edge = RecapEvent(at: now.addingTimeInterval(-29 * 86_400), .turnDone, project: "e", seconds: 1)
        let future = RecapEvent(at: now.addingTimeInterval(3 * 86_400), .turnDone, project: "f", seconds: 1)
        let pr = RecapStoreRules.pruned([old, edge, future, done(now, "n", 5)], now: now)
        check(pr.map { $0.p } == ["e", "n"], "age cap: 31-day-old and far-future events dropped, 29-day kept")
        let many = (0..<50).map { RecapEvent(at: now.addingTimeInterval(TimeInterval(-$0)), .toolUsed, tool: .read) }
        check(RecapStoreRules.pruned(many, now: now, maxEvents: 10).count == 10, "size cap keeps N events")
        let asc = Array(many.reversed())   // oldest first, as stored
        check(RecapStoreRules.pruned(asc, now: now, maxEvents: 10).first?.t == many[9].t, "size cap drops the oldest")
        let bad = #"{"version":1,"events":[{"t":1,"k":"nope"},{"t":\#(Int(now.timeIntervalSince1970)),"k":"done","p":"ok","d":99999999}]}"#.data(using: .utf8)!
        let dec = RecapStoreRules.decode(bad, now: now)
        check(dec.count == 1 && dec[0].d == RecapLimits.maxTurnSeconds, "decode skips bad events and clamps durations")
        check(RecapStoreRules.decode(Data("garbage".utf8), now: now).isEmpty, "garbage file decodes to empty")
        let rt = RecapStoreRules.decode(RecapStoreRules.encode([done(now, "p", 7)])!, now: now)
        check(rt == [done(now, "p", 7)], "encode/decode round trip")

        // --- builder: today vs week
        let events = [
            done(date(2026, 11, 22, 23, 59, utc), "sun", 100),   // Sunday: previous week
            done(date(2026, 11, 23, 0, 0, utc), "mon", 600),     // Monday 00:00: this week, not today
            done(date(2026, 11, 26, 23, 59, utc), "thu", 60),
            done(date(2026, 11, 27, 0, 0, utc), "app", 1800),
            done(date(2026, 11, 27, 9, 0, utc), "app", 3600),
            done(date(2026, 11, 27, 15, 0, utc), "api", 120),
            RecapEvent(at: date(2026, 11, 27, 9, 1, utc), .toolUsed, project: "app", tool: .edit),
            RecapEvent(at: date(2026, 11, 27, 9, 2, utc), .toolUsed, project: "app", tool: .edit),
            RecapEvent(at: date(2026, 11, 27, 9, 3, utc), .toolUsed, project: "app", tool: .run),
            RecapEvent(at: date(2026, 11, 27, 9, 4, utc), .toolError, project: "app"),
            RecapEvent(at: date(2026, 11, 27, 9, 5, utc), .turnError, project: "app"),
            RecapEvent(at: date(2026, 11, 27, 9, 6, utc), .permissionApproved, project: "app"),
            RecapEvent(at: date(2026, 11, 27, 9, 7, utc), .permissionDenied, project: "app"),
            RecapEvent(at: date(2026, 11, 27, 8, 0, utc), .sessionStart, project: "app"),
        ]
        let td = RecapBuilder.build(events: events, range: .today, now: now, calendar: utc)
        check(td.tasks == 3, "today: 3 tasks (00:00 included, 23:59 yesterday excluded)")
        check(td.workSeconds == 5520, "today: working time 5520 s")
        check(td.busiest == .init(project: "app", tasks: 2, seconds: 5400), "today: busiest project app")
        check(td.longest == .init(seconds: 3600, project: "app"), "today: longest task 1 h in app")
        check(td.toolsByKind[.edit] == 2 && td.toolsByKind[.run] == 1 && td.toolTotal == 3, "today: tools by kind")
        check(td.errors == 2 && td.approved == 1 && td.denied == 1 && td.sessions == 1, "today: errors, permissions, sessions")
        let wk = RecapBuilder.build(events: events, range: .week, now: now, calendar: utc)
        check(wk.tasks == 5 && wk.tasksToday == 3 && wk.tasksThisWeek == 5, "week: Mon-Sun, 5 tasks (Sunday 23:59 excluded)")
        check(wk.days.count == 7 && wk.days.map(\.tasks) == [1, 0, 0, 1, 3, 0, 0], "week: per-day bars Mon..Sun (got \(wk.days.map(\.tasks)))")
        check(wk.longest?.seconds == 3600, "week: longest")
        let sun = RecapBuilder.build(events: events, range: .week, now: now, calendar: cal("UTC", firstWeekday: 1))
        check(sun.days.count == 7 && sun.tasks == 6, "week starting Sunday: week is 22-28 Nov, Sunday 23:59 counts")
        check(RecapBuilder.build(events: events, range: .today, now: date(2026, 11, 27, 23, 59, utc), calendar: utc).tasks == 3, "last minute of the day is still today")
        check(RecapBuilder.build(events: events, range: .today, now: date(2026, 11, 28, 0, 0, utc), calendar: utc).tasks == 0, "midnight rolls over to an empty today")
        check(RecapBuilder.build(events: [], range: .today, now: now, calendar: utc).isEmpty, "no events: empty stats")

        // --- time zones: the same instant is a different day
        let tokyo = cal("Asia/Tokyo"), la = cal("America/Los_Angeles")
        let instant = date(2026, 11, 27, 6, 0, la)   // 23:00 on Nov 27 in Tokyo
        let ev = [done(instant, "p", 60)]
        let nowLA = date(2026, 11, 27, 12, 0, la)    // 05:00 on Nov 28 in Tokyo
        check(RecapBuilder.build(events: ev, range: .today, now: nowLA, calendar: la).tasks == 1, "time zone: LA sees it today")
        check(RecapBuilder.build(events: ev, range: .today, now: nowLA, calendar: tokyo).tasks == 0, "time zone: same instants viewed in Tokyo, the event is yesterday")
        check(RecapBuilder.build(events: ev, range: .today, now: instant.addingTimeInterval(1800), calendar: tokyo).tasks == 1, "time zone: Tokyo same-day view includes it")
        let dst = [done(date(2026, 11, 1, 0, 30, la), "a", 1), done(date(2026, 11, 1, 23, 30, la), "a", 1), done(date(2026, 11, 2, 0, 30, la), "a", 1)]
        check(RecapBuilder.build(events: dst, range: .today, now: date(2026, 11, 1, 12, 0, la), calendar: la).tasks == 2, "DST 25-hour day holds both of its events, not the next day's")

        // --- streak
        func day(_ n: Int) -> Date { utc.date(byAdding: .day, value: -n, to: utc.startOfDay(for: now))! }
        check(RecapBuilder.streak(daysWithTasks: [day(0), day(1), day(2), day(4)], today: day(0), calendar: utc) == 3, "streak: 3 days, gap breaks it")
        check(RecapBuilder.streak(daysWithTasks: [day(1), day(2)], today: day(0), calendar: utc) == 2, "streak: today empty yet, yesterday counts")
        check(RecapBuilder.streak(daysWithTasks: [day(2)], today: day(0), calendar: utc) == 0, "streak: broken after a missed day")
        check(RecapBuilder.streak(daysWithTasks: [], today: day(0), calendar: utc) == 0, "streak: none")
        let st = (0..<4).map { done(utc.date(byAdding: .day, value: -$0, to: now)!, "p", 60) }
        check(RecapBuilder.build(events: st, range: .today, now: now, calendar: utc).streakDays == 4, "streak from events")

        // --- text
        check(RecapText.duration(30) == "under a minute" && RecapText.duration(600) == "10 min" && RecapText.duration(3600) == "1 h" && RecapText.duration(7800) == "2 h 10 min", "duration text")
        check(RecapText.summary(td) == "Today you finished 3 tasks in 1 h 32 min, mostly in app. 2 things went wrong along the way.", "summary sentence (got: \(RecapText.summary(td)))")
        check(RecapText.summary(RecapBuilder.build(events: [], range: .today, now: now, calendar: utc)).hasPrefix("Nothing to recap today"), "summary: empty day")
        check(RecapText.summary(RecapBuilder.build(events: [done(now, "x", 30)], range: .week, now: now, calendar: utc)) == "This week you finished 1 task in x.", "summary: single short task, week")
        check(!RecapText.summary(td).contains("\n"), "summary is one line")

        // --- card policy
        let evening = date(2026, 11, 27, 18, 0, utc), afternoon = date(2026, 11, 27, 17, 59, utc)
        func show(_ n: Date, enabled: Bool = true, daily: Bool = true, last: String? = nil, tasks: Int = 3) -> Bool {
            RecapCardPolicy.shouldShow(now: n, calendar: utc, enabled: enabled, dailyCard: daily, lastShownDay: last, tasksToday: tasks)
        }
        check(show(evening), "card: evening, work done, not shown yet -> show")
        check(!show(afternoon), "card: before 18:00 -> no")
        check(!show(evening, last: "2026-11-27"), "card: already shown today -> no")
        check(show(evening, last: "2026-11-26"), "card: shown yesterday -> show")
        check(!show(evening, enabled: false) && !show(evening, daily: false), "card: prefs off -> no")
        check(!show(evening, tasks: 0), "card: nothing finished -> no")
        check(RecapCardPolicy.reactionClip(RecapStats(range: .today, tasks: 8)) == "celebrate", "card: 8 tasks -> celebrate")
        check(RecapCardPolicy.reactionClip(RecapStats(range: .today, tasks: 1, workSeconds: 2 * 3600)) == "celebrate", "card: 2 h of work -> celebrate")
        check(RecapCardPolicy.reactionClip(RecapStats(range: .today, tasks: 2)) == "love", "card: small day -> love")
        check(RecapCardPolicy.reactionClip(RecapStats(range: .today)) == nil, "card: empty day -> no reaction")
        let suite = UserDefaults(suiteName: "recap-test-x")!
        suite.removePersistentDomain(forName: "recap-test-x")
        check(RecapPrefs.enabled(suite) && RecapPrefs.dailyCard(suite), "prefs default on")
        suite.set(false, forKey: RecapPrefs.enabledKey)
        check(!RecapPrefs.enabled(suite), "pref off is read")
        RecapPrefs.reset(suite)
        check(RecapPrefs.enabled(suite), "reset restores default")
        suite.removePersistentDomain(forName: "recap-test-x")

        print(failures == 0 ? "PASS" : "FAILED (\(failures))")
        exit(failures == 0 ? 0 : 1)
    }
}
