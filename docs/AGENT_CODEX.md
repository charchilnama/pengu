# Pengu x OpenAI Codex CLI

Status (28 Nov 2026): built and unit-tested with hand-written fixtures. NOT yet run against a live Codex.
Research target: codex-cli 0.152.0 (`~/.local/bin/codex`), docs at developers.openai.com/codex/hooks (redirects to learn.chatgpt.com/docs/hooks).

## What Codex hooks support

- Hooks are ON by default. `[features] hooks = false` in config.toml turns them off (`codex_hooks` is a deprecated alias). Enterprise `requirements.toml` can force them off.
- Sources: user `$CODEX_HOME/hooks.json` (default `~/.codex/hooks.json`), trusted-project `.codex/hooks.json`, system `/etc/codex/hooks.json`, plugins, managed `requirements.toml`, and inline `[hooks]` in config.toml. Pengu only edits the user `hooks.json`.
- Shape is the same as Claude's: event -> list of groups `{matcher?, hooks:[{type:"command", command, timeout (SECONDS), statusMessage?, async?, commandWindows?}]}`. `matcher` is a regex; `""`/`*`/absent matches all.
- Events: SessionStart, SessionEnd, UserPromptSubmit, PreToolUse, PermissionRequest, PostToolUse, Stop, Interrupt, SubagentStart, SubagentStop, PreCompact, PostCompact, PreModelRequest, PostModelRequest. There is NO Notification, StopFailure or PostToolUseFailure event, so a Codex error/failed tool has no hook (the card cannot show an error state from hooks alone).
- Timeouts: seconds, default 600; SessionEnd and Interrupt default 1, max 3.
- **Permission approval from Pengu IS possible.** `PermissionRequest` fires when Codex is about to show its own approval prompt. A hook that prints `{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}` approves; `{"behavior":"deny","message":"..."}` denies (any deny wins across hooks); printing nothing falls back to Codex's normal prompt. `updatedInput`, `updatedPermissions`, `interrupt` are reserved and FAIL CLOSED, so Pengu never emits them: there is no "Always" button for Codex (stdin has no `permission_suggestions`).
- PreToolUse can deny/rewrite but cannot `ask`; Pengu does not use it to block.
- **Trust.** Non-managed hooks must be reviewed before they run; trust is stored per hook in config.toml as `[hooks.state."<hooks.json path>:<event_snake>:<groupIdx>:<handlerIdx>"] trusted_hash = "sha256:..."` (confirmed from the user's real config: e.g. `.../hooks.json:post_tool_use:0:0`). The user reviews with `/hooks` in the Codex CLI; `--dangerously-bypass-hook-trust` skips it for one run. A changed hook needs re-review. The hash algorithm is Codex's and is undocumented; I tried reproducing the two existing hashes from several canonical-JSON guesses and could not, so **Pengu does not write config.toml**. After installing, the user must open `/hooks` in Codex and trust the Pengu entries, otherwise they do not run.

## stdin payloads (hand-written from the docs; not recorded)

Common to every event: `session_id, transcript_path, cwd, hook_event_name, model` (+ `permission_mode` on several).

| Event | Extra fields | Pengu mapping |
|---|---|---|
| SessionStart | source (startup/resume/clear/compact/fork) | session appears |
| UserPromptSubmit | turn_id, prompt | working + last prompt |
| PreToolUse | turn_id, tool_name, tool_use_id, tool_input | step + typing reaction |
| PermissionRequest | turn_id, tool_name, tool_input (.description) | card; reply via helper stdout |
| PostToolUse | turn_id, tool_name, tool_use_id, tool_input, tool_response | step (if no Pre) / dismisses a stale card |
| Stop | turn_id, stop_hook_active, last_assistant_message | finished + message + celebrate |
| Interrupt | turn_id | idle |
| SessionEnd | reason | session removed |

Key names already match Claude's, so the router consumes them as they are. The one real difference: the edit tool is `apply_patch` with `tool_input.command` = the patch text. `CodexPayloadAdapter.normalise` rewrites it to `Edit` (or `Write` for a single "Add File", with `content` so a diff shows) plus `file_path` from the `*** Update File:` header; the original name is kept in `pengu_env.codex_tool_name`. Shell is `Bash`; MCP tools are `mcp__server__tool` (same as the router expects).

Not installed on purpose: SubagentStart/Stop, Pre/PostCompact, Pre/PostModelRequest (one helper spawn per event for nothing the card shows).

## Install flow

`CodexInstaller` mirrors `HookInstaller`: `report()` -> `preview(.install|.uninstall)` (nothing written) -> user confirms -> `apply(preview)` (copies the helper to the shared stable path, dated `hooks.json.bak-<time>` backup, atomic write; refuses with `.changed` if hooks.json changed since the preview; refuses unreadable/invalid JSON or odd `hooks` types). Entries are `"<~/Library/Application Support/Pengu/bin/pengu-hook>" --agent codex`, marked by the `pengu-hook` substring. Pengu groups are APPENDED after the user's, so existing trust keys (`post_tool_use:0:0`) keep their index; a re-install that changes nothing writes nothing. The user's impeccable hook is preserved (semantically identical JSON; the file is re-serialised with sorted keys, so key order and whitespace may change, same as the Claude installer). `Report` = status (notConnected/connected/needsUpdate), settingsExists, `hooksDisabledInConfig` (read-only look at `[features]`), `unreviewedCount` (Pengu entries with no `trusted_hash` record yet: show "open /hooks in Codex and trust Pengu"). Presence only: a changed hash is not detected.

## What was recorded vs hand-written

- Recorded/real: the user's `~/.codex/hooks.json` (used verbatim as the preservation fixture) and the shape of `[hooks.state]` keys in `~/.codex/config.toml`.
- Hand-written from the docs: every payload fixture, the permission reply format. I did NOT run Codex: `codex exec` needs the ChatGPT login, and copying `auth.json` into a throwaway CODEX_HOME risks a token refresh invalidating the user's real session.

## Not verified live

1. That the payloads look exactly as documented in 0.152.0 (e.g. `tool_input` for `apply_patch` being `{command: patch}`; Bash tool name).
2. That `PermissionRequest` fires for the user's approval mode and that allow/deny from the helper is honoured (docs say yes). The helper waits up to 115 s; the installed timeout is 120 s.
3. The trust flow: that appending Pengu entries leaves the impeccable trust intact and `/hooks` lists the new ones.
4. `Interrupt`/`SessionEnd` with a 2 s timeout (helper waits <= 0.3 s for an ack).
5. Codex Desktop app vs CLI: assumed to read the same hooks.json; terminal-jump `pengu_env` (tty, term program) is only populated for the CLI.

## Risks

- Untrusted hooks silently do nothing until reviewed: the UI must say so.
- Inline `[hooks]` in config.toml or project `.codex/hooks.json` are not touched; a duplicate Pengu entry there would double-fire.
- `commandWindows` is not set: Windows is out of scope.
- No error state: Codex errors are invisible to hooks (no StopFailure).
- Coucou-style conflict: if another tool also answers PermissionRequest, any deny wins.
