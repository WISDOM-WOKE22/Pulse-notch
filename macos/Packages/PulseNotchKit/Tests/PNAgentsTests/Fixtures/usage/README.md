# Usage fixtures (AGENTS.md §12)

**Constructed from public reports, not recorded.** Neither file was captured from a real Codex or
Claude Code session; they follow field names reported publicly (Codex `token_count` events in
`~/.codex/sessions/**/rollout-*.jsonl`, Claude Code statusline JSON). Replace them with recorded,
sanitized samples when available.

- `codex/snake/…/rollout-…jsonl`: snake_case (`rate_limits`, `used_percent`, `window_minutes`, `resets_in_seconds`), older CLI shape.
- `codex/camel/…/rollout-…jsonl`: camelCase (`rateLimits`, `usedPercent`, `windowMinutes`, `resetsAt` epoch seconds).
- `claude/statusline.json`: Claude Code statusline stdin with `rate_limits`, `cost`, `context_window`.
