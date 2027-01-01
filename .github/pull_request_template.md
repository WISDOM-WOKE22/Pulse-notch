## What this changes

<!-- One or two sentences. Link the issue: "Fixes #123". -->

## How I checked it

<!-- Tests added or run, and what you did in the running app. For UI changes, add before/after screenshots and say which clicks or keys you tried. -->

## Checklist

- [ ] `make test` passes
- [ ] The app builds and the change works in it (`make run`)
- [ ] Nothing can approve an agent's request without the user, and failures still fall back to the agent's own prompt
- [ ] No personal paths, tokens or prompts in new fixtures
- [ ] Docs in `docs/` updated if behaviour changed
- [ ] A line added under **Unreleased** in `CHANGELOG.md` (if users would notice)
