#!/bin/bash
# Compiles the agy hooks-file + installer + adapter logic with its tests (temp dirs only) and runs them,
# then drives the real pengu-hook helper in agy mode against a throwaway socket server (python3).
# Never touches ~/.gemini, ~/.claude or the real Pengu socket.
set -u
cd "$(dirname "$0")/.."
T="$(mktemp -d /tmp/pengu-agy.XXXXXX)"
SRV=""
cleanup() { [ -n "$SRV" ] && kill "$SRV" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT
fail=0
chk() { if [ "$2" == "$3" ]; then echo "ok   $1"; else echo "FAIL $1"; echo "  want: $3"; echo "  got:  $2"; fail=1; fi; }

swiftc -swift-version 6 -parse-as-library -o "$T/agytests" \
  Sources/Pengu/Agents/Antigravity/AntigravityHooksFile.swift Sources/Pengu/Agents/Antigravity/AntigravityInstaller.swift \
  Sources/Pengu/Agents/Antigravity/AntigravityAdapter.swift Sources/Pengu/Agents/ClaudeSettingsFile.swift \
  Sources/Pengu/Agents/HookInstaller.swift Sources/Pengu/Agents/HookTimeouts.swift Sources/Pengu/Agents/AgentContract.swift Sources/Pengu/Agents/DiffEngine.swift \
  Tests/AntigravityTests.swift || { echo "FAIL build tests"; exit 1; }
"$T/agytests" || fail=1

# --- helper in agy mode, against a stub socket server ---
swiftc -swift-version 6 -O -o "$T/pengu-hook" Sources/PenguHook/main.swift || { echo "FAIL build hook"; exit 1; }
H="$T/pengu-hook"
export PENGU_SOCKET="$T/s.sock"
LOG="$T/log"; : > "$LOG"

# 1. app not running: PreToolUse still prints ask, other events {}, claude prints nothing; all fast, exit 0
S=$(date +%s)
OUT=$(echo '{"hookEventName":"PreToolUse","conversationId":"c","toolCall":{"name":"run_command","args":{"CommandLine":"ls"}}}' | "$H" --agent antigravity --approve PreToolUse); RC=$?
chk "no app: PreToolUse -> ask" "$OUT" '{"decision":"ask"}'; chk "no app: exit 0" "$RC" "0"
chk "no app: fast" "$(( $(date +%s) - S < 2 ))" "1"
chk "no app: Stop -> {}" "$(echo '{"hookEventName":"Stop"}' | "$H" --agent antigravity Stop)" '{}'
chk "no app: garbage stdin, PreToolUse arg -> ask" "$(echo 'nope' | "$H" --agent antigravity PreToolUse)" '{"decision":"ask"}'
chk "no app: garbage stdin, no event arg -> {} (installed hooks always pass the event)" "$(echo 'nope' | "$H" --agent antigravity)" '{}'
chk "no app: claude unchanged (silent)" "$(echo '{"hook_event_name":"Stop"}' | "$H")" ''

cat > "$T/server.py" <<PY
import socket, os, sys, json
p = os.environ["PENGU_SOCKET"]; log = open(sys.argv[1], "a")
s = socket.socket(socket.AF_UNIX); s.bind(p); s.listen(8)
open(sys.argv[1] + ".ready", "w").close()
while True:
    c, _ = s.accept()
    data = b""
    while not data.endswith(b"\n"):
        d = c.recv(65536)
        if not d: break
        data += d
    m = json.loads(data)
    pl = m["payload"]
    cmd = ((pl.get("toolCall") or {}).get("args") or {}).get("CommandLine", "")
    log.write("kind=%s agent=%s event=%s tool=%s cmd=%s\n" % (m["pengu_kind"], pl["pengu_env"]["agent"], pl.get("hookEventName"), (pl.get("toolCall") or {}).get("name"), cmd)); log.flush()
    if m["pengu_kind"] == "permission":
        if cmd in ("allow", "deny", "always"):
            c.sendall((json.dumps({"decision": cmd}) + "\n").encode())
    else:
        c.sendall(b'{"ok":true}\n')
    c.close()
PY
python3 "$T/server.py" "$LOG" & SRV=$!
for i in $(seq 50); do [ -e "$LOG.ready" ] && break; sleep 0.1; done

pl() { echo "{\"hookEventName\":\"$1\",\"conversationId\":\"c1\",\"cwd\":\"/tmp\",\"toolCall\":{\"id\":\"t\",\"name\":\"$2\",\"args\":{\"CommandLine\":\"$3\"}}}"; }

# 2. watch-only: PreToolUse is an event, reply is ask
chk "watch: PreToolUse -> ask" "$(pl PreToolUse run_command allow | "$H" --agent antigravity PreToolUse)" '{"decision":"ask"}'
grep -q "kind=event agent=antigravity event=PreToolUse tool=run_command" "$LOG"; chk "watch: delivered as event, agent=antigravity" "$?" "0"
chk "watch: PostToolUse -> {}" "$(pl PostToolUse run_command x | "$H" --agent antigravity PostToolUse)" '{}'
chk "watch: SessionStart -> {}" "$(echo '{"hookEventName":"SessionStart","conversationId":"c1"}' | "$H" --agent antigravity SessionStart)" '{}'
# event name from the command line when the payload lacks hookEventName
echo '{"conversationId":"c9"}' | "$H" --agent antigravity PreInvocation >/dev/null
grep -q "event=PreInvocation" "$LOG"; chk "arg event name injected when payload lacks it" "$?" "0"

# 3. approvals: gated tool waits and relays the decision; ungated tool does not wait
chk "approve: allow" "$(pl PreToolUse run_command allow | "$H" --agent antigravity --approve PreToolUse)" '{"decision":"allow"}'
chk "approve: always -> allow" "$(pl PreToolUse run_command always | "$H" --agent antigravity --approve PreToolUse)" '{"decision":"allow"}'
chk "approve: deny" "$(pl PreToolUse run_command deny | "$H" --agent antigravity --approve PreToolUse)" '{"decision":"deny","reason":"Denied from Pengu"}'
grep -q "kind=permission agent=antigravity event=PreToolUse tool=run_command cmd=deny" "$LOG"; chk "approve: delivered as permission" "$?" "0"
chk "approve: server hangs up with no decision -> ask" "$(pl PreToolUse run_command release | "$H" --agent antigravity --approve PreToolUse)" '{"decision":"ask"}'
S=$(date +%s)
chk "approve: ungated tool is an event (ask, no wait)" "$(pl PreToolUse view_file deny | "$H" --agent antigravity --approve PreToolUse)" '{"decision":"ask"}'
grep -q "kind=event agent=antigravity event=PreToolUse tool=view_file" "$LOG"; chk "approve: ungated delivered as event" "$?" "0"
chk "approve: not gated without --approve" "$(pl PreToolUse run_command deny | "$H" --agent antigravity PreToolUse)" '{"decision":"ask"}'
grep -q "kind=event .*tool=run_command cmd=deny" "$LOG"; chk "no --approve: event even for run_command" "$?" "0"

[ $fail -eq 0 ] && echo "PASS" || { echo "FAILED"; exit 1; }
