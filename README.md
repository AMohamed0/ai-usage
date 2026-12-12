# AI Usage

[![Release](https://github.com/AMohamed0/ai-usage/actions/workflows/release.yml/badge.svg)](https://github.com/AMohamed0/ai-usage/actions/workflows/release.yml)

A macOS menu bar app that shows how much of your OpenAI Codex, Claude Code and
Google Antigravity subscription allowances is left, and when each one resets.
It reads the figures from the CLIs you already use, updates as you work, and
keeps everything on your Mac.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/panel-dark.png">
  <img src="docs/panel-light.png" width="358" alt="The AI Usage menu with remaining percentages and reset countdowns for Codex, Claude Code and Antigravity">
</picture>

The picture uses sample values.

## What it shows

- The remaining share of each allowance window, such as 5 hours or weekly,
  and a countdown to its reset. Hover over a countdown for the local date and time.
- **Low** at 20% or less, **Used up** at zero, and **Unknown** when a provider
  does not report a reset time.
- The age of each reading. A reading is marked **Stale** after ten minutes or a
  failed refresh, and a section shows **Updating** while it is being read.
- Counts in their original units when a provider reports a number, not a percentage.

There is no Dock icon or window. **Settings** has an option to open at login,
which is off by default.

## Requirements

- macOS 13 or later.
- At least one of the `codex`, `claude` and `agy` CLIs, signed in with a
  subscription. No API keys are used. The app looks for `codex` and `agy` in
  `/opt/homebrew/bin`, `/usr/local/bin` and `~/.local/bin`. `agy` must be
  1.5.22 or newer.
- To build: Swift 5.9 or newer with the macOS Command Line Tools, Make and
  Python 3.9 or newer.

## Install

### From source

```sh
git clone https://github.com/AMohamed0/ai-usage.git
cd ai-usage
make run
```

This builds the app, installs it to `~/Applications/AI Usage.app`, opens it and
connects the three CLIs. It needs no administrator rights. The installer makes
one change to each of these files and `make uninstall` removes exactly that change:

| File | Change |
| --- | --- |
| `~/.claude/settings.json` | Adds one guarded command to an existing status line command that starts with `input=$(cat); `. The display is unchanged. Other status lines are left alone. |
| `~/.codex/hooks.json` | Adds a Stop hook. Existing hooks are kept. |
| `~/.gemini/antigravity-cli/settings.json` | Adds a `statusLine` with `stack_with_default`, which keeps the built-in display. An existing custom status line is left alone. |

Symlinked files are followed, so settings kept in a dotfiles repository stay
where they are. Two steps remain after installing:

1. Run `/hooks` in Codex and approve the new hook. Codex skips a hook until you do.
2. Restart any open Claude Code session. Its first reading arrives with the
   next response.

### Prebuilt app

Each [release](https://github.com/AMohamed0/ai-usage/releases) has
`AI-Usage.zip` for Apple Silicon and its SHA-256 checksum:

```sh
shasum -a 256 -c AI-Usage.zip.sha256
```

The app has an ad hoc signature and is not notarized, so macOS blocks it the
first time. Allow it under **System Settings > Privacy & Security**. The
prebuilt app does not connect the CLIs. Without the source install, Codex and
Antigravity are still read every five minutes and Claude Code is not read at all.

## How readings stay current

| Provider | Read from | Live update | Scheduled read |
| --- | --- | --- | --- |
| OpenAI Codex | [`codex app-server`](https://developers.openai.com/codex/app-server/), method `account/rateLimits/read` | [Stop hook](https://developers.openai.com/codex/hooks/) when a turn ends | Every five minutes |
| Claude Code | [Status line](https://code.claude.com/docs/en/statusline) `rate_limits` | Each status line update | None |
| Google Antigravity | [`agy usage --json`](https://antigravity.google/docs/cli/commands/usage/) | [Status line](https://antigravity.google/docs/cli/statusline/) `quota` | Every five minutes |

Codex and Antigravity are also read at launch, after wake, on manual refresh
(Command-R) and when you open the menu with a reading older than a minute.
The scheduled read picks up usage from other devices. Claude Code has no
command to read limits on demand, so usage from other devices appears with the
next Claude Code response.

Details worth knowing:

- Bursts of events are combined, and a provider that is already being read is
  not read again.
- An Antigravity status line event can cover only some windows. The others
  keep their values, and their model group shows its own age until the next
  full read.
- A window whose reset time has passed shows **Awaiting refresh** until it is
  reported again.
- The Codex per-limit map takes precedence over the legacy single-bucket view.
- Limits of the standalone Gemini app are not tracked.

To check a reading, compare it with `/status` in Codex, `/usage` in Claude Code
or `agy usage`.

## Troubleshooting

This prints one line per provider without opening the menu or printing raw
responses. It exits with a nonzero status if a provider is unavailable or stale:

```sh
"$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" --check
```

If a section shows an error, run the provider's own command in Terminal and
check that the CLI is signed in. Codex needs access to its state database and
Antigravity can need a local listener, so a restricted shell may block either.

## Privacy

The app keeps the latest normalized reading for each provider in
`~/Library/Application Support/AI Usage/`. It never saves raw CLI responses,
credentials, chat history or account identifiers. The Codex hook does not read
what Codex sends it, and the signals to the running app carry no data. The app
runs no server and sends no telemetry. The provider CLIs use their own
credentials and network connections.

Uninstalling leaves the readings in place. Delete that folder to clear them,
for example after switching accounts.

## Development

| Command | Result |
| --- | --- |
| `make lint` | Compile with warnings as errors and check scripts, workflows, the plist and Git whitespace |
| `make build` | Create and verify a signed app and package it as `dist/AI Usage.zip` |
| `make test` | Build, run the Swift checks and exercise the installer in a temporary home |
| `make preview` | Render sample readings to `.build/panel-*.png` and updating, expired and failed states to `.build/states-*.png` |
| `make install` | Install the app and connect the CLIs |
| `make run` | Install and open the app |
| `make uninstall` | Remove the app and the installer's changes |

Quit the app before updating or uninstalling, and turn off opening at login
before removing it. A build targets the machine's own architecture. If SwiftPM
cannot apply its sandbox in an already restricted environment, use
`make SWIFT_FLAGS=--disable-sandbox lint test preview`.

The package has no dependencies and three modules:

- `UsageCore` holds normalized windows, expiry, merging of partial readings,
  the signals sent to the running app and the per-provider cache files.
- `Providers` runs the CLIs and parses their responses.
- `AIUsage` is the menu, the refresh scheduler and the entry points the CLIs
  call: `--capture-claude`, `--capture-agy` and `--notify-codex`.

The Swift checks are a standalone executable, so they run with the Command
Line Tools alone, without XCTest. Fixtures are synthetic.

## Contributing and releases

`main` changes only through pull requests. Each one needs a
[Conventional Commit](https://www.conventionalcommits.org/) title, because the
title becomes the squash commit. GitHub Actions runs `make lint` and `make test`
on an Apple Silicon runner with the runner's own Swift toolchain, read-only
repository access and no account credentials.

A pull request from a branch of this repository merges itself once it passes,
with no reviewer. A draft waits. Pull requests from forks, and any that change
`.github/workflows`, are merged by the owner.

After a merge, the release workflow reads the commit titles since the last
`v` tag. A breaking change (`!` or a `BREAKING CHANGE:` footer) raises the
major version, `feat` the minor, and `fix` or `perf` the patch. Other types
release nothing. It then builds and tests `main` again, stamps the version
into the app and publishes a GitHub release with `AI-Usage.zip` and its
checksum.

The branch and tag rules for this repository are kept in `.github/rulesets`.

## Security

See [SECURITY.md](SECURITY.md) to report a vulnerability.
