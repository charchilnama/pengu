#!/bin/bash
# Builds pengu-hook + HookServer (with a stub handler) and checks the transport end to end.
# Uses a temp socket via PENGU_SOCKET; never touches ~/.claude or the real Pengu socket.
set -u
cd "$(dirname "$0")/.."
T="$(mktemp -d /tmp/pengu-ht.XXXXXX)"
export PENGU_SOCKET="$T/s.sock"
LOG="$T/log"; : > "$LOG"
fail=0
SRV=""
cleanup() { [ -n "$SRV" ] && kill "$SRV" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT
chk() { if [ "$2" == "$3" ]; then echo "ok   $1"; else echo "FAIL $1"; echo "  want: $3"; echo "  got:  $2"; fail=1; fi; }

swiftc -swift-version 6 -O -o "$T/pengu-hook" Sources/PenguHook/main.swift || { echo "FAIL build hook"; exit 1; }
swiftc -swift-version 6 -parse-as-library -o "$T/server" Sources/Pengu/Agents/HookServer.swift Sources/Pengu/Agents/HookTimeouts.swift \
  Sources/Pengu/Agents/AgentContract.swift Sources/Pengu/Agents/DiffEngine.swift \
  Tests/HookTransportTestServer.swift || { echo "FAIL build server"; exit 1; }
H="$T/pengu-hook"

# 1. app not running: silent, fast, exit 0
S=$(date +%s)
OUT=$(echo '{"hook_event_name":"Stop","session_id":"x"}' | "$H"); RC=$?
chk "no app: exit 0" "$RC" "0"; chk "no app: no output" "$OUT" ""
chk "no app: fast" "$(( $(date +%s) - S < 2 ))" "1"

"$T/server" "$LOG" & SRV=$!
for i in $(seq 50); do [ -e "$LOG.ready" ] && [ -S "$PENGU_SOCKET" ] && break; sleep 0.1; done
chk "socket mode 0600" "$(stat -f %Lp "$PENGU_SOCKET")" "600"

# 2. event round trip
OUT=$(echo '{"hook_event_name":"PreToolUse","session_id":"s1","cwd":"/tmp"}' | TERM_PROGRAM=iTerm.app "$H"); RC=$?
chk "event: exit 0" "$RC" "0"; chk "event: no stdout" "$OUT" ""
sleep 0.3; grep -q "msg kind=event event=PreToolUse agent=claude" "$LOG"; chk "event: delivered with pengu_env" "$?" "0"
OUT=$(echo '{"rate_limits":{}}' | "$H" --statusline); chk "statusline: no stdout" "$OUT" ""
sleep 0.2; grep -q "msg kind=statusLine" "$LOG"; chk "statusline: delivered" "$?" "0"

# 3. permission
SUG='[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"ls:*"}],"behavior":"allow","destination":"localSettings"}]'
SUGS='[{"behavior":"allow","destination":"localSettings","rules":[{"ruleContent":"ls:*","toolName":"Bash"}],"type":"addRules"}]'  # sorted keys
perm() { echo "{\"hook_event_name\":\"PermissionRequest\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"$1\"},\"permission_suggestions\":$SUG}" | "$H"; }
chk "permission allow" "$(perm allow)" '{"hookSpecificOutput":{"decision":{"behavior":"allow"},"hookEventName":"PermissionRequest"}}'
chk "permission deny" "$(perm deny)" '{"hookSpecificOutput":{"decision":{"behavior":"deny","message":"Denied from Pengu"},"hookEventName":"PermissionRequest"}}'
chk "permission always" "$(perm always)" "{\"hookSpecificOutput\":{\"decision\":{\"behavior\":\"allow\",\"updatedPermissions\":$SUGS},\"hookEventName\":\"PermissionRequest\"}}"
OUT=$(perm release); RC=$?; chk "release: no stdout" "$OUT" ""; chk "release: exit 0" "$RC" "0"

# 4. question
Q='{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Which?","options":[{"label":"A"},{"label":"B"}]}]}}'
chk "question answers" "$(echo "$Q" | "$H" --ask)" '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","updatedInput":{"answers":{"Which?":"A, B"},"questions":[{"options":[{"label":"A"},{"label":"B"}],"question":"Which?"}]}}}'
OUT=$(echo '{"tool_name":"Bash","tool_input":{}}' | "$H" --ask); chk "ask ignores other tools" "$OUT" ""

# 5. helper disappears while held -> abandoned
: > "$LOG"
echo '{"hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"hold"}}' | "$H" & HP=$!
sleep 0.7; kill "$HP"; wait "$HP" 2>/dev/null; sleep 0.5
grep -q "holding waiting=true" "$LOG"; chk "held: waiting" "$?" "0"
grep -q "^abandoned" "$LOG"; chk "held: abandoned on helper exit" "$?" "0"

# 6. oversize + garbage input: silent, exit 0, server survives
OUT=$(head -c 1200000 /dev/zero | tr '\0' 'a' | "$H"); RC=$?; chk "oversize stdin: silent" "$OUT$RC" "0"
OUT=$(echo 'not json' | "$H"); RC=$?; chk "garbage stdin: silent" "$OUT$RC" "0"
OUT=$( (printf '{"hook_event_name":"X","big":"'; head -c 1100000 /dev/zero | tr '\0' 'a'; printf '"}') | "$H"); RC=$?; chk "oversize json: silent" "$OUT$RC" "0"
python3 -c "
import socket,sys
s=socket.socket(socket.AF_UNIX); s.connect('$PENGU_SOCKET'); s.sendall(b'x'*1200000)" 2>/dev/null
chk "server alive after oversize raw" "$(echo '{"hook_event_name":"Stop"}' | "$H"; kill -0 $SRV && echo up)" "up"

# 7. timeouts. Values: server 114 < helper 115 < agent 120 (permission); 120 < 125 < 130 (question).
#    HookTimeouts.swift is the source; pengu-hook keeps copies (separate target), so check they agree.
HT=Sources/Pengu/Agents/HookTimeouts.swift
num() { grep -E "$2" "$1" | head -1 | grep -oE '[0-9]+' | tail -1; }
chk "helper permission wait == HookTimeouts.helperPermission" "$(grep -oE 'PENGU_PERMISSION_WAIT", [0-9]+' Sources/PenguHook/main.swift | grep -oE '[0-9]+$')" "$(num $HT 'helperPermission:')"
chk "helper question wait == HookTimeouts.helperQuestion" "$(grep -oE 'PENGU_QUESTION_WAIT", [0-9]+' Sources/PenguHook/main.swift | grep -oE '[0-9]+$')" "$(num $HT 'helperQuestion:')"
chk "server < helper < agent (permission)" "$(( $(num $HT 'serverPermission:') < $(num $HT 'helperPermission:') && $(num $HT 'helperPermission:') < $(num $HT 'agentPermission ') ))" "1"
chk "server < helper < agent (question)" "$(( $(num $HT 'serverQuestion:') < $(num $HT 'helperQuestion:') && $(num $HT 'helperQuestion:') < $(num $HT 'agentQuestion ') ))" "1"
now() { perl -MTime::HiRes=time -e 'printf "%d", time*1000'; }
PERM='{"hook_event_name":"PermissionRequest","tool_name":"Bash","tool_input":{"command":"hold"}}'
AGY='{"hookEventName":"PreToolUse","conversationId":"c","toolCall":{"name":"run_command","args":{"CommandLine":"hold"}}}'
QST='{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":{"hold":true,"questions":[{"question":"Which?","options":[{"label":"A"}]}]}}'
inrange() { [ "$1" -ge "$2" ] && [ "$1" -le "$3" ] && echo 1 || echo "0 ($1 ms)"; }

# 7a. helper gives up first (server keeps holding, default 114 s): nothing printed for Claude/Codex, ask for agy.
export PENGU_PERMISSION_WAIT=1 PENGU_QUESTION_WAIT=1
S=$(now); OUT=$(echo "$PERM" | "$H"); RC=$?; E=$(( $(now) - S ))
chk "helper timeout: claude prints nothing, exit 0" "$OUT$RC" "0"; chk "helper timeout: claude returns after ~1 s" "$(inrange $E 900 3000)" "1"
S=$(now); OUT=$(echo "$PERM" | "$H" --agent codex); RC=$?; E=$(( $(now) - S ))
chk "helper timeout: codex prints nothing, exit 0" "$OUT$RC" "0"; chk "helper timeout: codex returns after ~1 s" "$(inrange $E 900 3000)" "1"
S=$(now); OUT=$(echo "$AGY" | "$H" --agent antigravity --approve PreToolUse); RC=$?; E=$(( $(now) - S ))
chk "helper timeout: agy prints ask" "$OUT" '{"decision":"ask"}'; chk "helper timeout: agy exit 0 after ~1 s" "$RC$(inrange $E 900 3000)" "01"
S=$(now); OUT=$(echo "$QST" | "$H" --ask); RC=$?; E=$(( $(now) - S ))
chk "helper timeout: question prints nothing" "$OUT$RC" "0"; chk "helper timeout: question returns after ~1 s" "$(inrange $E 900 3000)" "1"
unset PENGU_PERMISSION_WAIT PENGU_QUESTION_WAIT
sleep 0.3

# 7b. server gives up first (own copy of the server with 1 s timeouts; helper would wait 115 s): the request is
#     released (connection closed, handler told "abandoned") and the helper exits at once with the same fallbacks.
kill "$SRV" 2>/dev/null; wait "$SRV" 2>/dev/null; rm -f "$LOG.ready" "$PENGU_SOCKET"; : > "$LOG"
PENGU_PERMISSION_TIMEOUT=1 PENGU_QUESTION_TIMEOUT=1 "$T/server" "$LOG" & SRV=$!
for i in $(seq 50); do [ -e "$LOG.ready" ] && [ -S "$PENGU_SOCKET" ] && break; sleep 0.1; done
S=$(now); OUT=$(echo "$PERM" | "$H"); RC=$?; E=$(( $(now) - S ))
chk "server timeout: helper released, prints nothing" "$OUT$RC" "0"; chk "server timeout: ~1 s, not 115 s" "$(inrange $E 900 3500)" "1"
grep -q "holding waiting=true" "$LOG"; chk "server timeout: request was held" "$?" "0"
chk "server timeout: handler told abandoned" "$(grep -c '^abandoned' "$LOG")" "1"
S=$(now); OUT=$(echo "$AGY" | "$H" --agent antigravity --approve PreToolUse); E=$(( $(now) - S ))
chk "server timeout: agy gets ask" "$OUT" '{"decision":"ask"}'; chk "server timeout: agy ~1 s" "$(inrange $E 900 3500)" "1"
S=$(now); OUT=$(echo "$QST" | "$H" --ask); RC=$?; E=$(( $(now) - S ))
chk "server timeout: question released" "$OUT$RC" "0"; chk "server timeout: question ~1 s" "$(inrange $E 900 3500)" "1"
chk "server timeout: all three abandoned" "$(grep -c '^abandoned' "$LOG")" "3"
chk "server alive after timeouts" "$(echo '{"hook_event_name":"Stop"}' | "$H"; kill -0 $SRV && echo up)" "up"

[ $fail -eq 0 ] && echo "PASS" || { echo "FAILED"; exit 1; }
