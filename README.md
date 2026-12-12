<div align="center">

<img src="docs/icon.png" width="82" height="82" alt="">

# AI Usage

**See what’s left in Codex, Claude Code and Antigravity from your Mac’s menu bar.**

[Download for Apple Silicon](https://github.com/AMohamed0/ai-usage/releases/latest) &nbsp; · &nbsp; [Install](#install) &nbsp; · &nbsp; [Build from source](CONTRIBUTING.md) &nbsp; · &nbsp; [Releases](https://github.com/AMohamed0/ai-usage/releases)

<img src="docs/panel-light.png" width="316" alt="Light menu with remaining allowances and reset countdowns">
&nbsp;
<img src="docs/panel-dark.png" width="316" alt="Dark menu with separate model groups and usage windows">

macOS 13+ &nbsp; · &nbsp; Menu bar only &nbsp; · &nbsp; No API keys or telemetry

</div>

## Install

1. Sign in to at least one of the three CLIs on your Mac.
2. Unzip the [latest release](https://github.com/AMohamed0/ai-usage/releases/latest) and open **AI Usage**. For an unnotarized build, macOS may ask you to allow it in **System Settings → Privacy & Security**.
3. Choose **Install with Live Updates** to copy the app to `~/Applications` and connect your CLIs. Approve the Codex hook when prompted.

Prefer scheduled checks? Choose **Install Only**, or **Not Now** to leave the app where it is. Codex and Antigravity still refresh every five minutes. You can enable **Live updates** and **Open at login** separately in Settings.

## Reading the menu

Each row shows one allowance. **Remaining** is the percentage or count you can still use. **Reset** counts down to the next window. Hover over a countdown to see the exact time.

| In the menu | What it means |
| :--- | :--- |
| **Full** / **No ETA** | The CLI supplied no reset time. **Full** means 100% remains. **No ETA** covers other values. |
| **Low** / **Used up** | At most 20% remains, or the allowance has run out. |
| **Stale** | The last check failed or the reading is over ten minutes old. |
| **Awaiting refresh** | The reset time passed. The next reading will replace it. |

## When readings change

| Provider | Live updates | Scheduled checks |
| :--- | :--- | :--- |
| [Codex](https://developers.openai.com/codex/hooks/) | After each turn | Every 5 minutes |
| [Claude Code](https://code.claude.com/docs/en/statusline) | With each local response | Status line only |
| [Antigravity](https://antigravity.google/docs/cli/statusline/) | On status line updates | Every 5 minutes |

Press **⌘R** to check Codex and Antigravity and reload the local readings. They also refresh on launch, after wake and when you open the menu with readings over a minute old.

<details>
<summary><strong>Why does web usage look different?</strong></summary>

Claude usage from another device or the web appears after your next local Claude Code response. Codex and Antigravity pick up account changes on their next check. **Claude & GPT via Google** is a separate Antigravity allowance. The standalone Gemini app is outside its scope.

Antigravity can update one window at a time. Other windows keep their original timestamps until their next reading. Explicitly disabled windows disappear.

</details>

<details>
<summary><strong>What changes on my Mac?</strong></summary>

The app uses your signed-in CLIs. They handle credentials and network requests. AI Usage stores normalized readings in `~/Library/Application Support/AI Usage/`. It saves no transcripts, raw responses or credentials. Delete that folder to clear the cache.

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
