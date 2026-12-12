# Working on Clearance

## Architecture & Scope
- Keep provider protocols in `Providers`, normalized data in `UsageCore` and UI in `Clearance`.
- Preserve the existing Claude status command, its output and the settings symlink.
- Keep the app strictly local: no server, telemetry, crash reporting or network calls of its own (`Tests/security.py` enforces this on `Sources/`). Ship the bundle only through this repository's GitHub releases. Do not enable login startup by default.
- Do not add third-party SwiftPM dependencies or non-GitHub-owned GitHub Actions without explicit owner approval.

## Security Rules for Agents & Contributors
- Keep fixtures synthetic. Never read, log, paste or commit real account data, raw CLI payloads, credentials, API keys, OAuth tokens, real email addresses or local paths from `~/.claude`, `~/.codex` or `~/.gemini`.
- Never weaken or bypass rulesets, branch/tag protection, secret scanning, workflow `permissions:`, SHA pinning, code-signing verification, symlink protections or `Tests/security.py`.
- Never use `pull_request_target` or interpolate untrusted `${{ github.event.* }}` values directly inside workflow `run:` commands; pass them through `env:`.
- Pin every GitHub Action in `.github/workflows/` to a full 40-character commit SHA. Pull requests that change `.github/workflows/` are always merged by the owner.
- Flag any changes to security-sensitive paths (`Sources/Providers/Integrations.swift`, `Sources/Clearance/Relocation.swift`, `Sources/Providers/Commands.swift`, `scripts/`, `.github/`) clearly in the PR description.

## Verification & Releases
- Run `make lint test preview` before delivery. Review the rendered PNGs and exercise expired and failed states.
- For live verification, compare native CLI allowances and reset times with the menu. Record unavailable checks explicitly.
- The repository is public. Keep `docs/` screenshots on fixture values, and regenerate them with `make preview` when the menu changes.
- Change `main` only through pull requests with a Conventional Commit title. A green pull request from the owner merges itself unless it is a draft or touches `.github/workflows/`, and a `feat`, `fix`, `perf` or breaking change then cuts a release. Open a draft to hold one back.
