# Mint Player

English | [简体中文](README.md)

<img src="docs/images/MintPlayer-Icon-v2.png" alt="Mint Player logo" width="120">

Mint Player is a native macOS local music player for macOS 26, using the Liquid Glass design language. It scans the local folders you choose to build its library and only reads audio files; it never modifies, moves, or deletes them.

## Requirements

- macOS 26.0 or later
- Xcode with the macOS 26 SDK, if you build the app yourself

## Features

- Plays common audio files with gapless queue transitions and scans subfolders recursively when importing folders
- Browses tracks by album or artist, and supports custom playlists
- Favorites or blocks songs, and keeps play counts
- Shows lyrics inside the main window or in a separate window, with bilingual LRC, word-by-word highlighting for Enhanced LRC, timing adjustment, and optional animated cover colors
- Can optionally expose a local MCP server so agents can search the library and control playback

## Screenshots

![Mint Player main window](docs/images/Main.png)

![Mint Player sidebar window](docs/images/MainSidebar.png)

![Mint Player lyrics window](docs/images/MainLyric.png)

## Usage

### Getting Started

1. Open Settings and add a local music folder; you can also press `⌘⇧O` or drag a folder into the window.
2. Use Home to resume playback, shuffle your library, or see what you played recently.
3. Use the sidebar to browse Songs, Albums, Artists, Favorites, playlists, or library folders.

### Keyboard Shortcuts

| Shortcut | Action |
| --- | --- |
| `⌘P` | Play or pause |
| `⌘←` / `⌘→` | Previous / next track |
| `⌘F` | Focus the search field |
| `⌘⇧O` | Import a folder |

### Language and Theme

Settings let you follow the system or pick English or Simplified Chinese, and follow the system, light, or dark appearance.

### System Integration

Playback can also be controlled from macOS Now Playing, media keys, Control Center, and the Dock menu.

## MCP

Starting with `v0.18.0`, MCP clients on the same Mac can use stdio to open Mint Player on demand. The server is off by default and requires an access token by default when enabled.

See the [MCP Guide](docs/mcp.en.md) for client setup, the tool list, and examples.

## Tech Stack

- Swift 5 and SwiftUI, with AppKit bridges for native controls
- AVFoundation for audio playback and MediaPlayer for system media information
- SQLite for library records and the MCP access token, and `UserDefaults` for other preferences

## Build

1. Clone this repository with Git and keep the full history and tags. The build generates the app version automatically. A `vMAJOR.MINOR.PATCH` tag on the current commit appears as written, for example `v1.2.3`. Otherwise, the version uses the nearest valid ancestor tag and the short commit hash, for example `v1.2.3+g1a2b3c4d`. With no valid ancestor tag, the version is `0.0.0+g1a2b3c4d`.
2. Open `MintPlayer.xcodeproj` in Xcode, select the `MintPlayer` scheme and `My Mac`, then press `Command + R`. The first build resolves SwiftPM dependencies and needs network access.

### Command Line

Build the Debug configuration:

```sh
xcodebuild -project MintPlayer.xcodeproj -scheme MintPlayer -configuration Debug -destination 'platform=macOS' build
```

> [!NOTE]
> Debug builds use a separate app name, bundle identifier, Application Support directory, and preferences prefix from Release builds.

For an existing shallow clone, run `git fetch --unshallow --tags` before building.

### GitHub Releases

Push a new `vMAJOR.MINOR.PATCH` tag on a commit containing the release workflow. GitHub Actions builds the Release app and publishes `MintPlayer-<tag>-macOS.dmg` to [GitHub Releases](https://github.com/Gouou7/MintPlayer/releases). The app supports Apple silicon and Intel Macs and is distributed without Developer ID signing or notarization.

## FAQ

- **No songs after adding a folder**: make sure the folder contains supported audio files; subfolders are scanned recursively; blocked songs do not appear in the library.
- **Debug and Release do not share a library**: they use separate, isolated storage locations. This is expected.
- **No lyrics**: lyrics come from an LRC file with the same name as the audio file. You can also pick another file and text encoding in the lyrics view.
- **The MCP client cannot connect**: check that MCP is enabled, the stdio command path is correct, and the token is current. See [Verify the MCP connection](docs/mcp.en.md#verify-the-connection).

## License

This project is licensed under GPLv3. See [LICENSE](LICENSE).

## Disclaimer

> [!WARNING]
> This app was built with agent-assisted development; review the code before using it. Use the app at your own risk — the author is not responsible for issues caused by using it.
