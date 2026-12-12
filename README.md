<div align="center">

<img src="docs/icon.png" width="82" height="82" alt="">

# AI Usage

Check your **Codex**, **Claude Code** and **Antigravity** limits from the macOS menu bar.

[Download](https://github.com/AMohamed0/ai-usage/releases/latest) &nbsp; · &nbsp; [Install](#install) &nbsp; · &nbsp; [Menu guide](#reading-the-menu) &nbsp; · &nbsp; [Build](CONTRIBUTING.md)

<img src="docs/panel-light.png" width="316" alt="Light menu with remaining allowances and reset countdowns">
<img src="docs/panel-dark.png" width="316" alt="Dark menu with separate model groups and usage windows">

macOS 13+ &nbsp; · &nbsp; Apple Silicon &nbsp; · &nbsp; No telemetry

</div>

## Install

Sign in to at least one CLI on your Mac. Unzip the [latest release](https://github.com/AMohamed0/ai-usage/releases/latest) and open **AI Usage**. If macOS blocks an unnotarized build, check **System Settings → Privacy & Security**.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/states-setup-dark.png">
    <img src="docs/states-setup-light.png" width="260" alt="First launch offers Install with Live Updates, Install Only and Not Now">
  </picture>
</p>

- **Install with Live Updates** copies the app to `~/Applications` and connects your CLIs. Approve the Codex hook when prompted.
- **Install Only** copies the app without changing CLI settings. Codex and Antigravity still refresh every five minutes.
- **Not Now** runs the app where it is.

You can turn **Live updates** and **Open at login** on or off separately in **Settings**.

## Reading the menu

<p align="center">
  <img src="docs/allowance.svg" width="640" alt="The five-hour window has 83% left and resets in 2 hours and 1 minute">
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
    <img src="docs/states-light.png" width="358" alt="Claude Code awaits a fresh reading and Antigravity shows the last known amounts after a timeout">
  </picture>
</p>

A timeout leaves the last known amounts visible with a **Stale** label. Once a window expires, **Awaiting refresh** replaces the old amount. Press **⌘R** to retry Codex and Antigravity. For Claude Code, send a message in your local CLI.

</details>

## When readings change

<p align="center">
  <img src="docs/updates.svg" width="640" alt="All three CLIs support live updates. Only Codex and Antigravity also refresh every five minutes.">
</p>

With **Live updates** on, [Codex](https://developers.openai.com/codex/hooks/) triggers a check after each turn. [Claude Code](https://code.claude.com/docs/en/statusline) and [Antigravity](https://antigravity.google/docs/cli/statusline/) report usage through their status lines.

**⌘R** checks Codex and Antigravity and reloads the latest saved Claude reading. AI Usage also checks Codex and Antigravity at launch, after wake and when you open the menu with readings over a minute old.

<details>
<summary><strong>Why does web usage look different?</strong></summary>

Claude usage from another device or the web appears after your next local Claude Code response. Codex and Antigravity pick up account changes on their next check. **Claude & GPT via Google** is a separate Antigravity allowance. The standalone Gemini app is outside its scope.

Antigravity can update one window at a time. Other windows keep their original timestamps until their next reading. Explicitly disabled windows disappear.

</details>

<details>
<summary><strong>What changes on my Mac?</strong></summary>

The app uses your signed-in CLIs. You don’t need API keys. They handle credentials and network requests. AI Usage stores normalized readings in `~/Library/Application Support/AI Usage/`. It saves no transcripts, raw responses or credentials. Delete that folder to clear the cache.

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
"$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" --check
```

To verify a release, download the ZIP and its matching checksum into the same folder. Run this there with the version you downloaded.

```sh
shasum -a 256 -c AI-Usage-1.2.3.zip.sha256
```

</details>

---

[Contributing](CONTRIBUTING.md) &nbsp; · &nbsp; [Security](SECURITY.md) &nbsp; · &nbsp; [Build status](https://github.com/AMohamed0/ai-usage/actions/workflows/ci.yml)
