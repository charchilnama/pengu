#!/bin/bash
# Codex integration tests: installer/hooks.json/adapter (temp dirs), adapter -> real router, and the real
# pengu-hook helper with --agent codex against the stub transport server. Never touches ~/.codex or ~/.claude.
set -u
cd "$(dirname "$0")/.."
T="$(mktemp -d /tmp/pengu-codex.XXXXXX)"
export PENGU_SOCKET="$T/s.sock"
LOG="$T/log"; : > "$LOG"
fail=0; SRV=""
cleanup() { [ -n "$SRV" ] && kill "$SRV" 2>/dev/null; rm -rf "$T"; }
trap cleanup EXIT
chk() { if [ "$2" == "$3" ]; then echo "ok   $1"; else echo "FAIL $1"; echo "  want: $3"; echo "  got:  $2"; fail=1; fi; }
A=Sources/Pengu/Agents
C=$A/Codex

echo "== installer + hooks file + adapter"
swiftc -swift-version 6 -parse-as-library -o "$T/ct" $A/ClaudeSettingsFile.swift $A/HookInstaller.swift $A/HookTimeouts.swift \
  $C/CodexHooksFile.swift $C/CodexConfigToml.swift $C/CodexInstaller.swift $C/CodexPayloadAdapter.swift Tests/CodexTests.swift || { echo "FAIL build"; exit 1; }
"$T/ct" || fail=1

echo "== adapter -> router"
swiftc -O -swift-version 5 -parse-as-library -o "$T/cr" Tests/CodexRouterTests.swift $C/CodexPayloadAdapter.swift \
  $A/AgentContract.swift $A/DiffEngine.swift $A/AgentEventRouter.swift $A/SessionStore.swift $A/SessionScreen.swift $A/AskQuestion.swift $A/TerminalJump.swift $A/Antigravity/AntigravityAdapter.swift \
  Sources/Pengu/Brain/ReactionPolicy.swift Sources/Pengu/Support/PenguLog.swift \
  Sources/Pengu/Recap/RecapLogic.swift Sources/Pengu/Recap/RecapRecorder.swift || { echo "FAIL build router"; exit 1; }
"$T/cr" || fail=1

echo "== pengu-hook --agent codex"
swiftc -swift-version 6 -O -o "$T/pengu-hook" Sources/PenguHook/main.swift || { echo "FAIL build hook"; exit 1; }
swiftc -swift-version 6 -parse-as-library -o "$T/server" $A/HookServer.swift $A/HookTimeouts.swift $A/AgentContract.swift $A/DiffEngine.swift \
  Tests/HookTransportTestServer.swift || { echo "FAIL build server"; exit 1; }
H="$T/pengu-hook"
"$T/server" "$LOG" & SRV=$!
for i in $(seq 50); do [ -e "$LOG.ready" ] && [ -S "$PENGU_SOCKET" ] && break; sleep 0.1; done
echo '{"hook_event_name":"PreToolUse","session_id":"s1","cwd":"/tmp","tool_name":"Bash","tool_input":{"command":"ls"}}' | "$H" --agent codex
echo '{"hook_event_name":"PreToolUse","session_id":"s1","cwd":"/tmp"}' | "$H"
echo '{"hook_event_name":"PreToolUse","session_id":"s1","cwd":"/tmp"}' | "$H" --agent 'bad value!'
echo '{"hook_event_name":"PreToolUse","session_id":"s1","cwd":"/tmp"}' | "$H" --agent
sleep 0.5
chk "agent codex tagged" "$(grep -c 'event=PreToolUse agent=codex' "$LOG")" "1"
chk "default agent claude (3 untagged/invalid)" "$(grep -c 'event=PreToolUse agent=claude' "$LOG")" "3"
SUG='[{"type":"addRules","rules":[{"toolName":"Bash","ruleContent":"ls:*"}],"behavior":"allow","destination":"localSettings"}]'
perm() { echo "{\"hook_event_name\":\"PermissionRequest\",\"tool_name\":\"Bash\",\"tool_input\":{\"command\":\"$1\"},\"permission_suggestions\":$SUG}" | "$H" --agent codex; }
chk "codex allow" "$(perm allow)" '{"hookSpecificOutput":{"decision":{"behavior":"allow"},"hookEventName":"PermissionRequest"}}'
chk "codex deny" "$(perm deny)" '{"hookSpecificOutput":{"decision":{"behavior":"deny","message":"Denied from Pengu"},"hookEventName":"PermissionRequest"}}'
chk "codex always = plain allow (no updatedPermissions)" "$(perm always)" '{"hookSpecificOutput":{"decision":{"behavior":"allow"},"hookEventName":"PermissionRequest"}}'
OUT=$(perm release); RC=$?; chk "codex release: no stdout" "$OUT" ""; chk "codex release: exit 0" "$RC" "0"

[ $fail -eq 0 ] && echo "PASS" || { echo "FAILED"; exit 1; }
