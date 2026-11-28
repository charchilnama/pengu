# Agent notes

## Status line (`HookMessage.Kind.statusLine`): forwarded, unused

**What exists.** `pengu-hook --statusline` reads the JSON that Claude Code pipes to a `statusLine` command, adds
`pengu_env`, and sends it to the socket as `pengu_kind: "statusLine"`. `HookServer` acks it and the router drops it
(`AgentEventRouter`: `case .statusLine: break`). Nothing in the installer writes a `statusLine` entry, so today no
status line data arrives unless the user wired `pengu-hook --statusline` into settings by hand.

**What it carries** (Claude Code's status line input, from the Claude Code docs; not yet captured from a live session,
so verify field names with one real capture before building): `session_id`, `cwd`, `model.display_name`,
`workspace.current_dir`, `cost.total_cost_usd` / `total_duration_ms`, `context_window` usage, and, on subscription
plans, `rate_limits` with the 5-hour and 7-day windows (used percentage and reset time). It is sent after each
assistant message, so it is a heartbeat of about one message, not a stream.

**Proposal (plan usage, one short card line).**
1. Router: on `.statusLine`, parse `rate_limits` into a small `PlanUsage` value (five-hour %, seven-day %, reset times,
   `updatedAt`) held in `SessionStore`, ignoring payloads without it. No new socket traffic.
2. UI (the lead's side): a muted line in the Agents panel ("Claude plan: 62 % of 5 h, resets 14:10"), and an optional
   one-time Pengu nudge ("tired" reaction) when a window passes 90 %. Show nothing when the data is older than 15 minutes.
3. Install: `statusLine` holds ONE command, so Pengu must never overwrite the user's own. Offer it only when none is set,
   or chain it (`pengu-hook --statusline --then "<their command>"`, relaying their output) through the same preview,
   confirm and backup flow as hooks. Uninstall removes only what Pengu added.
4. Privacy: keep only the usage numbers; do not store cost or cwd from this message.

## Where the Claude config lives

`HookInstaller.standard()` uses `$CLAUDE_CONFIG_DIR/settings.json` when that variable is set and non-empty, else
`~/.claude/settings.json`. A GUI app does not inherit the shell environment, so the variable only applies when Pengu is
launched with it (for example `CLAUDE_CONFIG_DIR=/path open -a Pengu`); `launchctl getenv` is not consulted. The setup
window shows the resulting settings path, so a mismatch with where Claude Code really reads is visible.

## Hook timeouts

All in `Sources/Pengu/Agents/HookTimeouts.swift`: server 114 s < helper 115 s < agent 120 s for permissions, and
120 s < 125 s < 130 s for `--ask` questions. `pengu-hook` is a separate target and keeps copies of the two helper values
(a shared file needs a `project.yml` change); `Tests/test-hook-transport.sh` fails if they drift. Test-only overrides:
`PENGU_PERMISSION_TIMEOUT` / `PENGU_QUESTION_TIMEOUT` (server) and `PENGU_PERMISSION_WAIT` / `PENGU_QUESTION_WAIT` (helper).

## Uninstall and the helper copy

After a successful uninstall from any of the three installers, `HelperCleanup` removes
`~/Library/Application Support/Pengu/bin/pengu-hook` only if none of Claude `settings.json`, Codex `hooks.json` and
Antigravity `hooks.json` still contains a `pengu-hook` command (a present but unreadable file counts as "still used").

## Duplicate firing (read only)

`CodexInstaller.Report.duplicateSources` lists inline `[hooks]` in `config.toml` and `/etc/codex/hooks.json` entries that
also call `pengu-hook`; `AntigravityInstaller.Report.duplicateSources` lists the legacy
`~/.gemini/antigravity-cli/hooks.json`. Project files (`.codex/hooks.json`, `<ws>/.agents/hooks.json`) are not scanned.
Pengu never writes to any of them.
