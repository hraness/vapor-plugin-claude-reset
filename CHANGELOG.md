# Changelog

## 0.1.1

- Migrated macOS releases to the shared notarized SwiftPM release pipeline (`hraness/.github/.github/workflows/macos-swiftpm-release.yml@main`) with automatic Xcode 16.3+ `notarytool` selection and Individual Apple API key support.
- Added `CHANGELOG.md` release notes extraction and SHA-256 verification metadata to published GitHub Releases.

## 0.1.0

- Initial release of `VaporClaudeReset.app` and `vapor-plugin-claude-reset` for claiming Claude weekly quota resets via `vapord`.
