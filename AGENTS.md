# Working on Clearance

- Keep provider protocols in Providers, normalized data in UsageCore and UI in Clearance.
- Preserve the existing Claude status command, its output and the settings symlink.
- Keep fixtures synthetic. Never log or commit account data, raw status payloads or credentials.
- Run `make lint test preview` before delivery. Review both PNGs and exercise expired and failed states.
- For live verification, compare native CLI allowances and reset times with the menu. Record unavailable checks explicitly.
- Keep the app local: no server, telemetry or network calls of its own. Ship the bundle only through this repository's GitHub releases. Do not enable login startup by default.
- The repository is public. Keep `docs/` screenshots on fixture values, and regenerate them with `make preview` when the menu changes.
- Change `main` only through pull requests with a Conventional Commit title. A green pull request merges itself, and a `feat`, `fix`, `perf` or breaking change then cuts a release. Open a draft to hold one back.
- Pull requests that change `.github/workflows` are merged by the owner. Pin actions to full commit SHAs.
