# AI Usage

A local macOS menu bar app for subscription allowances from Codex, Claude Code
and Antigravity. Click the gauge to compare remaining percentages and reset
countdowns. Hover over a countdown for the local reset date and time.
A **Low** label appears at 20% or less, **Used up** appears at 0% or 0 left,
and **Unknown** appears when a provider does not report a reset time. Counts
stay in their original units, and 5-hour windows appear before weekly windows.

## Run

On this Mac, open **AI Usage** in your user Applications folder. There is no
Dock window. Use **Settings** to enable launch at login. It defaults to off.
For a new installation, run `make run` from this repository.

The terminal diagnostic below checks the CLI connections and the last Claude
reading without opening the menu or printing raw provider responses. It returns
a nonzero status if any provider is unavailable or stale.

```sh
"$HOME/Applications/AI Usage.app/Contents/MacOS/AIUsage" --check
```

## Connections

Use the subscription login for each CLI. The app looks for Codex and agy in
`/opt/homebrew/bin`, `/usr/local/bin` and `~/.local/bin`. No API keys are needed.

- **OpenAI Codex** uses [Codex app server](https://developers.openai.com/codex/app-server/)
  over standard I/O. After initialization it requests `account/rateLimits/read`.
  Check the results against `/status`. The per-limit map takes precedence over
  the legacy single-bucket view to prevent duplicates. The installer adds a
  [Stop hook](https://developers.openai.com/codex/hooks/) to `~/.codex/hooks.json`
  that asks the running app for a fresh reading when a turn ends. Codex skips a
  new hook until you approve it, so run `/hooks` in Codex once after installing.
- **Claude Code** supplies [status line data](https://code.claude.com/docs/en/statusline)
  after the first response of a signed-in subscription session. Restart an
  existing session after installation. Check `/usage` in Claude Code. The installer
  adds one guarded command after the existing `input=$(cat); ` prefix in
  `~/.claude/settings.json`. It follows the dotfiles symlink and preserves the
  original display. It skips incompatible status commands.
- **Google Antigravity** runs [agy usage --json](https://antigravity.google/docs/cli/commands/usage/)
  with agy 1.5.22 or newer. Compare each model group with `agy usage`. During
  agy sessions the app also takes quota from the
  [status line](https://antigravity.google/docs/cli/statusline/) payload, so it
  does not launch agy for every update. The installer adds a `statusLine` entry
  with `stack_with_default` to `~/.gemini/antigravity-cli/settings.json`, which
  keeps the built-in display. An existing custom status line is left unchanged.
  Standalone Gemini app limits are outside this tracker.

Readings update as you work. The Codex hook and the two status lines notify the
running app, and bursts of events are combined. Codex and Antigravity are also
read at launch, after wake, every five minutes, on manual refresh (Command-R)
and when you open the menu with a reading older than a minute. The five-minute
read picks up usage from other devices. Claude has no such read, so usage from
other devices appears with the next Claude Code response. A provider that is
already being read is not read again, and its section shows **Updating**
beside the age of the reading on screen.

A status line event can cover only some windows. The others keep their values,
and their model group shows its own age until the next full read.

The last reading is marked stale after ten minutes or a failed refresh.
Expired values disappear until reported again. If you see an error, try the
provider's native command in Terminal, check the subscription login and refresh.
Codex needs access to its own state database. Antigravity can require a local
listener. Restricted shells may block either.

## Build and maintain

Requires macOS 13+, Swift 5.9 or newer (verified with Swift 6.4.3) with macOS
Command Line Tools, Make and Python 3.9+. The release targets the build
machine's architecture and uses an ad hoc local signature. It is not notarized
for distribution.

| Command | Result |
| --- | --- |
| `make lint` | Compile with warnings as errors and check scripts, plist and Git whitespace |
| `make build` | Create and verify a signed app in temporary storage and package it as `dist/AI Usage.zip` |
| `make test` | Build, run the Swift checks and exercise installation in a temporary home |
| `make preview` | Render sample readings to `.build/panel-*.png` and updating, expired and failed states to `.build/states-*.png` |
| `make install` | Install the bundle and connect the Claude, Codex and Antigravity integrations |
| `make run` | Install and open the app |
| `make uninstall` | Remove the installed app and the exact CLI integration entries |

Quit before updating or uninstalling. Disable launch at login before removing
the app. Installation uses the current user's Applications directory and needs
no administrator rights. If SwiftPM cannot apply its nested manifest sandbox
in an already restricted environment, this dependency-free package can be
built with `make SWIFT_FLAGS=--disable-sandbox lint test preview`.

## Contribute and release

`main` changes only through pull requests. Each one needs a
[Conventional Commit](https://www.conventionalcommits.org/) title, because the
title becomes the squash commit. GitHub Actions runs `make lint` and `make test`
on an Apple Silicon runner with the runner's own Swift toolchain, read-only
repository access and no account credentials.

A pull request that passes merges itself, with no reviewer. Open it as a draft
to hold it back. One that changes `.github/workflows` waits for the owner to
merge it, because the workflow token may not change workflows.

After a merge, the release workflow reads the commit titles since the last
`v` tag. A breaking change (`!` or a `BREAKING CHANGE:` footer) raises the
major version, `feat` the minor, and `fix` or `perf` the patch. Other types
release nothing. It then builds and tests `main` again, stamps the version
into the bundle and publishes a GitHub release with `AI-Usage.zip` and its
SHA-256 checksum.

The intended branch and tag rules are in `.github/rulesets`. Apply one with
`gh api repos/OWNER/REPO/rulesets --input .github/rulesets/main.json`. GitHub
enforces rulesets on a private repository only on a paid plan.

## Architecture and privacy

`UsageCore` owns normalized windows, expiry, merging of partial readings, the
signals sent to the running app and atomic per-provider cache files. `Providers`
owns CLI processes and response parsing. `AIUsage` owns the menu, the refresh
scheduler and the entry points the CLIs call (`--capture-claude`,
`--capture-agy` and `--notify-codex`). Swift checks use a standalone executable
so they run with Command Line Tools without XCTest.

The tracker keeps the most recent normalized readings under
`~/Library/Application Support/AI Usage/`. Uninstallation leaves these files
in place. Delete that folder to clear readings after switching accounts.
The tracker never saves raw CLI responses, credentials, chat history or account
identifiers. The Codex hook does not read what Codex sends it, and the signals
to the running app carry no data. It runs no web server and sends no telemetry. The provider CLIs
use their existing credentials and network connections.
