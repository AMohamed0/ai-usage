## Summary
<!-- Briefly describe what changed and why. -->

## Verification
- [ ] `make lint test preview` passes locally (including `Tests/security.py --self-test`)
- [ ] If the menu UI changed, regenerated and reviewed `docs/*.png`
- [ ] Fixtures and screenshots contain only synthetic data (no real account data, tokens, emails or raw CLI output)

## Security & AI Disclosure
- [ ] No network calls, telemetry, third-party dependencies or unpinned GitHub Actions were introduced
- [ ] Changes to security-sensitive paths (`Integrations.swift`, `Relocation.swift`, `Commands.swift`, `scripts/`, `.github/`) are explicitly noted above
- [ ] If an AI coding agent assisted with this PR, a human reviewed the diff and verified the checks above
