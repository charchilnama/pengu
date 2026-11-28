# Pengu x Antigravity CLI (`agy`)

Status: built and unit-tested offline (28 Nov 2026). **Not verified live**: no real `agy` session was run, so
no hook payload was ever recorded. Everything about payloads comes from agy's own bundled documentation
(extracted from the binary, `agy` 1.5.8 at `~/.local/bin/agy`) and from the Coucou relay that already runs
against the same agy on this Mac.

## What agy really supports
agy has a hook mechanism: **`hooks.json`**, the same file the TUI `/hooks` command edits.
- User/global file: `~/.gemini/config/hooks.json` (shared by the TUI, the Antigravity app and the backend; the
  `/hooks` command used to write `~/.gemini/antigravity-cli/hooks.json` and was fixed to use this one).
- Workspace file: `<workspace>/.agents/hooks.json` (loaded after the folder is trusted); plugins ship their own.
  Pengu only touches the global file.
- Format: `{ "<hook name>": { "enabled"?: bool, "<Event>": [...] } }`. Every top-level key is a named hook; hooks
  for the same event from different names are merged and run **sequentially and synchronously** (they block the
  agent loop). Handler: `{"type":"command","command":"...","timeout":<s>}`, run with `sh -c`, default timeout 30 s,
  cwd = the folder holding `hooks.json`. Only `type: command` exists.
- Events: `SessionStart`, `PreToolUse`, `PostToolUse`, `PreInvocation`, `PostInvocation`, `Stop`.
  `SessionStart`, `PreInvocation`, `PostInvocation`, `Stop` are flat lists of handlers;
  `PreToolUse`/`PostToolUse` are `[{ "matcher": "<regex or *>", "hooks": [handlers] }]` (matcher = tool name,
  lowercased step type, e.g. `run_command`).
- There is **no SessionEnd, no "prompt submitted" event, no Notification event, no PermissionRequest event.**

### Payload (stdin, camelCase) and reply (stdout)
| Event | Extra stdin fields (besides conversationId, workspacePaths, transcriptPath, artifactDirectoryPath, modelName, lastUserInput, hookEventName, cwd) | Reply Pengu sends |
|---|---|---|
| SessionStart | none | `{}` |
| PreInvocation | `invocationNum`, `initialNumSteps`. Fires before **every** model call | `{}` |
| PreToolUse | `toolCall{id,name,args}`, `stepIdx` | `{"decision":"ask"}` (watch) or `allow` / `deny`(+`reason`) (approvals) |
| PostToolUse | `toolCall{id,name,args}`, `stepIdx`, `error` (only when the tool failed) | `{}` |
| Stop | `executionNum`, `terminationReason` (NO_TOOL_CALL, MAX_INVOCATIONS, ERROR, USER_CANCELED, ...), `error`, `fullyIdle`, `continuationActive` | `{}` (only `decision:"continue"` blocks a stop) |
`hookEventName`, `cwd` and `toolCall.id` exist since agy 1.5.4. PreToolUse decisions: `allow`, `deny`, `ask`, `force_ask`
(+ `reason`, `permissionOverrides`, `overwrite`). The Coucou relay notes that agy treats `{}` on PreToolUse as a
denial, so Pengu always prints a decision there (`ask` keeps agy's own prompt and the user's Always Allow).

### Can Pengu approve / deny from the card? Partly, and only as an opt-in.
agy has no permission-request hook. `PreToolUse` fires for **every** tool call, whether or not agy would have
asked the user, and Pengu cannot tell which. So an approval card means Pengu *gates* the tool itself:
- Pengu Allow = `allow` (agy runs the tool without its own prompt), Deny = `deny` (hard block with a reason).
  "Always" is just allow (agy has no suggestion list to forward; `permissionOverrides` is not used).
- It would also ask for calls agy would have auto-run (accept-edits / auto mode / `--dangerously-skip-permissions`).
- If Pengu is not running, or the card is released ("answer in terminal"), the helper prints `ask` and agy prompts
  itself. A card left unanswered blocks that agy turn until the helper gives up (115 s, hook timeout 125 s).
- Only these tools are gated: `run_command`, `write_to_file`, `replace_file_content`,
  `multi_replace_file_content`, `edit_file`, `write_file` (last three names are guesses). Everything else is
  watch-only.
Default is **watch-only** (`approvals: false`). Approvals need `AntigravityInstaller(approvals: true)`.
Also not available: `AskUserQuestion`-style answering (agy's `ask_question` tool is not intercepted).

## What Pengu does with it
| agy | Pengu (router vocabulary) |
|---|---|
| SessionStart | SessionStart (session card appears) |
| first PreInvocation after a Stop | UserPromptSubmit, prompt = `lastUserInput` |
| further PreInvocations in the same turn | dropped (not a new prompt) |
| PreToolUse | PreToolUse step; tool mapped (`run_command`->Bash `command`, `write_to_file`->Write, `replace_file_content`->Edit, `multi_replace_file_content`->MultiEdit, `view_file`->Read, `grep_search`->Grep, ...) so the step titles and diffs reuse the Claude code |
| PostToolUse (+`error`) | PostToolUse / PostToolUseFailure |
| Stop NO_TOOL_CALL (etc.) / ERROR / USER_CANCELED | Stop (finished) / StopFailure (error) / Interrupt (idle) |
| PostInvocation | not installed |
Limits: no session end (a finished session stays until Pengu prunes it); no final assistant message (it is only in
`transcriptPath`, format not parsed); a turn is detected statelessly in the app (Pengu restarted mid-turn is fine).
`session_id` = `conversationId`. `pengu_env.agent` = `antigravity`.

## Install flow (same as the Claude installer)
`AntigravityInstaller.preview(.install)` computes the merged file and a diff, writes nothing. `apply` copies the
helper to `~/Library/Application Support/Pengu/bin/pengu-hook`, then writes `hooks.json` with a dated backup
(`hooks.json.bak-YYYYMMDD-HHMMSS`) via `ClaudeSettingsFile.write`, and refuses if the file changed since the preview.
Pengu owns one hook named `pengu` (SessionStart, PreInvocation, PreToolUse `*`, PostToolUse `*`, Stop, each
`"<helper>" --agent antigravity [--approve] <Event>`, timeout 10 s; 125 s for PreToolUse with approvals). Entries are
recognised by `pengu-hook` in the command. Install strips old Pengu handlers first (idempotent, path or approvals
changes become `needsUpdate`), uninstall removes only handlers containing `pengu-hook`. Every other hook (for
example `coucou`, which is installed on this Mac), unknown keys and `enabled` flags are kept. An unreadable or
wrongly shaped file is refused, never replaced. `Report` adds `coucouPresent`, `disabled` (our entry has
`enabled:false`), `approvalsEnabled`.

## Fixtures
| Fixture | Source |
|---|---|
| Hook payloads in `Tests/AntigravityTests.swift` | **Hand-written** from agy's bundled docs. Not recorded. |
| `hooks.json` layouts (incl. a copy of Coucou's real layout) | Coucou's shape is real (`~/.gemini/config/hooks.json`, read only); the rest is hand-written |
| Installed file shape | Checked once with `agy plugin validate` on a temp plugin folder holding the generated `hooks.json` (HOME = throwaway dir): "hooks 1, Validation passed". This validates the spec shape, not a live hook run |
| Helper transport | Real `pengu-hook` binary against a python stub socket (`Tests/test-antigravity.sh`) |

## NOT verified live (do before trusting)
1. A real agy run firing the hooks: `hookEventName` spelling in the payload, `toolCall.args` key names beyond
   `CommandLine` / `TargetFile` / `CodeContent` / `TargetContent` / `ReplacementContent` / `ReplacementChunks`
   (others are tolerant guesses), the tool names `edit_file` / `write_file`.
2. That `{"decision":"ask"}` on PreToolUse leaves agy's normal prompt and Always Allow behaviour unchanged.
3. That `allow` from a hook skips the prompt and `deny` blocks, and how multiple hooks (Coucou + Pengu both on
   PreToolUse) combine. Do not run Coucou approvals and Pengu approvals together.
4. That `sh -c` hooks inherit `TERM_PROGRAM` / a tty so "Open terminal" works (helper reads them from env).
5. `-p` / `--output-format stream-json` runs: unknown whether hooks fire (presumably yes, same loop).

## Risks
- Hooks are synchronous: each event adds up to 0.3 s when Pengu is running but slow; instant when it is away.
- Approval mode changes agy's permission behaviour (see above); default off for that reason.
- `hooks.json` is shared with the Antigravity app and the backend, so Pengu's handlers run in those too
  (they all call the same helper; harmless but visible). agy's own guardrails treat edits to `hooks.json` as
  sensitive: only the in-app preview/confirm flow should write it.
- No SessionEnd: stale sessions rely on the store's pruning.
