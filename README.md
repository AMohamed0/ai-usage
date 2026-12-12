# AI Usage

A local macOS menu bar app for subscription allowances from Codex, Claude Code
and Antigravity. Click the gauge to compare remaining percentages and reset
countdowns. Hover over a countdown for the local reset date and time.
A **Low** label appears at 20% or less. Counts stay in their original units.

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
  the legacy single-bucket view to prevent duplicates.
- **Claude Code** supplies [status line data](https://code.claude.com/docs/en/statusline)
  after the first response of a signed-in subscription session. Restart an
  existing session after installation. Check `/usage` in Claude Code. The installer
  adds one guarded command after the existing `input=$(cat); ` prefix in
  `~/.claude/settings.json`. It follows the dotfiles symlink and preserves the
  original display. It skips incompatible status commands. The first reading
  requires a supported plan and a real response. Context usage is independent.
- **Google Antigravity** runs [agy usage --json](https://antigravity.google/docs/cli/commands/usage/)
  with agy 1.5.22 or newer. Compare each model group with `agy usage`.
  The [observed command envelope](https://github.com/Leopoldius/agy-plugin-manager/blob/main/docs/antigravity_usage.md)
  provides quota groups and buckets. Standalone Gemini app limits are outside
  this tracker.

Codex and Antigravity refresh at launch, on wake, every five minutes and on
manual refresh (Command-R). Both run in background tasks with independent
20-second deadlines. Claude updates through its status command. The app
rereads that local file every ten seconds and on refresh. The Claude timestamp
denotes capture time. Other-device usage can take until the next CLI response
to appear. Each CLI determines which shared allowances it reports.

The last reading is marked stale after ten minutes or a failed refresh.
Expired values disappear until reported again. If you see an error, try the
provider's native command in Terminal, check the subscription login and refresh.
Codex needs access to its own state database. Antigravity can require a local
listener. Restricted shells may block either.

## Build and maintain

Requires macOS 13+, Swift 5.9 or newer with macOS Command Line Tools, Make and
Python 3.9+. The release targets the build machine's architecture and uses an
ad hoc local signature. It is not notarized for distribution.

| Command | Result |
| --- | --- |
| `make lint` | Compile with warnings as errors and check scripts, plist and Git whitespace |
| `make build` | Create and verify a signed app in temporary storage and package it as `dist/AI Usage.zip` |
| `make test` | Build, run the Swift checks and exercise installation in a temporary home |
| `make preview` | Render sample readings to `.build/panel-light.png` and `.build/panel-dark.png` |
| `make install` | Install the bundle and connect the existing Claude status line |
| `make run` | Install and open the app |
| `make uninstall` | Remove the installed app and the exact Claude integration snippet |

Quit before updating or uninstalling. Disable launch at login before removing
the app. Installation uses the current user's Applications directory and needs
no administrator rights. If SwiftPM cannot apply its nested manifest sandbox
in an already restricted environment, this dependency-free package can be
built with `make SWIFT_FLAGS=--disable-sandbox lint test preview`.

## Architecture and privacy

`UsageCore` owns normalized windows, expiry and atomic per-provider cache files.
`Providers` owns CLI processes and response parsing. `AIUsage` owns the menu,
refresh scheduler and Claude capture entry point. Swift checks use a standalone
executable so they run with Command Line Tools without XCTest.

The tracker keeps the most recent normalized readings under
`~/Library/Application Support/AI Usage/`. Uninstallation leaves these files
in place. Delete that folder to clear readings after switching accounts.
The tracker never saves raw CLI responses, credentials, chat history or account
identifiers. It runs no web server and sends no telemetry. The provider CLIs
use their existing credentials and network connections.
