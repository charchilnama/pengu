import Foundation

nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ msg: String) {
    if ok { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
}

@main enum ChatTests {
    static func main() {
        // quotePath
        check(ChatLogic.quotePath("/Users/me/a.txt") == "/Users/me/a.txt", "plain path unchanged")
        check(ChatLogic.quotePath("/Users/me/My File.txt") == "'/Users/me/My File.txt'", "space is quoted")
        check(ChatLogic.quotePath("/tmp/it's") == "'/tmp/it'\\''s'", "single quote escaped")
        check(ChatLogic.quotePath("/tmp/a$b;c") == "'/tmp/a$b;c'", "shell characters quoted")
        check(ChatLogic.quotePath("") == "''", "empty quoted")

        // adding / readDirectories
        check(ChatLogic.adding(["/a", "/b", "/a", ""], to: ["/c"]) == ["/c", "/a", "/b"], "adding dedupes, keeps order")
        let dirs = ChatLogic.readDirectories(for: ["/x/y/f.txt", "/x/z", "/x/y/g.txt"], isDirectory: { $0 == "/x/z" })
        check(dirs == ["/x/y", "/x/z"], "read dirs: parent of files, folder itself, deduped")

        // prompt
        check(ChatLogic.buildPrompt(text: "  hi  ", attachments: []) == "hi", "prompt trimmed")
        let p = ChatLogic.buildPrompt(text: "what is this", attachments: ["/a/b.txt", "/a/my c.txt"])
        check(p == "what is this\n\nAttached paths:\n- /a/b.txt\n- '/a/my c.txt'", "prompt with attachments")
        check(ChatLogic.buildPrompt(text: "", attachments: ["/a"]).hasPrefix("Please look at this:"), "attachments only gets a lead-in")
        check(ChatLogic.buildPrompt(text: String(repeating: "x", count: 9000), attachments: []).count == ChatLogic.maxPromptCharacters, "long prompt capped")

        // arguments
        let a1 = ChatLogic.arguments(prompt: "-hi", sessionId: "S1", isFirstTurn: true, addDirs: ["/d"])
        check(a1.first == "-p" && a1.suffix(2) == ["--", "-hi"], "prompt after -- terminator")
        check(a1.contains("--session-id") && !a1.contains("--resume"), "first turn creates session id")
        check(a1.contains("--add-dir") && a1.contains("/d"), "add-dir passed")
        let a2 = ChatLogic.arguments(prompt: "again", sessionId: "S1", isFirstTurn: false, addDirs: [])
        check(a2.contains("--resume") && !a2.contains("--session-id"), "later turn resumes")
        check(a2.contains("Read,Glob,Grep") && !a2.contains("Bash") && !a2.contains("Edit"), "read-only tools")
        let i = a2.firstIndex(of: "--setting-sources")!
        check(a2[i + 1] == "", "settings (hooks) not loaded")
        check(!a2.joined(separator: " ").lowercased().contains("api"), "no api key anywhere")
        check(ChatLogic.cliCandidates(home: "/h").first == "/h/.local/bin/claude", "cli candidates")

        // stream parsing
        let delta = #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi there,"}},"session_id":"s"}"#
        check(ChatLogic.parseStreamLine(delta) == .textDelta("Hi there,"), "text delta")
        let tool = #"{"type":"stream_event","event":{"type":"content_block_start","index":1,"content_block":{"type":"tool_use","id":"t","name":"Read","input":{}}}}"#
        check(ChatLogic.parseStreamLine(tool) == .toolStart("Read"), "tool start")
        let think = #"{"type":"stream_event","event":{"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}}"#
        check(ChatLogic.parseStreamLine(think) == .thinkingStart, "thinking start")
        let asst = #"{"type":"assistant","message":{"content":[{"type":"text","text":"Hello "},{"type":"text","text":"world"}]}}"#
        check(ChatLogic.parseStreamLine(asst) == .assistantText("Hello world"), "assistant text joined")
        let init_ = #"{"type":"system","subtype":"init","session_id":"abc","tools":[]}"#
        check(ChatLogic.parseStreamLine(init_) == .session("abc"), "init session id")
        check(ChatLogic.parseStreamLine(#"{"type":"system","subtype":"hook_started"}"#) == nil, "hook lines ignored")
        let ok = #"{"type":"result","subtype":"success","is_error":false,"result":"fine","session_id":"abc"}"#
        check(ChatLogic.parseStreamLine(ok) == .result(text: "fine", isError: false, sessionId: "abc"), "result ok")
        let bad = #"{"type":"result","subtype":"error_during_execution","is_error":true,"result":"boom"}"#
        check(ChatLogic.parseStreamLine(bad) == .result(text: "boom", isError: true, sessionId: nil), "result error")
        check(ChatLogic.parseStreamLine("not json") == nil && ChatLogic.parseStreamLine("") == nil && ChatLogic.parseStreamLine("{broken") == nil, "garbage ignored")
        check(ChatLogic.parseStreamLine(#"{"type":"rate_limit_event"}"#) == nil, "unknown type ignored")

        // line buffer
        var lb = LineBuffer()
        var got = lb.feed(Data("{\"a\":1}\n{\"b\"".utf8))
        got += lb.feed(Data(":2}\nlast".utf8))
        check(got == ["{\"a\":1}", "{\"b\":2}"], "line buffer joins split chunks")
        check(lb.flush() == "last" && lb.flush() == nil, "flush returns the unterminated tail once")
        var lb2 = LineBuffer()
        check(lb2.feed(Data("héllo ✓\n".utf8)) == ["héllo ✓"], "utf8 line")
        var lb3 = LineBuffer()
        let bytes = Array("é\n".utf8)
        check(lb3.feed(Data([bytes[0]])).isEmpty && lb3.feed(Data(bytes[1...])) == ["é"], "multibyte char split across chunks")

        // history
        let msgs = (0..<60).map { ChatMessage(role: .user, text: "m\($0)") }
        let t = ChatLogic.trimmed(msgs)
        check(t.count == 40 && t.first?.text == "m20" && t.last?.text == "m59", "history keeps newest 40")
        check(ChatLogic.trimmed(Array(msgs.prefix(3))).count == 3, "short history untouched")

        // errors / reactions / dictation
        check(ChatLogic.friendlyError(stderr: "Error: not logged in", exitCode: 1).contains("not logged in"), "login error friendly")
        check(ChatLogic.friendlyError(stderr: "", exitCode: 3).contains("3"), "empty stderr mentions exit code")
        check(ChatLogic.friendlyError(stderr: String(repeating: "z", count: 1000), exitCode: 1).count == 400, "long stderr capped")
        check(ChatLogic.reaction(for: .sent) == "thinking" && ChatLogic.reaction(for: .streaming) == "typing"
              && ChatLogic.reaction(for: .finished) == "love", "reactions map to existing clips")
        check(ChatLogic.mergeDictation(base: "", spoken: "hello") == "hello", "dictation into empty")
        check(ChatLogic.mergeDictation(base: "see", spoken: " this ") == "see this", "dictation adds a space")
        check(ChatLogic.mergeDictation(base: "see ", spoken: "this") == "see this", "dictation keeps one space")
        check(ChatLogic.mergeDictation(base: "keep", spoken: "") == "keep", "empty speech keeps text")
        let d = UserDefaults(suiteName: "pengu.chattest")!
        d.removePersistentDomain(forName: "pengu.chattest")
        check(ChatPrefs.chatEnabled(d) && ChatPrefs.dictationEnabled(d), "chat and dictation default on")
        d.set(false, forKey: ChatPrefs.chatKey)
        check(!ChatPrefs.chatEnabled(d) && ChatPrefs.chatKey == "pengu.pref.chatEnabled", "chat pref off, key under pengu.pref")
        d.removePersistentDomain(forName: "pengu.chattest")

        print(failures == 0 ? "PASS" : "FAILED (\(failures))")
        exit(failures == 0 ? 0 : 1)
    }
}
