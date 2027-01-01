# PulseNotch — Agents Deep-Dive Specification

| | |
|---|---|
| **Version** | 1.0 (Draft) |
| **Expands** | [FEATURES.md](./FEATURES.md) F3 (Agent Hub), F9 (Approve/Deny), F10 (Live Activity Line), F11/F27 (keyboard), F12 (Smart Alerting), F13 (Usage), F26 (Reply), F28 (Groups), F30 (Agents module) |
| **Design** | Figma → *Screens* 01–03, 10, 14–26 (every agent state) · *Agent Logos* page · *Island v3* → Agent Tile |
| **Research date** | 31 Dec 2026. Agent hook APIs change often: every mapping below must be re-checked against the vendor docs when the adapter is built (see §19 Sources). Items marked **⚠︎ verify** are not confirmed. |

This document defines how PulseNotch connects to AI agents, turns what they do into one consistent model, and shows it live in the notch: what is running, what step it's on, what needs you, and how you answer.

---

## 1. Principles

1. **Observe by default, decide by opt-in.** Out of the box PulseNotch only *watches*. Answering permission requests from the notch is switched on per agent by the user.
2. **Never block the agent.** If PulseNotch is slow, absent or crashes, the agent carries on exactly as if PulseNotch didn't exist: the hook exits fast and falls back to the agent's own terminal prompt.
3. **Fail safe, never fail open.** A missing or late answer never becomes "allow". Where an agent defaults to allowing on hook failure (Cursor), PulseNotch sets its fail-closed option, so a failure falls back to the agent's own prompt or a deny.
4. **One model for every agent.** Each agent gets an adapter that translates its events into PulseNotch's normalized events (§4). The UI never knows which vendor it is looking at, except for the tile and name.
5. **Local only.** Everything moves over a Unix socket on the same Mac. No cloud, no accounts, nothing logged to disk except opt-in counts.
6. **Honest about limits.** If an agent can't report something (e.g. Aider has no step events), the UI shows less, not something invented.

### 1.1 Agent identity (logos)
- Every agent is shown with its **official logo** in the Agent Tile (28 pt, 8 pt radius): Claude, Codex/OpenAI, Cursor, GitHub Copilot, Gemini CLI, OpenCode, Amp; Windsurf, Cline, Grok and the plain OpenAI / Gemini / Anthropic marks are in the library for later adapters.
- Source: `@lobehub/icons-static-svg` (MIT), stored as components on the Figma *Agent Logos* page and shipped as PDF/SVG assets in the app bundle.
- Logos identify the agent only: never recoloured, stretched, animated, or combined with the PulseNotch mark; no vendor logo appears in marketing without checking that vendor's brand guidelines.
- **Custom agents, scripts, MCP clients and unknown vendors use the Sparkle icon** (the same mark as the Agents tab), never a random glyph. A custom agent may send its own `icon` (SF Symbol name) through the API; otherwise it gets Sparkle.
- Non-AI sources keep neutral glyphs: Shell (`pn run`) uses the terminal icon, CI uses the workflow icon (not the GitHub logo).

---

## 2. Architecture

```text
 ┌──────────── Agent process (terminal / IDE) ────────────┐
 │ Claude Code · Codex · Cursor · Copilot CLI · Gemini …   │
 │   hook config ──► pulsenotch-hook <agent> <event>       │   (shell hooks)
 │   plugin (TS) ──► PulseNotch plugin                     │   (OpenCode, Amp)
 └───────────────────────────┬─────────────────────────────┘
                             │ JSON line over Unix socket (~/Library/Application Support/PulseNotch/pulse.sock)
 ┌───────────────────────────▼──────────── PulseNotch.app ──────────────────────────┐
 │ Ingest ─► Adapter (per agent) ─► Normalized Event ─► Session Store (@Observable)   │
 │                                        │                    │                     │
 │                         Approval Broker ◄┘        Step Builder · Usage Reader     │
 │                         (holds open hook           Smart Alerting · Arbiter (F2)  │
 │                          connections)                       │                     │
 │                                                     Island UI (compact / Agents)  │
 │ Side readers: transcript tailer (opt-in) · statusline relay · Codex rollout files │
 └───────────────────────────────────────────────────────────────────────────────────┘
```

### 2.1 `pulsenotch-hook` (bundled CLI)
One small signed binary, installed to `~/.local/bin` (or `/usr/local/bin`), used by every shell-hook integration. It is a **copy** of the helper inside the app, never a link: a link breaks as soon as the app moves (dragged to /Applications, rebuilt elsewhere), and then every hook fails. The app refreshes the copy on every launch while any agent or the status line uses it, and removes it when none does. Approval hooks are installed with the longest decision timeout + 15 s (315 s), so changing the timeout never needs a reinstall. Installed hooks that differ from what this version writes (event list, helper path, timeouts; compared entry by entry, not byte by byte) show **Update…** in Settings › Agents (Figma Settings v2 · 04b), which previews the diff like Set up.

- **Call shape:** `pulsenotch-hook <agent> <event>`. It reads the hook JSON from **stdin** (Codex `notify` passes it as the **last argument** instead; the binary accepts both).
- **Enrichment:** it adds what the agent doesn't send but Jump to Window needs:
  - `pid` / `ppid` chain up to the agent process
  - terminal identity from inherited environment: `TERM_PROGRAM`, `ITERM_SESSION_ID`, `TERM_SESSION_ID`, `TMUX`, `TMUX_PANE`, `VSCODE_PID`, `__CFBundleIdentifier`
  - the controlling TTY of the agent process (looked up via the PID; hooks themselves usually have no TTY)
  - `git` branch for `cwd` (cached, ≤ 20 ms)
- **Two modes:**
  - **Fire-and-forget** (most events): write one line to the socket, exit 0 within **200 ms** whether or not PulseNotch answered. Prints nothing, so the agent sees no output.
  - **Hold** (approval events, only when Decide mode is on for that agent): keep the socket open and wait for the user's decision, up to the *decision timeout* (§8.3); then print the agent-specific decision JSON, or print nothing to fall back to the terminal prompt.
- **Never** prints to stdout in fire-and-forget mode (some agents treat stdout as instructions or context).
- If the socket is missing (PulseNotch not running), exit 0 immediately.

### 2.2 Plugins (agents without shell hooks)
OpenCode and Amp run TypeScript plugins in-process. PulseNotch ships a tiny plugin per agent that speaks the same socket protocol. Plugins are installed into the agent's plugin folder with a diff preview, like hooks.

### 2.3 Socket protocol
Newline-delimited JSON. Every message from a hook or plugin:
```json
{"v":1,"agent":"claude-code","event":"PreToolUse","hold":false,
 "raw":{ /* the agent's original hook payload, size-capped at 64 KB */ },
 "env":{"pid":4121,"tty":"/dev/ttys004","term":"iTerm.app","termSession":"w0t2p0:…","cwd":"/Users/me/api","branch":"main"},
 "ts":"2026-12-31T09:41:03.120Z"}
```
For held requests PulseNotch replies on the same connection with `{"decision":"allow"|"deny"|"none","message":"…"}`; the hook converts it into the agent's own format.

### 2.4 Adapters
An adapter is a pure function `(raw agent event) → [NormalizedEvent]` plus `(Decision) → agent stdout/exit code`. Adapters are versioned (`claude-code@2`, `codex@1`, …) and pick their version from fields in the payload (e.g. `cursor_version`) or from the installed CLI version, so a vendor change breaks only one adapter.

---

## 3. Integration matrix

### 3.1 What each agent can do with PulseNotch

| Agent | Mechanism | Live steps | Permission → notch | Answer from notch | Questions | Task checklist | Usage | Tier |
|---|---|---|---|---|---|---|---|---|
| **Claude Code** | Shell hooks (`~/.claude/settings.json`) | ✅ PreToolUse / PostToolUse | ✅ `PermissionRequest`, `Notification:permission_prompt` | ✅ `PermissionRequest` decision | ✅ `Notification` (elicitation / idle) | ✅ `TaskCreated` / `TaskCompleted` + task tools | ✅ statusline `rate_limits` (Pro/Max/Ultra) | **1** |
| **Codex CLI** | Shell hooks (`~/.codex/hooks.json`, enabled by default) | ✅ PreToolUse / PostToolUse | ✅ `PermissionRequest` | ✅ `PermissionRequest` decision; no answer = normal prompt | ⚠︎ via `Stop` last message | ⚠︎ not exposed | ✅ `PostModelRequest.token_usage`; rate limits from rollout files (undocumented) | **1** |
| **Cursor** (editor + agent) | Shell hooks (`~/.cursor/hooks.json`) | ✅ preToolUse / postToolUse / afterFileEdit / afterShellExecution | ⚠︎ no "prompt shown" event; hold `beforeShellExecution` / `beforeMCPExecution` / `preToolUse` | ✅ `permission: allow|deny|ask`; **must set `failClosed:true`** | ⚠︎ `afterAgentResponse` text | ❌ | ⚠︎ `preCompact` context % only | **1** |
| **GitHub Copilot CLI** | Shell hooks (`~/.copilot/hooks/*.json`); also reads Claude-style hooks | ✅ preToolUse / postToolUse | ✅ `permissionRequest`, `notification:permission_prompt` | ✅ `permissionRequest` `behavior` | ✅ `notification` (agent_idle …) | ❌ | ❌ | **1** (cheap: shares Claude adapter shape) |
| **Gemini CLI** | Shell hooks (`~/.gemini/settings.json`) | ✅ BeforeTool / AfterTool | ✅ `Notification: ToolPermission` (observe only) | ❌ cannot answer its prompt; can only pre-deny in `BeforeTool` | ⚠︎ AfterAgent | ❌ | ⚠︎ AfterModel | **2** |
| **OpenCode** | TS plugin (`~/.config/opencode/plugins/`) | ✅ tool execute before/after | ✅ permission evaluate / asked | ✅ permission reply | ✅ session idle | ⚠︎ | ⚠︎ | **2** (API in flux V1→V2) |
| **Amp** | TS plugin (`~/.config/amp/plugins/`) | ✅ tool.call / tool.result | ✅ tool.call | ✅ allow / reject | ⚠︎ agent.end | ❌ | ❌ | **2** |
| **Windsurf / Cline** | Hook files / SDK plugins | ✅ pre_* events | ⚠︎ | ❌ block-only | ❌ | ❌ | ❌ | **3** (docs moving) |
| **Aider** | `--notifications-command` | ❌ | ❌ | ❌ | ✅ "waiting for input" only | ❌ | ❌ | **3** |
| **Any script / custom agent** | Local API (F3.4) / `pulsenotch-hook push` / MCP server (F15) | ✅ | ✅ observe | ❌ by design (no API path can approve) | ✅ | ✅ (`steps` array) | ✅ (`usage` object) | **1** |
| **ACP agents** (Zed protocol) | PulseNotch as ACP *client* for sessions it launches | ✅ `session/update` | ✅ `session/request_permission` | ✅ | ✅ | ✅ plans | ⚠︎ | **Post-1.0** |

**Tier 1** ships in Phase 2 (public beta). **Tier 2** ships in Phase 3. **Tier 3** is best-effort, status only.

### 3.2 Hook events PulseNotch installs, per agent

| Normalized purpose | Claude Code | Codex CLI | Cursor | Copilot CLI | Gemini CLI |
|---|---|---|---|---|---|
| Session started | `SessionStart` | `SessionStart` | `sessionStart` | `sessionStart` | `SessionStart` |
| Prompt submitted (turn starts) | `UserPromptSubmit` | `UserPromptSubmit` | `beforeSubmitPrompt` | `userPromptSubmitted` | `BeforeAgent` |
| Step starts | `PreToolUse` | `PreToolUse` | `preToolUse`, `beforeShellExecution`, `beforeMCPExecution`, `beforeReadFile` | `preToolUse` | `BeforeTool` |
| Step ends | `PostToolUse`, `PostToolUseFailure` | `PostToolUse` | `postToolUse`, `postToolUseFailure`, `afterShellExecution`, `afterFileEdit` | `postToolUse`, `postToolUseFailure` | `AfterTool` |
| Needs permission | `PermissionRequest` (+ `Notification` type `permission_prompt`) | `PermissionRequest` | held `before*` / `preToolUse` | `permissionRequest` | `Notification` (`ToolPermission`) |
| Waiting for the user | `Notification` (`idle_prompt`, `elicitation_*`, `agent_needs_input`) | `Stop` | `stop` | `notification` (`agent_idle`) | `Notification` |
| Turn finished | `Stop` | `Stop` | `stop` (`status`) | `agentStop` | `AfterAgent` |
| Turn failed | `StopFailure`, `Interrupt` | `Interrupt` | `stop` (`status:error|aborted`) | `errorOccurred` | — |
| Sub-agent | `SubagentStart` / `SubagentStop` | `SubagentStart` / `SubagentStop` | `subagentStart` / `subagentStop` | `subagentStart` / `subagentStop` | — |
| Tasks | `TaskCreated` / `TaskCompleted` | — | — | — | — |
| Context compaction | `PreCompact` / `PostCompact` | `PreCompact` / `PostCompact` | `preCompact` | `preCompact` | `PreCompress` |
| Session ended | `SessionEnd` | `SessionEnd` | `sessionEnd` | `sessionEnd` | `SessionEnd` |

Only these events are installed. PulseNotch never installs hooks on events it doesn't use (keeps agents fast and the config diff small).

---

## 4. Normalized event model

```text
NormalizedEvent {
  sessionKey   String        // agent + agent session id (Claude session_id, Codex session_id, Cursor conversation_id …)
  agent        AgentKind     // claudeCode | codex | cursor | copilot | gemini | opencode | amp | custom(name)
  kind         EventKind     // see below
  at           Date
  turnId       String?       // Codex turn_id, Claude prompt_id, Cursor generation_id
  parentKey    String?       // set for sub-agent events (agent_id / subagent ids)
  step         Step?         // for stepStarted / stepEnded
  permission   PermissionRequest?
  message      String?       // last assistant message, question text, notification text (≤ 2 000 chars kept in memory)
  usage        UsageSample?
  env          HookEnv       // pid, tty, terminal, cwd, branch, model, permission_mode
}

EventKind = sessionStarted | turnStarted | stepStarted | stepEnded | stepFailed
          | permissionRequested | permissionResolved | waitingForUser | questionAsked
          | turnEnded | turnFailed | interrupted | subagentStarted | subagentEnded
          | taskCreated | taskCompleted | compacting | usageUpdated | sessionEnded
```

### 4.1 Step
```text
Step {
  id         String   // tool_use_id when available, else hash(turnId, tool, input, n)
  tool       ToolKind // edit | write | read | bash | search | web | mcp | task | subagent | other(name)
  title      String   // human line, built by the Step Builder (§6.1)
  detail     String?  // full command / path, shown on hover and in the approval card
  state      running | done | failed | waiting
  startedAt, endedAt
}
```

### 4.2 Mapping example — Claude Code
| Raw event | Normalized |
|---|---|
| `SessionStart {source:"startup"}` | `sessionStarted` |
| `UserPromptSubmit` | `turnStarted` (clears the "done" state, keeps the checklist history) |
| `PreToolUse {tool_name:"Edit", tool_input:{file_path}}` | `stepStarted(tool: edit, title: "Edit SessionStore.swift")` |
| `PostToolUse` (same `tool_use_id`) | `stepEnded` |
| `PostToolUseFailure` | `stepFailed` |
| `PermissionRequest {tool_name:"Bash", tool_input:{command}}` | `permissionRequested` (held if Decide mode) |
| `Notification {notification_type:"permission_prompt"}` | `permissionRequested` (observe-only; merged with the above by tool + time) |
| `Notification {notification_type:"idle_prompt"|"agent_needs_input"|"elicitation_*"}` | `waitingForUser` / `questionAsked` (`message` = notification text) |
| `TaskCreated {task_id, task_subject}` | `taskCreated` |
| `TaskCompleted {task_id}` | `taskCompleted` |
| `SubagentStart {agent_id, agent_type}` | `subagentStarted(parentKey)` |
| `Stop {last_assistant_message}` | `turnEnded(message)` |
| `StopFailure` | `turnFailed` |
| `PreCompact` | `compacting` |
| `SessionEnd {reason}` | `sessionEnded` |

Codex, Cursor, Copilot and Gemini mappings follow §3.2 and live next to each adapter in code, with fixture payloads (§17).

---

## 5. Session model & state machine

### 5.1 Session
```text
AgentSession {
  key, agent, title           // title = project folder (cwd basename) — or agent session_title if provided
  cwd, branch, model, permissionMode
  state       SessionState
  steps       [Step]          // ring buffer, last 50 (memory only)
  tasks       [Task]          // checklist, when the agent exposes tasks
  pending     [PermissionRequest]   // queue, oldest first
  lastMessage String?
  children    [AgentSession]  // sub-agents
  usage       UsageSnapshot?
  env         HookEnv         // for Jump to Window
  startedAt, turnStartedAt, updatedAt, endedAt
}
```

### 5.2 States
| State | Meaning | Island colour / glyph |
|---|---|---|
| `starting` | Session started, no prompt yet | grey, hollow ring |
| `running` | A turn is in progress | blue, progress ring |
| `needsPermission` | A tool call is waiting for Allow/Deny | amber, hand |
| `needsAnswer` | The agent asked a question or is waiting for the next prompt *after* asking something | amber, message bubble |
| `done` | The turn finished normally | green, check |
| `failed` | The turn ended on an error, or a step failed and the turn stopped | red, exclamation |
| `idle` | Done/failed acknowledged, or no activity for 10 min; session still alive | grey ring |
| `stale` | No events for 30 min and the PID is unknown | dimmed |
| `ended` | `sessionEnded` received or the PID exited | removed after the Completed retention (F28) |

### 5.3 Transitions
```text
starting ──turnStarted──► running
running ──permissionRequested──► needsPermission ──permissionResolved──► running
running ──questionAsked / waitingForUser(with question)──► needsAnswer ──turnStarted──► running
running ──turnEnded──► done ──(viewed, or 10 min)──► idle ──turnStarted──► running
running ──turnFailed / interrupted──► failed ──turnStarted──► running
any ──sessionEnded / pid exit──► ended
any (no events 30 min, pid unknown) ──► stale ──any event──► previous state
```
Rules:
- `needsPermission` wins over `needsAnswer` when both are pending.
- `stepFailed` alone does **not** make the session `failed`: agents often recover from a failed test run. The session turns `failed` only on `turnFailed`, or if the turn ends while the last step failed *and* the adapter marks it as an error (Cursor `stop.status = error`).
- `waitingForUser` *without* a question (Claude's `idle_prompt` after a normal `Stop`) keeps `done`; it doesn't re-alert.
- A permission that disappears without a decision from PulseNotch (the user answered in the terminal, or the agent was interrupted) resolves as `permissionResolved(source: terminal)` when the next `stepStarted`/`stepEnded` for the same tool arrives, or on `turnEnded`.

---

## 6. Steps, activity line & checklist

### 6.1 Step Builder (title templates)
| Tool family | Title | Detail |
|---|---|---|
| edit / write / multi-edit | `Edit <file name>` / `Create <file name>` | path relative to `cwd` |
| read | `Read <file name>`; ≥3 reads within 2 s collapse to `Read 4 files` | list of paths |
| bash / shell | `Run <command, first 48 chars>`; well-known commands get verbs: `npm test` → `Run tests`, `git commit` → `Commit`, `git push` → `Push` | full command |
| search / grep / glob | `Search "<pattern>"` | pattern + path |
| web fetch / search | `Fetch <domain>` / `Search the web` | URL / query |
| MCP tool | `<server> · <tool>` | arguments (truncated 200 chars) |
| task tools | handled as checklist (§6.3), not as steps | — |
| sub-agent | `Delegate: <description>` | sub-agent type |
| unknown | `Use <tool name>` | — |

- Secrets in titles and details are masked before display: `sk-…`, `ghp_…`, `github_pat_…`, `AKIA…`, `xox[bp]-…`, `-----BEGIN … KEY-----`, `password=…`, and values of env vars whose names contain `TOKEN`, `SECRET`, `KEY`, `PASSWORD`.
- Paths under the user's home directory are shown as `~/…`.

### 6.2 Activity line (F10)
- The **current step** title is the live line: shown in the Agents module row and, when exactly one agent is running, optionally in the compact right wing.
- Throttle: at most 4 updates per second per session; text cross-fades (150 ms).
- A step that runs longer than 8 s shows its elapsed time (`Run tests · 0:42`).

### 6.3 Checklist (Agents → Progress view)
The left column of the Progress view is a checklist. Its source, in order of preference:
1. **The agent's own task list** — Claude Code `TaskCreated`/`TaskCompleted` events, plus the task tools' inputs seen in `PreToolUse`/`PostToolUse` (`TaskCreate`, `TaskUpdate`; `TodoWrite` on older versions) for subjects and status. ⚠︎ verify payload shapes per version. Custom agents can send `steps` via the API.
2. **Otherwise, the step history** of the current turn (last 5 steps, newest at the bottom), which is what the reference design shows.

Row states map to Step Row variants: *Done* (warm check), *Running* (blue spinner), *Waiting* (amber hand — the step behind a pending permission), *Finished* (green check-circle — "Done · 8m 05s" on turn end), *Failed* (red).

The list keeps the **last 5 rows visible**; older rows scroll up and the bottom row fades (as in the design) when more are pending. Clicking the agent title opens the full history (last 50 steps, memory only).

### 6.4 Sub-agents
- Sub-agents appear as **indented rows** under their parent in the Agents list, with their own activity line, and as a single collapsed step in the parent's checklist (`Delegate: review auth flow · 3 steps`).
- A sub-agent's permission request is shown on the **parent** card with a "via <sub-agent type>" caption, because the user thinks in terms of the main session.
- Agent teams (Claude `TeammateIdle`): each teammate is a sub-agent row; idle teammates are shown greyed, not as "needs you".

---

## 7. Live activity lifecycle in the notch

### 7.1 What shows where
| Session event | Compact island (closed) | Agents module (open) | Alert |
|---|---|---|---|
| `sessionStarted` | nothing | row appears in *Running* group, greyed | none |
| `turnStarted` | indicator dot (blue) if another activity owns the peek; otherwise **Agent Running** peek (tile + elapsed time) | row active, checklist resets for the new turn | none |
| `stepStarted` | peek unchanged; activity line updates if "show activity in peek" is on | new checklist row (Running) | none |
| `permissionRequested` | **Permission peek**: one-line card *"<Agent> needs your permission · <command>"* with Deny / Allow (Decide mode) or Jump (Observe mode) | session moves to *Needs you*; Permission Card on the right | amber pulse ×1; optional sound/haptic; escalates (F12) |
| `questionAsked` | **Question peek**: *"<Agent> asked a question"* + first line | Reply Card with the question + quick replies (if the agent offered options) | amber pulse ×1 |
| `turnEnded` | **Done peek** for 5 s: tile + "Done · 8m" | checklist ends with *Finished*; Reply Card shows the last message | soft green pulse; none if the agent's window is frontmost |
| `turnFailed` | **Failed peek** for 8 s, then a red indicator dot | row in *Running* turns red with the error line | red pulse ×1 |
| `compacting` | nothing | activity line: "Compacting context…" | none |
| `sessionEnded` | nothing | row moves to *Completed* (or disappears if the turn never started) | none |

### 7.2 Priority & arbitration
Agent activities use the F2 arbiter: *needs permission / needs answer* (priority 2) > *failed* > *done* (5). Several sessions in the same state: the **oldest waiting** owns the peek; the peek shows a count (`2 need you`) and ⌃⌥Space cycles them (F11).

### 7.3 Smart Alerting hooks into the lifecycle (F12)
- **Frontmost suppression:** if the session's terminal tab / IDE window is frontmost and focused, no peek and no sound for `done`/`waiting`; `needsPermission` still updates the island silently (the terminal already shows the prompt).
- **Escalation:** `needsPermission` unanswered for 2 min → second pulse + haptic; 10 min → Away Mode push if enabled (F21).
- **Focus modes:** in a Focus, only `needsPermission`/`needsAnswer` peek; done/failed become dots.
- **Batching:** several `done` events within 3 s are merged into one peek (`3 agents finished`).

### 7.4 Timing budget (p95, measured from the agent firing the hook)
| Path | Budget |
|---|---|
| Hook → socket → session store | ≤ 60 ms |
| Session store → island frame | ≤ 100 ms |
| End-to-end status change visible | **≤ 250 ms** (PRD target is < 1 s) |
| Allow/Deny click → agent receives decision | ≤ 150 ms |

---

## 8. Approvals (F9) end to end

### 8.1 Modes, per agent (Preferences → Agents)
| Mode | What happens | Default |
|---|---|---|
| **Observe** | The notch shows the request (command, risk hint) with **Jump** to answer in the terminal. The hook never holds. | ✅ default for all agents |
| **Decide** | The hook holds; the notch shows **Deny · Terminal · Allow**. No answer before the decision timeout → falls back to the terminal prompt. | opt-in, per agent, only for agents with ✅ in §3.1 |
| **Off** | Requests are not shown (status only). | — |

### 8.2 Flow (Decide mode)
```text
Agent ──PermissionRequest──► pulsenotch-hook (hold) ──socket──► Approval Broker
                                                                   │ creates PendingRequest {id: random 128-bit, session, tool, detail, risk}
                                                                   ▼
                                                         Island: Permission peek / card
                                                                   │ user clicks / presses key (after 400 ms arming)
Agent ◄── decision JSON on stdout ◄── pulsenotch-hook ◄──── {"decision":"allow"} on the same connection
```
- The decision travels **only** back down the connection that created the request. There is no API endpoint that can approve (PRD §8.5).
- **Deny with a reason:** if the user typed in the reply field, the text goes back as the deny message (Claude `message` / `permissionDecisionReason`, Codex `message`, Cursor `agent_message`, Copilot reason) so the agent sees *why* and can change course.
- **Terminal** button: resolves as `none` (falls back to the terminal prompt) and jumps to the session's window.

### 8.3 Timeouts
| Value | Default | Rule |
|---|---|---|
| Decision timeout (PulseNotch) | 60 s | user-adjustable 15–300 s |
| Hook timeout (written into the agent's config by the installer) | decision timeout + 15 s | must always be larger; the installer refuses to write a smaller one |
| On decision timeout | hook prints nothing / `ask` → agent shows its own prompt | never allow, never deny |
| PulseNotch quits or crashes while holding | socket closes → hook exits with no decision → terminal prompt | covered by acceptance tests |

Per-agent fallback encoding:
| Agent | "No decision" output | Notes |
|---|---|---|
| Claude Code | exit 0, no stdout | ⚠︎ verify that an empty `PermissionRequest` result shows the normal dialog immediately |
| Codex CLI | exit 0, no decision | documented: no decision → normal prompt |
| Cursor | `{"permission":"ask"}` on shell/MCP hooks | `failClosed:true` so a crashed hook doesn't run the command; on `preToolUse` `ask` is not enforced → use shell/MCP hooks for approvals |
| Copilot CLI | exit 0, no decision (or `ask`) | in autopilot `ask` = deny |

### 8.4 Risk hints
A local classifier tags the request before display; it never blocks, it only informs:
- **Destructive:** `rm -rf`, `rm -r` outside `cwd`, `git push --force`/`-f`, `git reset --hard`, `git clean -fd`, `DROP TABLE`/`TRUNCATE`, `mkfs`, `dd of=`, `chmod -R 777`, `kubectl delete`, `terraform destroy`.
- **Privilege / remote code:** `sudo`, `curl|wget … | sh|bash`, `eval`, writing to `~/.ssh`, `~/.aws`, shell rc files, `/etc`.
- **Outside the project:** writes or edits to paths outside `cwd` and its git root.
- **Network exfiltration hints:** `curl -d @file`, `scp`, `nc` with a file.
Risky requests get the red card border + one-line reason; Allow requires the 400 ms arming plus a **second confirmation** (press Allow again) when the risk is *Destructive*.

### 8.5 Queue
Several pending requests (one session or many) queue oldest first. The card shows `1 of 3`; ↑/↓ in Keyboard Mode moves through them; answering one shows the next with a 150 ms slide. Requests from a session that ended are dropped.

### 8.6 "Always allow"
Out of scope for 1.0 (PRD Q7). When added, it will only write the agent's **own** permission rule (e.g. Claude `updatedPermissions`), so the policy stays visible and editable in the agent, never hidden inside PulseNotch.

---

## 9. Questions & replies (F26)

What "reply" can mean, by mechanism — strongest first:

| Ladder | How | Agents | Reliability |
|---|---|---|---|
| 1. **Deny with feedback** | Reply text returned as the deny reason of a held permission | Claude Code, Codex, Cursor, Copilot | ✅ documented |
| 2. **Answer an elicitation / question** | Structured answer through the agent's elicitation hook | Claude Code `Elicitation` (⚠︎ verify UX), OpenCode `permission.reply` | ⚠︎ |
| 3. **Native remote channel** | Agent-supported channel into a running session (Claude Code *channels*, research preview; Codex app-server `turn/steer` for sessions PulseNotch launched) | Claude Code, Codex | ⚠︎ preview / launched-only |
| 4. **Type into the terminal** | Paste the text into the session's tab via iTerm2 API / Terminal AppleScript / `tmux send-keys`, then Return | any terminal agent | ⚠︎ fragile; needs Automation permission; never used while the user is typing in that tab |

Rules:
- The Reply Card shows **only the rungs available** for that session; if none, it shows the last message with **Jump** instead of a reply field.
- "Sent" is shown only after confirmation: a new `turnStarted`/`stepStarted` for that session within 10 s. Otherwise: "Couldn't confirm — open terminal".
- Quick replies (numbered 1–3) appear only when the question contains explicit options (the agent's elicitation schema, or a numbered list in the message).
- Reply text is never stored.

---

## 10. Many agents at once

- **Grouping (F28):** *Needs you* (permission, then questions, oldest first) · *Running* (most recent activity first) · *Completed* (newest first, collapsible, Archive all).
- **One session per agent run**, keyed by the agent's own session id; several sessions in one project are told apart by a short suffix (`api · 2`) and their terminal tab title.
- **Agents module** shows the *focused* session in the Progress view; a session switcher row (tiles with status rings) sits above the checklist when > 1 session is active. ⌃1–⌃9 focus a session; ⌃⌥Space jumps to the next one waiting.
- **Home tile** summarises: `1 needs you · 2 running · 3 done`.
- **Caps:** 20 live sessions rendered; beyond that the oldest idle ones collapse into "+N more".

---

## 11. Workflows

### 11.1 Long plans
When an agent publishes a task list, the checklist shows the plan with progress (`3 of 7`) in the module header, and the compact peek's progress ring reflects `completed / total` instead of elapsed time.

### 11.2 Handoffs to commands and CI
- A Bash step whose command is wrapped by `pn run` (or detected as a long-running build/test) links to the matching **Commands** row; the agent row shows `→ cargo build · 62%`.
- When a session's `git push` step succeeds and the CI watcher (F16) sees a run for that branch, the session row gains a CI chip (`CI running → ✓`). The CI result is attached to the session for 30 min.

### 11.3 Chained / parallel agents
- Sessions in the same git worktree family are visually grouped (same project name, branch shown).
- Worktree events (`WorktreeCreate`) label sessions with the worktree name.
- A parent that is only waiting for sub-agents shows `Waiting on 3 sub-agents` instead of a spinner.

### 11.4 Background tasks & schedules
Claude `Stop` payloads can include background tasks; these show as a muted line under the session (`2 background tasks`), and their completion produces a `done` peek only if the user enabled it.

---

## 12. Usage & limits (F13)

| Agent | Source | What we show | Label |
|---|---|---|---|
| Claude Code | Statusline JSON `rate_limits.five_hour` / `seven_day` (`used_percentage`, `resets_at`); `cost.total_cost_usd`; `context_window.used_percentage` | Ring = 5-hour window remaining; weekly as secondary; per-session cost estimate; context % | "estimate" for cost; limits only for Pro/Max/Ultra and after the first response |
| Codex CLI | `PostModelRequest.token_usage`; rollout files `~/.codex/sessions/**/rollout-*.jsonl` (`rate_limits.primary` 5 h, `secondary` weekly) | Ring = primary window remaining; weekly secondary | "estimate" (undocumented format; parser accepts snake_case and camelCase) |
| Cursor | `preCompact.context_usage_percent` | Context % only | — |
| Others | API `usage` object from custom agents | as sent | as sent |

**Today's tokens and spend:** counted from the logs the agents keep themselves: Claude Code `~/.claude/projects/**/*.jsonl` (`message.usage`, once per `message.id` + `requestId`) and Codex `~/.codex/sessions/**/rollout-*.jsonl` (differences of `total_token_usage`). Only files changed today are read, and after the first time only what was added. Of each line only the token counts, model and time are used; totals stay in memory and start again at local midnight. On by default; Settings › Agents › Usage turns it off.
- **Tokens** = new input + cache writes + output. Cache reads are left out of the count (an agent re-reads the whole conversation on every step) but are included in the cost.
- **Spend** is an estimate at public API list prices (`TokenPrices.swift`, with the date they were checked). A subscription isn't billed per token, so it's always shown with "≈". A model without a known price adds tokens but no cost, and the total gets a "+".
- **Where:** the hover strip (Figma 27–29), Agents › Usage (30 one agent, 31 several), the Home tile (32). An agent that reports no limit has a ring without an arc and "No limit reported".

**Statusline relay (Claude Code):** PulseNotch can install a statusline command that forwards the JSON to the socket *and then calls the user's existing statusline command* (chained), so the user's terminal status line is unchanged. Opt-in, with a diff preview.

---

## 13. Jump to Window

Resolution order (first that succeeds):
1. **tmux:** `TMUX_PANE` known → `tmux select-window`/`select-pane`, then activate the terminal app hosting the tmux client.
2. **iTerm2:** `ITERM_SESSION_ID` → iTerm2 Python/AppleScript API selects that session.
3. **Terminal.app:** TTY → AppleScript selects the tab whose `tty` matches.
4. **Ghostty / WezTerm / Kitty / Warp:** use each app's CLI/IPC where available (`wezterm cli activate-pane`, `kitty @ focus-window`); otherwise activate the app.
5. **VS Code / Cursor / JetBrains (integrated terminal or agent panel):** `VSCODE_PID` / bundle id → activate the app and open `cwd` with `code`/`cursor` to focus the right window.
6. **PID walk:** walk parent processes to the first GUI app and activate it.
Automation permission is requested per terminal app on first use, with an explanation sheet.

---

## 14. Reliability & failure modes

| Situation | Behaviour |
|---|---|
| PulseNotch not running | Hook exits 0 in < 5 ms (no socket). Agent unaffected. |
| PulseNotch busy / hung | Fire-and-forget hooks give up after 200 ms. Held hooks return "no decision" at the decision timeout. |
| Hook binary missing (user deleted it) | Agent reports a hook error and continues; PulseNotch shows a "Repair hooks" banner next launch. |
| Agent killed (`kill -9`) | No `SessionEnd`: the PID watcher (kqueue `NOTE_EXIT`) ends the session within 1 s. |
| Laptop sleeps mid-approval | Pending requests older than the decision timeout are dropped on wake; the agent already fell back. |
| Duplicate events (two hook configs, project + user) | Deduped by `(sessionKey, event, tool_use_id or ts±50 ms)`. |
| Out-of-order events | Ordered by agent timestamp within a session; `stepEnded` before `stepStarted` creates the step as done. |
| Unknown event or schema change | Adapter logs a counter (local), shows the session with reduced detail; "Adapter outdated" hint in Preferences. |
| Agent running over SSH | Not supported in 1.0; documented recipe: forward the socket (`ssh -R`) and install hooks on the remote. |
| Agent in a container / devcontainer | Same as SSH (mount the socket). |
| Project hooks untrusted (Codex) | PulseNotch installs **user-level** hooks only, so trust prompts don't apply; project-level is never touched. |

---

## 15. Security & privacy

- Socket `pulse.sock` mode 0600, in a 0700 directory; peer UID checked (`getpeereid`) on every connection.
- Held requests carry a random 128-bit id; a decision is accepted only on the originating connection.
- No endpoint, MCP tool, App Intent or URL scheme can produce an Allow.
- Commands, file paths, messages and replies live **in memory only**; they're cleared when the session leaves *Completed*. Nothing is written to disk except opt-in counts (F17).
- Secret masking (§6.1) is applied before anything reaches the UI or VoiceOver.
- The installer only edits the specific hook entries it owns (tagged with `"pulsenotch": true` where the format allows, otherwise matched by command path) and keeps a timestamped backup of every config file it touches.

---

## 16. Setup & onboarding

1. **Detect** installed agents: binaries on `PATH` (`claude`, `codex`, `cursor-agent`, `copilot`, `gemini`, `opencode`, `amp`, `aider`) and app bundles (Cursor, VS Code).
2. For each, show **what PulseNotch will be able to do** (the §3.1 row in plain words) and an **Install** button.
3. **Diff preview** of the config change; backup; write; verify by running `pulsenotch-hook doctor <agent>`, which sends a synthetic event and checks it arrives.
4. Ask the **mode** per agent (Observe recommended; Decide explained with the safety rules).
5. **Optional:** statusline relay (Claude Code) for usage; plugin install for OpenCode/Amp.
6. `pulsenotch-hook doctor` (also in Preferences → Agents → "Run checks") reports: hook installed, version matches, socket reachable, last event received, timeouts valid.

Removing an agent restores the exact pre-install bytes (acceptance test: byte-identical round trip).

---

## 17. Testing

- **Fixture corpus:** recorded real payloads per agent and version (`Fixtures/claude-code/2.x/PermissionRequest.json` …), replayed through adapters in unit tests.
- **Simulator:** `pn simulate <agent> <scenario>` drives scripted sessions into the running app (`permission-then-allow`, `three-agents-parallel`, `subagents`, `crash-mid-approval`, `answer-in-terminal`). Used for UI review and the Figma-to-build parity check.
- **Contract tests per agent** in CI on macOS runners with the real CLIs installed (nightly), to catch vendor changes.
- **Safety suite:** no code path turns a timeout, crash, malformed payload or socket error into `allow` (property-based tests on the broker and every adapter's decision encoder).
- **Performance:** 50 events/s from 10 sessions for 60 s with no dropped frames and < 1% extra CPU.

---

## 18. Phasing

| Phase | Agents scope |
|---|---|
| **2 (beta)** | Claude Code, Codex CLI, Cursor, Copilot CLI (tier 1): status, steps, checklist (Claude), Observe + Decide, deny-with-feedback, usage (Claude statusline, Codex), Jump for Terminal/iTerm2/tmux/VS Code/Cursor; local API & MCP for custom agents |
| **3** | Gemini CLI, OpenCode, Amp (tier 2); terminal-typing reply (rung 4) behind a flag; CI handoff chips |
| **Post-1.0** | ACP client for agent sessions launched from PulseNotch; Claude Code channels when out of preview; tier 3 agents; "Always allow" via native agent rules |

---

## 18.1 Design coverage (Figma → Screens)
| Screen | State | Spec |
|---|---|---|
| 01 | Needs permission (Decide mode) | §8.2 |
| 02 | Finished + last message | §7.1 |
| 03 | Usage rings | §12 |
| 10 | Live · permission peek | §7.1 |
| 14 | Running · live step + elapsed | §6.2 |
| 15 | Question · quick replies + reply field | §9 |
| 16 | Failed · error + Jump / Copy error | §5.3, §7.1 |
| 17 | Risky permission · second confirm | §8.4 |
| 18 | Observe mode · Jump to terminal | §8.1 |
| 19 | Several sessions · switcher + queue `1 of 2` | §8.5, §10 |
| 20 | Plan progress `3 of 7` + sub-agents | §6.4, §11.1 |
| 21 | All sessions · Needs you / Running / Completed | §10 |
| 27–29 | Hover strip: Claude only, song + Claude, song + several agents | §12 |
| 30–31 | Usage: one agent, several agents | §12 |
| 32 | Home · Usage today tile | §12 |
| 22–26 | Live peeks: running, 2 need you, question, 3 finished, failed | §7.1–7.3 |

## 19. Sources (checked 31 Dec 2026)

- Claude Code hooks: https://code.claude.com/docs/en/hooks.md · statusline: https://code.claude.com/docs/en/statusline.md · channels: https://code.claude.com/docs/en/channels.md · task tracking: https://code.claude.com/docs/en/agent-sdk/todo-tracking.md
- Codex hooks: https://learn.chatgpt.com/docs/hooks · config: https://learn.chatgpt.com/docs/config-file/config-advanced · app-server: https://learn.chatgpt.com/docs/app-server
- Cursor hooks (now redirects to a "Grok Build" page — re-check product status): https://docs.grok.com/build/agents-window/hooks
- GitHub Copilot CLI hooks: https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-hooks-reference
- Gemini CLI hooks: https://geminicli.com/docs/hooks/reference/
- OpenCode plugins: https://opencode.ai/docs/plugins · Amp plugins: https://ampcode.com/manual/plugin-api
- Aider notifications: https://aider.chat/docs/usage/notifications.html
- Agent Client Protocol: https://agentclientprotocol.com/protocol/overview.md
- Logo marks: https://github.com/lobehub/lobe-icons (`@lobehub/icons-static-svg`, MIT)

## 20. Open questions

1. **Claude Code `PermissionRequest` with no output:** does the normal dialog appear immediately, and is the terminal prompt usable *while* our hook is holding? If not, Decide mode needs a shorter default hold (e.g. 30 s). Spike in Phase 2 week 1.
2. **Cursor's docs moved to "Grok Build":** confirm the product and hook format before building the Cursor adapter.
3. **Checklist payloads:** confirm the task tools' input/response shapes in `PreToolUse`/`PostToolUse` for Claude Code.
4. **Rung 4 replies (typing into terminals):** ship at all, or only rungs 1–3?
5. **Copilot CLI reads Claude-style hooks:** install one shared hook or separate ones? (Separate avoids double events.)
6. **Statusline relay:** acceptable to chain the user's statusline, or ask users to add one line themselves?
