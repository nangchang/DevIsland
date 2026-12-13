# Hook Providers

DevIsland supports Claude Code, Codex CLI, and Gemini CLI through the same bridge architecture.

## Quick Reference

| CLI Agent | Config File | Approval Event | Lifecycle Events |
|---|---|---|---|
| Claude Code | `~/.claude/settings.json` | `PermissionRequest` | `SessionStart`, `SessionEnd`, `PreToolUse`, `PostToolUse`, `PostToolUseFailure`, `Notification`, `Stop`, `SubagentStop` |
| Codex CLI | `~/.codex/hooks.json` + `config.toml` | `PermissionRequest` | `SessionStart`, `PreToolUse`, `PostToolUse`, `Stop`, `SubagentStart`, `SubagentStop` |
| Gemini CLI | `~/.gemini/settings.json` | `BeforeTool` | `SessionStart`, `SessionEnd`, `AfterAgent`, `Notification` |
| Antigravity CLI | `~/.gemini/config/hooks.json` | `PreToolUse` | `SessionStart`, `PreInvocation`, `PostInvocation`, `PostToolUse`, `Stop` |

The bridge supports an explicit source flag:

```bash
devisland-bridge.sh --source claude
devisland-bridge.sh --source codex
devisland-bridge.sh --source gemini
devisland-bridge.sh --source antigravity
```

If omitted, source is inferred from `hook_event_name`, payload shape, and terminal metadata.

## Claude Code

Config file: `~/.claude/settings.json` or project-local `.claude/settings.json`.

Claude Code may block security-sensitive operations in Auto Mode before DevIsland sees the event. If the user sees “Denied by auto-mode classifier”, that is a Claude restriction; use interactive mode.

DevIsland uses `PermissionRequest` for standard tool approval. `PostToolUse` is audit/replay tracking for successful tool completion, and `PostToolUseFailure` is the failure signal used for error sound feedback. Claude `PreToolUse` is mostly status tracking, but selected tools such as `AskUserQuestion` and `ExitPlanMode` can return Claude-specific hook output to preserve or update tool input.

`AskUserQuestion` is handled directly in the DevIsland notch UI when possible. The app supports single-choice questions, multi-select questions, multiple questions in one payload, and free-form text questions. Option questions also offer an "Other" path so users can submit a custom text answer. Submitted answers are returned through Claude `PreToolUse` output as `updatedInput`, preserving the original `questions` payload and adding an `answers` object. Follow-up `PermissionRequest` and `PostToolUse` events for the same user-question tools are passed through without a second notification.

Question option previews may use Markdown or HTML. HTML previews run without JavaScript in a non-persistent web view, reject navigation, block external resources with Content Security Policy, and truncate oversized input before rendering.

Approval output:

```json
{
  "hookSpecificOutput": {
    "hookEventName": "PermissionRequest",
    "decision": { "behavior": "allow" }
  }
}
```

Exit codes: `0` success, `2` hard block with stderr shown to the user, other values warning.

### Sub-agent cleanup

Claude sub-agent tool hooks carrying `agent_id` create nested session rows keyed on that ID, with the shared `session_id` as their parent. The installed `SubagentStop` hook removes only the completed child's row and returns `pass`, preserving the parent and other running children. Claude's main-agent `Stop` is not a substitute for this child completion event; see the [Claude hook reference](https://code.claude.com/docs/en/hooks#subagentstop).

Reinstall the bridge after updating from a version that omitted Claude's `SubagentStop` registration, then start a new Claude Code session to use the updated hooks. Already-missed completion events are not replayed; their stale rows are removed when the parent session is removed.

## Codex CLI

Config files: `~/.codex/hooks.json` and `~/.codex/config.toml`.

Required feature flag:

```toml
[features]
hooks = true
```

DevIsland uses `PermissionRequest` for approval. `PreToolUse` is status tracking only and returns `{}` so Codex continues without a DevIsland prompt.
Codex does not emit `SessionEnd`; `SessionStart` may have `source` values `startup`, `resume`, or `clear`. DevIsland treats a new Codex `SessionStart` in the same terminal identity as an implicit end for older Codex sessions only. Claude, Gemini, and sub-agent sessions sharing the same tty are preserved.

Codex Auto-review still emits `PermissionRequest` before its reviewer runs. Launching Codex through the installed `codex-devisland-auto` wrapper sets an explicit approval-owner marker. The bridge forwards that marker as metadata, and the app records then passes only Codex approval requests so the native reviewer can decide. Lifecycle/status events continue through DevIsland normally.

```bash
"$HOME/Library/Application Support/DevIsland/codex-devisland-auto" --profile auto-review
```

Deny output:

```json
{
  "hookSpecificOutput": {
    "hookEventName": "PermissionRequest",
    "decision": {
      "behavior": "deny",
      "message": "Blocked by DevIsland"
    }
  }
}
```

### Sub-agents

Codex marks a sub-agent-originated hook with `agent_id`/`agent_type` and reuses the parent `session_id` — it never sends Claude's `parent_session_id`, so `agent_id` is the only distinct child identity. Only ThreadSpawn sub-agents (the multi-agent `spawn_agent` tool) emit hooks; internal/synthetic sub-agents and guardian review sessions (`approvals_reviewer = "guardian_subagent"`) run no hooks. `agent_id`/`agent_type` are optional fields on `PreToolUse`/`PostToolUse`/`PermissionRequest` and required on `SubagentStart`/`SubagentStop`.

DevIsland treats an event carrying `agent_id` as a sub-agent session: it keys a nested session row on `agent_id` (with the shared `session_id` as parent), reusing the same nested-row UI as Claude sub-agents. The child id is resolved inside `handleSubAgentEvent`; `ParsedHookEvent.sessionId` stays the real Codex session for every other consumer. Sub-agent events respond `pass` — DevIsland does not decide a sub-agent's approval; the CLI's own flow (Codex native reviewer / Claude) does.

Cleanup: a `SubagentStop` removes the child row, and removing the parent session cascades to its nested children — Codex does not always emit `SubagentStop`, so parent removal is the reliable path. `SubagentStart`/`SubagentStop` only reach DevIsland after a bridge reinstall registers them; sub-agent tool calls (`PreToolUse` + `agent_id`) create the nested row without them.

Bridge logs (`~/Library/Logs/DevIsland/bridge.log`) summarize events only. To inspect real payload fields such as `agent_id`, query the app's replay store: `approval-proxy.sqlite3` → `hook_events.payload_json`.

## Gemini CLI

Config file: `~/.gemini/settings.json` or project-local `.gemini/settings.json`.

Gemini uses `BeforeTool` as the primary approval event. Gemini hook timeouts are in milliseconds, unlike Claude/Codex seconds.

Response format:

```json
{ "decision": "deny", "reason": "Blocked by DevIsland" }
```

`decision` is `allow` or `deny`; returning `{}` or omitting a decision allows the action (meaning the hook itself does not veto/deny the tool execution). Gemini CLI does not delegate approval to the hook itself; instead, returning `{}` or omitting the decision delegates the final approval path back to Gemini CLI's own execution configuration (which prompts the user in the terminal unless run with `--auto-approve` or `--yolo`). Exit code `2` is a hard block and stderr is used as the rejection reason.

## VS Code / Claude Desktop Integration

VS Code and Claude Desktop sessions are opt-in (`processVSCodeEnabled`, `processClaudeDesktopEnabled` both default `false`). When disabled, hooks are passed through (`pass` response) and not shown in the notch.

### VS Code detection (bridge)

- Integrated terminal: `TERM_PROGRAM=vscode` — this is the official VS Code standard and applies to all variants (Insiders, VSCodium). No app-running check needed.
- Extension host (no TTY): `VSCODE_PID` / `VSCODE_IPC_HOOK` / `VSCODE_IPC_HOOK_CLI` present → verify with `osascript -e 'return application id "com.microsoft.VSCode" is running'`.

### WezTerm detection (bridge)

- Plain WezTerm sessions are detected from `TERM_PROGRAM=WezTerm` or `WEZTERM_PANE`.
- Inside tmux, WezTerm may not preserve `TERM_PROGRAM` or `WEZTERM_PANE`; the bridge uses tmux `client_tty` and the tmux client process parent chain to identify WezTerm without relying on a global “WezTerm is running” check.
- WezTerm detection is used only to decide whether the hook source is a terminal and to label the session. Exact WezTerm pane focusing is not part of this bridge detection path.

### Orca detection (bridge)

- Detected from `TERM_PROGRAM=Orca`, which Orca (https://www.onorca.dev/, bundle id `com.stablyai.orca`) exports directly — no app-running check needed.
- `ORCA_TERMINAL_HANDLE` → `TERM_WINDOW_ID` (used by `orca terminal switch --terminal <handle>` to focus the exact tab).
- `ORCA_TAB_ID` → `TERM_TAB_INDEX`.
- `ORCA_WORKTREE_ID` has the form `<repo-id>::<path>`; the bridge strips the `<repo-id>::` prefix with `${ORCA_WORKTREE_ID##*::}` to recover the worktree path for `TERM_TITLE`.
- Depends on the Orca CLI at `Contents/Resources/bin/orca` inside the app bundle (`TerminalFocuser+Orca.swift`'s `orcaCLIURL(for:)`). Focusing runs `terminal switch --terminal <handle>`; opening a new session runs `terminal create --worktree path:<workspaceRoot> --command <cmd> --focus` (`--worktree active` resolves against the *caller's* cwd, not the session's, so it must not be used from DevIsland).
- Orca has no AppleScript dictionary and its CLI exposes no "which tab is focused" query, so `isSessionFrontmost` falls back to the app-level default (`frontmostCheckScript`'s `default` case returns `"true"`): any session reads as frontmost whenever Orca.app itself is frontmost, regardless of which tab is showing. Also unsupported, but for a different reason — see `terminal-focus-aoe.md`.

### Claude Desktop detection (bridge)

Claude Desktop has no distinguishing environment variable. Detection walks the parent process chain (up to 5 levels) looking for a process whose `comm` path matches `Claude\.app/Contents/MacOS/Claude$`.

Note: `ps -o comm=` on macOS returns the full executable path, not the process name — string equality against `"Claude"` will never match.

Process chain: `Claude.app/MacOS/Claude` → `Contents/Helpers/disclaimer` → `claude` (Claude Code) → hook script (3 levels up).

### AppleScript / focus

Use bundle IDs, not app names — `"VSCode"` and `"ClaudeDesktop"` are not recognized application names by macOS:
- `tell application id "com.microsoft.VSCode" to activate`
- `tell application id "com.anthropic.claudefordesktop" to activate`

For VS Code, prefer `open -a "Visual Studio Code" <workspaceRoot>` over AppleScript — it targets the correct window when multiple VS Code instances are open.

## Communication Flow

```text
CLI Agent hook event
  -> devisland-bridge.sh
    -> HookSocketServer on TCP 9090 or Unix domain socket
      -> AppState / ApprovalProxyController
        -> UI or policy decision
          -> bridge response -> CLI-specific JSON
```

## Gemini UX Notes

- `exit_plan_mode` switches a session into Auto-Edit mode.
- `enter_plan_mode` resets the session to manual approval mode.
- Interactive tools such as `ask_user`, `exit_plan_mode`, `run_shell_command`, and Gemini plan-temp file actions may be auto-approved while DevIsland shows a “check terminal” notification to avoid double prompting.
- Gemini Interactive Emulation lets DevIsland act as the approval surface when Gemini is run with `--auto-approve` or `--yolo`.
- Safe-tool auto approval can allow read-only tools such as `read_file`, `grep_search`, and `list_dir`.

## Antigravity CLI

Config file: `~/.gemini/config/hooks.json` for global customization (shared across Antigravity CLI, Antigravity App, and Antigravity IDE), or workspace-local `.agents/hooks.json`.

Antigravity uses `PreToolUse` as the primary approval event. Its stdin payload uses camelCase fields (`hookEventName`, `conversationId`, `rootConversationId`, `cwd`, `workspacePaths`, `toolCall.{id,name,args}`, `result`, `error`, `terminationReason`). The bridge normalizes these into DevIsland's internal `hook_event_name`, `session_id`, `parent_session_id` (when `rootConversationId != conversationId`), `cwd`, `tool_name`, and `tool_input` fields before forwarding IPC.

Antigravity `PreToolUse` output supports `allow`, `auto_approve`, `deny`, `ask`, `force_ask`, and `deny_unless_prior_grant`:

- **Explicit DevIsland approval (`approved`)** → `{"decision": "auto_approve"}` so Antigravity executes without a second prompt while still honoring explicit user/admin rules.
- **Explicit DevIsland denial (`denied`)** → `{"decision": "deny", "reason": "..."}`.
- **Bypass / pass / unavailable / non-terminal source (`pass`)** → `{"decision": "allow"}` so the hook delegates to Antigravity's own default policy without forcing extra prompts.

```json
{ "decision": "deny", "reason": "Blocked by DevIsland" }
```

`PostToolUse` returns `{}` (non-empty top-level `error` is mapped to `.taskError` for sound feedback). `SessionStart`, `PreInvocation`, `PostInvocation`, and `Stop` are flat-list lifecycle events forwarded for session/status/replay tracking only. Active tool names (`read_file`, `write_file`, `edit_file`, `run_command`, `ask_question`) use PascalCase argument keys (`Path`, `Content`, `Target`, `Replacement`, `CommandLine`, `toolSummary`) and `agy --resume <conversationId>` is used to resume sessions. Interactive emulation and safe-tool auto-approval behaviors are shared with Gemini CLI.
