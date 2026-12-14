# Antigravy & agy-ka

One-command setup for **Karulito** specialty AI models across your terminal (`agy-ka`) and desktop (**Antigravy**) on **macOS, Linux, and Windows**, with zero repo cloning, zero required local Node.js runtime, and zero changes to your default Google sign-in.

## Quick Install

**macOS & Linux:**

```bash
curl -fsSL https://karulito-gateway.vercel.app/install.sh | bash
```

**Windows (PowerShell):**

```powershell
irm https://karulito-gateway.vercel.app/install.ps1 | iex
```

The installer automatically detects what is installed on your machine:
- **CLI only:** installs `agy-ka` into your existing CLI `bin` directory (`PATH`) and keeps everything CLI-focused.
- **Desktop App only:** creates the **Antigravy** launcher for your OS (macOS `~/Applications/Antigravy.app`, Linux `~/.local/share/applications/antigravy.desktop`, or Windows Start Menu shortcut).
- **Both installed:** configures both `agy-ka` and **Antigravy** side by side.

## Architecture

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/architecture-dark.png">
  <img alt="Antigravy and agy-ka Architecture" src="docs/architecture-light.png">
</picture>

> Interactive viewer: [`docs/architecture.html`](docs/architecture.html) (open locally in any browser for light/dark themes, route lens, and source links).

## Karulito Model Roster

| Model Name | Specialty | Context Window |
| :--- | :--- | :--- |
| `Karulito Auto` | Smart multi-model routing for everyday tasks | 256K |
| `Karulito Senior Developer` | Deep coding & agentic software engineering | 1M |
| `Karulito Architect` | Frontier reasoning, system design & orchestration | 1M |
| `Karulito Code Agent` | Multi-turn tool calling & iterative code edits | 262K |
| `Karulito Tool Specialist` | Constrained tool-calling & structured automation | 1M |
| `Karulito Writer` | Long-form drafting, reasoning & documentation | 256K |
| `Karulito General` | General-purpose assistant & versatile Q&A | 200K |
| `Karulito Fast` | Ultra-low-latency edits & quick iterations | 1M |
| `Karulito Multimodal` | Text, image, video, audio & PDF comprehension | 1M |
| `Karulito Vision Pro` | High-capacity visual & UI reasoning | 1M |
| `Karulito Omni` | Omni-modal perception & context analysis | 256K |

## Commands (`agy-ka`)

| Command | Description |
| :--- | :--- |
| `agy-ka` | Launch an interactive CLI session with Karulito models |
| `agy-ka -p "..." --model "Karulito Auto"` | Run a one-shot headless prompt |
| `agy-ka models` | List available Karulito specialty models |
| `agy-ka app [--restart]` | Launch **Antigravy** desktop app (available when desktop app is installed) |
| `agy-ka enable` | Set Karulito models as the global default in `~/.antigravity/settings.json` |
| `agy-ka disable` | Restore your original `~/.antigravity/settings.json` (Google sign-in default) |
| `agy-ka status` | Check Karulito Gateway connectivity and global mode |
| `agy-ka uninstall` | Cleanly remove installed shims/shortcuts and restore default settings |

## Notes & Policy

- **Side-by-side coexistence:** Normal `agy` and the standard desktop app stay on your Google sign-in unless you explicitly run `agy-ka enable`.
- **Single-instance desktop lock:** Close any open desktop app windows before launching **Antigravy** (or run `agy-ka app --restart` if CLI is also installed).
- **Custom Linux desktop extract path:** If you extracted the Linux desktop archive outside standard locations (`~/.local/opt/antigravity`, `~/Applications`, `/opt`), run the installer with `ANTIGRAVY_APP_PATH=/path/to/Antigravity curl -fsSL https://karulito-gateway.vercel.app/install.sh | bash`.
- **Privacy & Acceptable Use:** See [SECURITY.md](SECURITY.md). Prompts routed through Karulito models may be logged to improve services; do not send secrets or sensitive data, and do not probe backend routing infrastructure.

## Development & Tests

```powershell
npm test
```
