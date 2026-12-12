# Working on AI Usage

- Keep provider protocols in Providers, normalized data in UsageCore and UI in AIUsage.
- Preserve the existing Claude status command, its output and the settings symlink.
- Keep fixtures synthetic. Never log or commit account data, raw status payloads or credentials.
- Run `make lint test preview` before delivery. Review both PNGs and exercise expired and failed states.
- For live verification, compare native CLI allowances and reset times with the menu. Record unavailable checks explicitly.
- Keep the app local. Releases stay in this private repository. Do not publish the bundle elsewhere or enable login startup by default.
- Change `main` only through pull requests with a Conventional Commit title. A green pull request merges itself, and a `feat`, `fix`, `perf` or breaking change then cuts a release. Open a draft to hold one back.
- Pull requests that change `.github/workflows` are merged by the owner. Pin actions to full commit SHAs.
