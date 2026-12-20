<div align="center">
  <img src="./docs/assets/icon.png" width="128" height="128" alt="Kestrel app icon" />
  <h1>Kestrel</h1>
  <p><strong>A native macOS process-to-project observatory &amp; port forensic deck.</strong></p>
  <p>Map listening ports straight to their owning Git repo and branch, catch CPU &amp; memory spikes before your fans spin up, and audit exposed local servers from your menu bar.</p>
  <p>
    <a href="https://github.com/solomonriaz/kestrel/actions/workflows/ci.yml"><img src="https://github.com/solomonriaz/kestrel/actions/workflows/ci.yml/badge.svg" alt="macOS CI" /></a>
    <img src="https://img.shields.io/badge/macOS-14.0%2B-111827?style=flat" alt="macOS 14.0+" />
    <img src="https://img.shields.io/badge/Swift-5.10-F05138?style=flat" alt="Swift 5.10" />
    <a href="./LICENSE"><img src="https://img.shields.io/badge/License-MIT-10B981?style=flat" alt="MIT License" /></a>
  </p>
</div>

---

## Why Kestrel?

`lsof` gives you raw PIDs. Activity Monitor gives you noisy process names. **Kestrel** answers the questions you actually ask while building software on a Mac:

- **Which repo and branch owns `:5173` right now?** Walks from each listener's working directory (and CLI arguments) to `.git/HEAD`, `.git/config`, `package.json`, `Cargo.toml`, `pyproject.toml`, `go.mod`, and `Package.swift`.
- **Did I accidentally expose Postgres or a dev server on `0.0.0.0`?** Audits every active listener for LAN exposure, exposed databases, dual-stack overlaps, colliding PIDs, and forgotten dev servers running longer than 48 hours.
- **What just spiked CPU or started leaking RAM?** Maintains a rolling baseline with **robust Median + MAD z-score** spike detection and monotonic **RSS memory-growth slope** tracking (MB/min), persisting forensic offender snapshots locally in JSONL.
- **Is it safe to kill?** `SafetyPolicy` refuses to terminate `launchd`, `kernel_task`, `WindowServer`, `Finder`, `Dock`, `loginwindow`, PID `<= 1`, and root-owned daemons—defaulting to graceful `SIGTERM` with explicit confirmation before any `SIGKILL`.

## Features

- **Menu Bar Instrument Cluster** — Live active-port count, warning badge, sparkline, LAN-exposure banner, and one-click Open / Copy URL / Stop actions.
- **Observatory (`NavigationSplitView`)** — Listening services grouped by Git repository with framework archetype badges (Vite, Next.js, Node.js, Python/FastAPI/Uvicorn, Rust, Go, Swift, Ruby, PostgreSQL, Redis, MySQL, MongoDB, Docker, Ollama, Storybook, Proxy).
- **Forensic Timeline** — Expandable snapshot cards capturing the top 5 offenders, owning project, z-score severity, and relative timestamp—plus a **Simulate Spike** button to inspect the workflow anytime.
- **Instant `⌘K` Command Palette** — Fuzzy-jump to any port, repository, view, export action, or safe stop command.
- **Markdown Snapshot Export** — One-click export of active ports, exposure audits, and recent forensic events.
- **Zero Cloud, Zero Telemetry** — Runs 100% locally. No analytics, no accounts, no background network requests.

## Architecture

```mermaid
flowchart LR
    subgraph macOS["macOS Local Signals"]
        LSOF["lsof (TCP/UDP + cwd)"]
        PS["ps (CPU, RSS, args)"]
        VM["host_statistics64"]
        GIT[".git/HEAD & manifests"]
    end

    subgraph Core["KestrelCore (SwiftPM, XCTest)"]
        LP["LsofParser"]
        PP["ProcessSnapshotParser"]
        PR["ProjectResolver"]
        CD["PortConflictDetector"]
        AD["AnomalyDetector (MAD z-score)"]
        SP["SafetyPolicy"]
        TS["TelemetryStore (actor + JSONL)"]
    end

    subgraph App["KestrelApp (SwiftUI + AppKit)"]
        MB["MenuBarExtra Popover"]
        DB["Observatory Dashboard"]
        KP["⌘K Command Palette"]
    end

    LSOF --> LP --> PR
    PS --> PP --> PR
    GIT --> PR
    VM --> AD
    PR --> CD
    PR --> AD
    PR --> SP
    CD --> TS
    AD --> TS
    TS --> MB
    TS --> DB
    TS --> KP
```

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| `⌘K` | Open Command Palette |
| `⌘R` | Refresh telemetry immediately |
| `⇧⌘P` | Pause / resume background polling |
| `⇧⌘S` | Simulate a forensic spike event |
| `⇧⌘E` | Export Markdown forensic report |
| `⌘,` | Open Settings |

## Install & Build

### Prebuilt macOS DMG (GitHub Actions)

Download `Kestrel-macOS.dmg` from the latest workflow artifact or [GitHub Releases](https://github.com/solomonriaz/kestrel/releases), drag **Kestrel.app** into `/Applications`, and verify the `.sha256` checksum.

> Because CI builds are ad-hoc signed (`CODE_SIGN_IDENTITY="-"`), clear the quarantine attribute once before first launch if Gatekeeper prompts:
> ```bash
> xattr -cr /Applications/Kestrel.app
> ```

### Build from Source (macOS 14+, Xcode 16+)

```bash
git clone https://github.com/solomonriaz/kestrel.git
cd kestrel
swift test --parallel
brew install xcodegen   # if not installed
make dmg                # outputs build/release/Kestrel-macOS.dmg
```

## Security & Sandbox Note

Kestrel ships unsandboxed (`com.apple.security.app-sandbox = false`) because macOS prevents sandboxed apps from reading socket/cwd ownership across your developer processes or sending `SIGTERM` to external servers. Read [SECURITY.md](./SECURITY.md) for the full guardrail specification.

---

<p align="center">
  Part of a local-first open-source macOS suite by <a href="https://github.com/solomonriaz">Solomon</a>:<br/>
  <strong>Kestrel</strong> · <a href="https://github.com/solomonriaz/calibre">Calibre</a> · <a href="https://github.com/solomonriaz/sluice">Sluice</a>
</p>
