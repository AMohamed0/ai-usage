<div align="center">

<img src="docs/icon.png" width="96" height="96" alt="">

# AI Usage

**Your Codex, Claude Code and Antigravity allowances, in the macOS menu bar.**

See what is left and when it resets, without leaving your work.

[![Release](https://github.com/AMohamed0/ai-usage/actions/workflows/release.yml/badge.svg)](https://github.com/AMohamed0/ai-usage/releases/latest)
![macOS 13 or later](https://img.shields.io/badge/macOS-13%2B-informational)
![Swift 6](https://img.shields.io/badge/Swift-6-orange)

<br>

<img src="docs/panel-light.png" width="330" alt="The AI Usage menu in light mode, with a bar, a remaining percentage and a reset countdown for each Codex, Claude Code and Antigravity allowance">
&nbsp;&nbsp;
<img src="docs/panel-dark.png" width="330" alt="The same menu in dark mode">

</div>

## What you get

- **Every allowance in one place.** The 5-hour, daily and weekly windows of each provider, with a countdown to the reset.
- **Live readings.** The CLIs you already use report in as you work. There is nothing to refresh.
- **No guessing.** Each reading shows its age, and one that is out of date says so.
- **Private.** Everything stays on your Mac. No API keys, no server, no telemetry.
- **Out of the way.** Menu bar only: no Dock icon, no window, and it opens at login only if you turn that on.

| In the menu | Meaning |
| --- | --- |
| **Low** | 20% or less is left |
| **Used up** | Nothing is left until the reset |
| **Stale** | The reading is over ten minutes old, or the last refresh failed |
| **Awaiting refresh** | The reset time has passed and the new allowance is not reported yet |
| **Unknown** | The provider gave no reset time |

## Install

You need macOS 13 or later on Apple Silicon, and at least one of the `codex`, `claude` and `agy` CLIs signed in with a subscription.

1. Download the latest [release](https://github.com/AMohamed0/ai-usage/releases/latest) and unzip it.
2. Open **AI Usage**. The app is not notarized, so macOS blocks the first launch: allow it under **System Settings > Privacy & Security**.
3. Choose **Turn On** when it asks about live updates.

The app then moves itself to `~/Applications` and connects the CLIs. Codex asks you to approve its new hook the next time it starts. **Settings > Live updates** turns it all off and removes everything the app added.

<details>
<summary><b>What the app changes</b></summary>
<br>

One addition to each file. Nothing needs administrator rights.

| File | Change |
| --- | --- |
| `~/.claude/settings.json` | Extends your status line command so the app sees the same input. Its display is unchanged. With no status line, adds one that shows nothing. |
| `~/.codex/hooks.json` | Adds a Stop hook. Existing hooks are kept. |
| `~/.gemini/antigravity-cli/settings.json` | Adds a `statusLine` with `stack_with_default`, which keeps the built-in display. An existing custom status line is left alone. |

- Key order, numbers and text elsewhere in each file stay as they were, and symlinked files are followed, so settings kept in a dotfiles repository stay where they are.
- Nothing changes until you choose **Turn On**. With **Not Now**, the app stays where it is and reads Codex and Antigravity every five minutes.
- The commands point at the app in `~/Applications`, or in `/Applications` if you put it there yourself. A copy opened from anywhere else moves to `~/Applications` first, replaces an older copy and closes it.
- Each command checks that the app is still there, so the CLIs keep working if you delete it.
- The app looks for `codex` and `agy` in `/opt/homebrew/bin`, `/usr/local/bin` and `~/.local/bin`, and `agy` must be 1.5.22 or newer.

</details>

<details>
<summary><b>Build from source</b></summary>
<br>

With Swift 6, the Command Line Tools and Python 3.9 or later:

```sh
git clone https://github.com/AMohamed0/ai-usage.git
cd ai-usage
make run
```

This builds the app, installs it to `~/Applications` and opens it. A local build is not blocked by macOS. `make uninstall` removes the app and its additions to the CLI settings.

</details>

<details>
<summary><b>Verify a download</b></summary>
<br>

Each release has an archive named after its version and a SHA-256 checksum:

```sh
shasum -a 256 -c AI-Usage-1.2.3.zip.sha256
```

</details>

## How it stays current

| Provider | Live update | Scheduled read |
| --- | --- | --- |
| OpenAI Codex | When a turn ends | Every five minutes |
| Claude Code | With each response | None |
| Google Antigravity | With each status line update | Every five minutes |

Codex and Antigravity are also read at launch, after wake, on Command-R, and when you open the menu with a reading over a minute old.

<details>
<summary><b>Sources and limits</b></summary>
<br>

| Provider | Read from | Live signal |
| --- | --- | --- |
| OpenAI Codex | [`codex app-server`](https://developers.openai.com/codex/app-server/), method `account/rateLimits/read` | [Stop hook](https://developers.openai.com/codex/hooks/) |
| Claude Code | [Status line](https://code.claude.com/docs/en/statusline) `rate_limits` | The same status line |
| Google Antigravity | [`agy usage --json`](https://antigravity.google/docs/cli/commands/usage/) | [Status line](https://antigravity.google/docs/cli/statusline/) `quota` |

- Claude Code has no command to read limits on demand, so usage from another device appears with your next Claude Code response. For the other two, the scheduled read picks it up.
- An Antigravity status line update can cover only some windows. The rest keep their values, and their model group shows its own age until the next full read.
- A burst of updates counts as one, and a provider that is already being read is not read again.
- Counts stay in their original units when a provider reports a number, not a percentage.
- Limits of the standalone Gemini app are not tracked.

To check a reading, compare it with `/status` in Codex, `/usage` in Claude Code or `agy usage`.

</details>

## Privacy

- The app stores one normalized reading per provider in `~/Library/Application Support/AI Usage/`. Delete that folder to clear them.
- It never saves raw CLI output, credentials, chat history or account identifiers.
- The Codex hook does not read what Codex sends it, and the signals to the running app carry no data.
- The provider CLIs use their own credentials and network connections. The app makes no connections of its own.

## Troubleshooting

Print one line per provider, without opening the menu:

```sh
"$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" --check
```

If a provider fails, run its own command in Terminal and check that the CLI is signed in.

## Contributing

`make lint test preview` runs every check. [CONTRIBUTING.md](CONTRIBUTING.md) covers the commands, the code layout and how releases are cut. To report a vulnerability, see [SECURITY.md](SECURITY.md).
