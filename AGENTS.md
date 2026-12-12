# Working on AI Usage

- Keep provider protocols in Providers, normalized data in UsageCore and UI in AIUsage.
- Preserve the existing Claude status command, its output and the settings symlink.
- Keep fixtures synthetic. Never log or commit account data, raw status payloads or credentials.
- Run `make lint test preview` before delivery. Review both PNGs and exercise expired and failed states.
- For live verification, compare native CLI allowances and reset times with the menu. Record unavailable checks explicitly.
- Keep the app local. Do not publish the bundle or enable login startup by default.
