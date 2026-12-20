# Security Policy

## Local-First & Permissions Design

Kestrel operates strictly locally on your Mac with **zero telemetry** and **zero outbound network requests**.

- **Why App Sandbox is disabled:** Inspecting listening TCP/UDP sockets (`lsof`), process trees (`ps`), working directories, and `.git/HEAD` metadata across your local developer projects—and optionally terminating runaway dev servers owned by your user—cannot run inside the restricted macOS App Sandbox.
- **Process termination guardrails:** `SafetyPolicy` explicitly refuses to terminate `launchd`, `kernel_task`, `WindowServer`, `Finder`, `Dock`, `loginwindow`, PID `<= 1`, or processes owned by `root` (UID `0`). Signals default to graceful `SIGTERM`, with explicit user confirmation required for `SIGKILL`.
- **Ad-hoc signing on CI:** Prebuilt release DMGs produced by GitHub Actions are ad-hoc signed (`CODE_SIGN_IDENTITY="-"`). Verify checksums via the published `.sha256` file before running `xattr -cr /Applications/Kestrel.app`.

## Reporting a Vulnerability

Please open a private security advisory on GitHub or report issues at [solomonriaz/kestrel](https://github.com/solomonriaz/kestrel/security/advisories). Do not include sensitive local paths, tokens, or process environment dumps in public issues.
