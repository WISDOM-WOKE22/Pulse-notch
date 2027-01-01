# PulseNotch documentation

Start with the PRD for the why, then FEATURES for the what. The deep-dives explain how each area works.

| Document | What it covers |
|---|---|
| [PRD.md](./PRD.md) | Product requirements: problem, goals and non-goals, phases, risks, open questions. [PRD.pdf](./PRD.pdf) is the earlier v1.1 version. |
| [FEATURES.md](./FEATURES.md) | Every feature (F1–F30) with its behaviour and acceptance criteria |
| [AGENTS.md](./AGENTS.md) | Agent integrations: hook events per agent, socket protocol, session model, approvals and safety rules |
| [LIVE_ACTIVITIES.md](./LIVE_ACTIVITIES.md) | System live activities: devices, AirPlay, AirDrop, Focus, battery |
| [MUSIC.md](./MUSIC.md) | Now Playing sources, lyrics, Up Next and their platform and legal limits |
| [SETTINGS.md](./SETTINGS.md) | Every setting, theme and interaction |
| [BLUEPRINT.md](./BLUEPRINT.md) | Research into existing notch apps that shaped the design |
| [BUILD_PLAN.md](./BUILD_PLAN.md) | Module map, milestones, session-by-session roadmap and build log |

Code comments refer to these files by name and section, for example `AGENTS.md §8.3`.

The UI is designed in Figma first. The design file is linked from the PRD; it is shared by invitation.

Paths in these documents such as `App/Sources/…` or `Packages/PulseNotchKit/…` are inside [`macos/`](../macos).
