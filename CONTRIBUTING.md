# Contributing

You need macOS 13 or later, Swift 6 or newer with the macOS Command Line
Tools, Make and Python 3.9 or newer. Run `make lint test preview` before you
open a pull request, and look at the rendered PNGs if you changed the menu.

## Commands

| Command | Result |
| --- | --- |
| `make lint` | Compile with warnings as errors and check scripts, workflows, security invariants (`Tests/security.py`), the plist and Git whitespace |
| `make build` | Create and verify a signed app and package it as `dist/Clearance.zip` |
| `make test` | Build, run the Swift tests and exercise the installer in a temporary home |
| `make preview` | Render and check the menu in `.build/panel-*.png`, and its updating, expired, failed and settings states and the first-launch question to `.build/states-*.png` |
| `make install` | Have the built app place itself in `~/Applications` and connect the CLIs |
| `make run` | Install and open the app |
| `make uninstall` | Disconnect the CLIs and remove the app |

Quit the app before uninstalling, and turn off opening at login before removing
it. A downloaded app offers installation in `~/Applications` with or without
live updates. Replacing an existing installation requires confirmation and
preserves the saved preference. A source build targets the machine's own
architecture. If SwiftPM cannot apply its sandbox in an
already restricted environment, use
`make SWIFT_FLAGS=--disable-sandbox lint test preview`.

## Layout

The package has no external dependencies and three app modules.

- `UsageCore` holds normalized windows, expiry, merging of partial readings,
  the signals sent to the running app and the per-provider cache files.
- `Providers` runs the CLIs, parses their responses and adds or removes the app's commands in their settings.
- `Clearance` is the menu, the refresh scheduler and the entry points: `--capture-claude`,
  `--capture-agy` and `--notify-codex` for the CLIs, and `--relocate`, `--connect` and
  `--disconnect` for the installer.

Tests use [Swift Testing](https://developer.apple.com/documentation/testing),
so `swift test` runs them with a Swift 6 toolchain and the Command Line Tools
alone. `Tests/install.py` and `Tests/version.py` cover the installer and the
version rules. Keep account data, raw CLI output and credentials out of fixtures.

## Pull requests and releases

`main` changes only through pull requests. Each one needs a
[Conventional Commit](https://www.conventionalcommits.org/) title, because the
title becomes the squash commit. GitHub Actions then runs three checks with
read-only repository access and no account credentials:

- **Conventional PR title** checks the title.
- **Lint workflows and scripts** runs actionlint, ShellCheck and `Tests/security.py --self-test`.
- **Lint, test and package** treats Swift warnings as errors on Apple Silicon.
  It runs the Swift tests in debug and release, exercises the packaged app in
  temporary homes and verifies both bundle versions, the signature and checksum.
  It also runs `make preview` to check light and dark menus for missing content
  and overflow. Review the 12 PNGs in the **menu-previews** artifact for layout
  or wording issues. GitHub keeps them for seven days.

To repeat the optimized tests locally, run
`swift test -c release -Xswiftc -warnings-as-errors` after `make lint test preview`.

The owner's pull request from a branch of this repository merges itself once
all three pass, with no reviewer. It must be up to date with `main`, so update
the branch if `main` has moved. A draft waits. Pull requests from forks or
bots, runs that someone else started, and any pull request that changes
`.github/workflows` are merged by the owner.

After a merge, the release workflow reads the commit titles since the last
`v` tag. A breaking change (`!` or a `BREAKING CHANGE:` footer) raises the
major version, `feat` the minor, and `fix` or `perf` the patch. Other types
release nothing. It then builds and tests `main` again, stamps the version
into the app, generates a SLSA build provenance attestation and publishes a
GitHub release with the archive, named after the version
(`Clearance-1.0.0.zip`), and its checksum.

## Security and AI-assisted contributions

Read [AGENTS.md](AGENTS.md) and [SECURITY.md](SECURITY.md) before opening a
pull request. All contributors and coding agents must keep `Sources/` free of
network calls, keep fixtures synthetic, pin any GitHub Action to a full
40-character commit SHA and verify diffs with `make lint test preview`.
Disclose AI-assisted changes in the pull request checklist.

The branch and tag rules for this repository are kept in `.github/rulesets`.

### Signing downloads

Local builds and PRs use ad hoc signing. To sign public downloads, configure
[GitHub Actions secrets](https://docs.github.com/en/actions/how-tos/deploy/deploy-to-third-party-platforms/sign-xcode-applications)
for the release workflow.

| Secret | Value |
| --- | --- |
| `DEVELOPER_ID_P12_BASE64` | Base64-encoded Developer ID Application certificate and private key exported as a password-protected P12 |
| `DEVELOPER_ID_PASSWORD` | P12 export password |
| `ASC_KEY_BASE64` | Base64-encoded App Store Connect team API key in P8 format |
| `ASC_KEY_ID`, `ASC_ISSUER_ID` | Team key ID and issuer ID |

Set the repository variable `APPLE_NOTARIZE` to `true` to enable
[Apple notarization](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow).
Only the release signing step receives these secrets. It signs the tested app,
submits it to Apple and staples the ticket before generating the checksum.
When enabled, any missing secret or signing failure stops publication.
With the variable unset, releases keep the local ad hoc signature.
