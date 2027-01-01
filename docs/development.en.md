# Development and Build Guide

[Back to README](../README.en.md) · [MCP Guide](mcp.en.md) · [Changelog](../CHANGELOG.md) | [简体中文](development.md)

This guide covers local build requirements, Xcode and command-line builds, Debug vs. Release differences, Git-based versioning, and the GitHub Releases workflow for Mint Player.

## Requirements

- **macOS**: 26.0 or later
- **Xcode**: Xcode with the macOS 26 SDK
- **Git**: A full clone (with commit history and tags) so the build phase can generate the app version
- **Network access**: Needed on the first build to resolve SwiftPM dependencies recorded in `MintPlayer.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`

## Local Builds

### Xcode

1. Clone the repository with full history and tags.
2. Open `MintPlayer.xcodeproj`, then select the `MintPlayer` scheme and `My Mac`.
3. Press `Command + R` to build and run.

### Command Line

Build the Debug configuration:

```sh
xcodebuild -project MintPlayer.xcodeproj -scheme MintPlayer -configuration Debug -destination 'platform=macOS' build
```

Replace `-configuration Debug` with `-configuration Release` to build Release.

For an existing shallow clone where `HEAD` has no valid version tag, fetch full history and tags before building:

```sh
git fetch --unshallow --tags
```

## Debug vs. Release Differences

| Item | Debug | Release | Isolation |
| --- | --- | --- | --- |
| App name | `Mint Player Debug.app` | `Mint Player.app` | Separate |
| Bundle ID | `dev.govo.mintplayer.debug` | `dev.govo.mintplayer` | Separate |
| MCP helper Bundle ID | `dev.govo.mintplayer.debug.mcp` | `dev.govo.mintplayer.mcp` | Separate |
| MCP socket directory | `mp-mcp-debug` | `mp-mcp` | Separate |
| Application Support directory | `MintPlayer` (SQLite & artwork cache) | `MintPlayer` (SQLite & artwork cache) | Shared |
| Preferences namespace | `dev.govo.mintplayer` / `mintPlayer` | `dev.govo.mintplayer` / `mintPlayer` | Shared |

## Versioning

During the build phase, [`Scripts/embed-git-version.sh`](../Scripts/embed-git-version.sh) derives the app version automatically from Git tags:

- If `HEAD` has a valid `vMAJOR.MINOR.PATCH` tag (no leading zeros in numeric components), that tag is displayed directly (for example, `v1.2.3`).
- Otherwise, it uses the nearest reachable valid ancestor tag plus an 8-character short commit hash (for example, `v1.2.3+g1a2b3c4d`).
- If no valid ancestor tag exists, it displays `0.0.0+g1a2b3c4d`.
- Shallow clones can only build when `HEAD` itself carries a valid version tag (`CFBundleVersion` then uses the visible commit count); otherwise run `git fetch --unshallow --tags` first.

Run the versioning test script with:

```sh
/bin/sh Scripts/test-embed-git-version.sh
```

## GitHub Releases

Pushing a valid `vMAJOR.MINOR.PATCH` tag on a commit that contains [`.github/workflows/release.yml`](../.github/workflows/release.yml) triggers GitHub Actions to:

1. Bind the app version to the pushed tag via `MINTPLAYER_RELEASE_TAG`.
2. Build an unsigned, unnotarized Universal (`arm64` and `x86_64`) Release app.
3. Verify the version and architectures, then package `MintPlayer-<tag>-macOS.dmg`.
4. Publish the release asset to [GitHub Releases](https://github.com/Gouou7/MintPlayer/releases).
