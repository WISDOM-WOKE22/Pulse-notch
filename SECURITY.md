# Security Policy

PulseNotch sits between you and AI agents that can run commands on your Mac, so we take security reports seriously.

## Supported versions

PulseNotch is pre-release. Security fixes go into `main` and the next release.

## Reporting a vulnerability

**Please don't open a public issue.** Report it privately through GitHub:

1. Go to the repository's **Security** tab.
2. Click **Report a vulnerability** to open a private security advisory.

Include what you found, how to reproduce it, which macOS and PulseNotch versions are affected, and what an attacker could do with it. We aim to reply within 7 days and to agree on a disclosure date with you once a fix is ready.

## What counts

We especially want to hear about anything that breaks these guarantees:

- **Approvals:** a permission request gets approved without the user clicking Allow, or any URL scheme, socket message, MCP tool, App Intent or API can approve one.
- **Fail safe:** a timeout, crash, malformed payload or socket error turns into "allow".
- **Local socket:** another user or process can connect to `pulse.sock`, read events or send decisions (it should be mode `0600` and check the peer's user ID).
- **Config changes:** the hook installer changes entries it doesn't own, or writes without a backup.
- **Privacy:** commands, file paths, prompts, replies or secrets are written to disk or leave the Mac without an opt-in, or a secret isn't masked before display.
- **Helpers:** the bundled CLI tools or the Now Playing helper can be used to run code inside another process.

Out of scope: problems that need an attacker who already runs code as your user with full disk access, and reports from automated scanners without a working example.
