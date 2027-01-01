# Adapter fixtures (AGENTS.md §17)

- `claude-code/2.1/*`: **real** payloads recorded from Claude Code 2.1.352 (headless `claude -p`, 31 Dec 2026). Paths are rewritten to `/Users/dev/api`; `transcript_path` and `scratchpad_dir` are removed.
- `codex/docs`, `copilot/docs`: built from the vendors' hook reference pages (field names as documented). **Not recorded**: replace them with real payloads when those CLIs are available.

Each folder is one session, replayed in file-name order.
