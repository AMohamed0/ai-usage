<div align="center">

<img src="docs/icon.png" width="82" height="82" alt="">

# Clearance

Check your **Codex**, **Claude Code** and **Antigravity** limits from the macOS menu bar.

[![Release](https://github.com/AMohamed0/clearance/actions/workflows/release.yml/badge.svg)](https://github.com/AMohamed0/clearance/releases/latest) [![macOS 13 or later](https://img.shields.io/badge/macOS-13%2B-informational)](#install) [![Swift 6](https://img.shields.io/badge/Swift-6-orange)](CONTRIBUTING.md)

[Install](#install) &nbsp;·&nbsp; [Releases](https://github.com/AMohamed0/clearance/releases/latest) &nbsp;·&nbsp; [Menu guide](#reading-the-menu) &nbsp;·&nbsp; [Build](CONTRIBUTING.md)

<img src="docs/panel-light.png" width="316" alt="Clearance menu in light mode showing OpenAI Codex, Claude Code and Google Antigravity allowance bars, percentages and reset countdowns">
<img src="docs/panel-dark.png" width="316" alt="Clearance menu in dark mode showing separate model groups, low and used-up states, and remaining counts">

Apple Silicon &nbsp;·&nbsp; Local only &nbsp;·&nbsp; No telemetry

</div>

## Install

Sign in to at least one CLI on your Mac, then install the [latest release](https://github.com/AMohamed0/clearance/releases/latest) with `curl`. Downloading in Terminal avoids the macOS quarantine prompt on unnotarized builds.

```sh
curl -fsSL https://raw.githubusercontent.com/AMohamed0/clearance/main/scripts/install.sh | sh
```

This installs Clearance to `~/Applications/Clearance.app` and verifies the archive against the SHA-256 published with that release (catching a damaged download, not a tampered release). Open **Clearance** from **Applications** once it finishes. To pin a version or install to `/Applications`:

```sh
curl -fsSL https://raw.githubusercontent.com/AMohamed0/clearance/main/scripts/install.sh | CLEARANCE_VERSION=1.0.2 CLEARANCE_INSTALL_DIR=/Applications sh
```

If you download the ZIP from [Releases](https://github.com/AMohamed0/clearance/releases/latest) in a browser instead, drag **Clearance** to **Applications** in Finder and allow it under **System Settings → Privacy & Security** if macOS blocks it.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/states-setup-dark.png">
    <img src="docs/states-setup-light.png" width="260" alt="First-launch dialog asking whether to turn on live updates, with Turn On and Not Now">
  </picture>
</p>

- **Turn On** connects your CLIs so readings update as you work. Approve the Codex hook when prompted.
- **Not Now** leaves your CLI settings alone. Codex and Antigravity still refresh every five minutes.

You can turn **Live updates** and **Open at login** on or off separately in **Settings**.

## Reading the menu

<p align="center">
  <img src="docs/allowance.svg" width="640" alt="Annotated menu row showing a 5-hour window, an 83% remaining bar and percentage, and a 2h 1m reset countdown">
</p>

The bar shows how much you have left. Some limits show a count instead of a percentage. Hover over a countdown to see the exact reset time.

| In the menu | What it means |
| :--- | :--- |
| **Full** | You have 100% left and the CLI gave no reset time. |
| **No ETA** | The CLI gave a remaining count or a percentage below 100%, but no reset time. |
| **Low** / **Used up** | At 20% or less you’ll see **Low**. At zero you’ll see **Used up**. |
| **Stale** | The last check failed or the reading is over ten minutes old. |
| **Awaiting refresh** | The reset time passed. The next reading will replace it. |

<details>
<summary><strong>What happens when a check fails?</strong></summary>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/states-dark.png">
    <img src="docs/states-light.png" width="358" alt="Menu stale and error states: Codex updating, Claude Code awaiting refresh after an expired window, and Antigravity keeping last known amounts after a timeout">
  </picture>
</p>

A timeout leaves the last known amounts visible with a **Stale** label. Once a window expires, **Awaiting refresh** replaces the old amount. Press **⌘R** to retry Codex and Antigravity. For Claude Code, send a message in your local CLI.

</details>

## When readings change

<p align="center">
  <img src="docs/updates.svg" width="640" alt="How each CLI updates Clearance: OpenAI Codex uses a Stop hook to trigger checks plus 5-minute and Command-R checks; Claude Code updates only via its status line with no background checks; Google Antigravity uses its status line plus 5-minute and Command-R checks">
</p>

With **Live updates** on, [Codex](https://developers.openai.com/codex/hooks/) triggers a check after each turn. [Claude Code](https://code.claude.com/docs/en/statusline) and [Antigravity](https://antigravity.google/docs/cli/statusline/) report usage through their status lines.

**⌘R** checks Codex and Antigravity and reloads the latest saved Claude reading. Clearance also checks Codex and Antigravity at launch, after wake and when you open the menu with readings over a minute old.

<details>
<summary><strong>Why does web usage look different?</strong></summary>

Claude usage from another device or the web appears after your next local Claude Code response. Codex and Antigravity pick up account changes on their next check. **Claude & GPT via Google** is a separate Antigravity allowance. The standalone Gemini app is outside its scope.

Antigravity can update one window at a time. Other windows keep their original timestamps until their next reading. Explicitly disabled windows disappear.

</details>

<details>
<summary><strong>What changes on my Mac?</strong></summary>

The app uses your signed-in CLIs. You don’t need API keys. They handle credentials and network requests. Clearance stores normalized readings in `~/Library/Application Support/Clearance/`. It saves no transcripts, raw responses or credentials. Delete that folder to clear the cache.

| Settings file | Live updates |
| :--- | :--- |
| `~/.claude/settings.json` | Extends a compatible status line or adds a silent one. |
| `~/.codex/hooks.json` | Appends a Stop hook that signals the app without reading its input. |
| `~/.gemini/antigravity-cli/settings.json` | Adds a status line alongside the default display. Keeps an existing custom one. |

Settings symlinks stay intact. Turn off **Live updates** to remove the commands. If a file cannot be updated, fix its permissions or format and choose **Retry**. Turn off **Open at login** before removing the app.

</details>

<details>
<summary><strong>How can I verify a reading or a download?</strong></summary>

Compare the menu with `/status` in Codex, `/usage` in Claude Code or `agy usage`. The app looks for `codex` and `agy` in `/opt/homebrew/bin`, `/usr/local/bin` and `~/.local/bin`. Use Antigravity CLI 1.5.22 or later.

Run a local check without opening the menu.

```sh
"$HOME/Applications/Clearance.app/Contents/MacOS/Clearance" --check
```

To verify a release, download the ZIP and its matching checksum into the same folder. Run this there with the version you downloaded.

```sh
shasum -a 256 -c Clearance-1.0.0.zip.sha256
gh attestation verify Clearance-1.0.0.zip --owner AMohamed0
```

</details>

---

[Contributing](CONTRIBUTING.md) &nbsp;·&nbsp; [Security](SECURITY.md) &nbsp;·&nbsp; [Build status](https://github.com/AMohamed0/clearance/actions/workflows/ci.yml)
