<div align="center">
  <img src="docs/images/MintPlayer-Icon-v2.png" alt="Mint Player" width="96" height="96" />
  <h1>Mint Player</h1>
  <p><strong>Native macOS local music player with Liquid Glass design, focused on your local library and offline listening.</strong></p>

  <p>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPLv3-00C387?style=flat-square" alt="License: GPLv3" /></a>
    <a href="https://github.com/Gouou7/MintPlayer/releases"><img src="https://img.shields.io/github/v/release/Gouou7/MintPlayer?style=flat-square&label=Release&color=2496ED" alt="GitHub Release" /></a>
    <img src="https://img.shields.io/badge/macOS-26.0%2B-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS 26.0+" />
    <img src="https://img.shields.io/badge/Swift-SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift & SwiftUI" />
  </p>

  <p>
    <a href="README.md">简体中文</a> · <strong>English</strong>
  </p>

  <p>
    <a href="#features">Features</a> ·
    <a href="#screenshots">Screenshots</a> ·
    <a href="#installation">Installation</a> ·
    <a href="#documentation">Documentation</a> ·
    <a href="https://github.com/Gouou7/MintPlayer/issues">Issues</a>
  </p>
</div>

Mint Player scans the local folders you choose to build its library and only reads audio files — it never modifies, moves, or deletes them. It also integrates with macOS media controls and offers an optional local MCP server for AI agents to search the library and control playback.

## Features

- **Read-Only Local Library**: Recursively scans local music folders (MP3, M4A, FLAC, WAV, AAC, AIFF, OGG, and more) without altering source files. Organizes tracks by song, album, artist, playlist, favorite, and block status, and counts valid plays.
- **Gapless Playback & Queue**: Supports gapless transitions between queued tracks, history replay, "Play Next", and queue-clear undo, integrated with macOS Now Playing, media keys, Control Center, and the Dock menu.
- **Synchronized Lyrics**: Displays lyrics inline in the main window or in a separate window, with bilingual LRC, word-by-word Enhanced LRC highlighting, timing adjustment, custom file and encoding selection, plus blurred cover and animated color backdrops.
- **Native Experience & Personalization**: Built with macOS 26 Liquid Glass, featuring Home widgets, native multi-select and drag-and-drop song tables, light/dark themes, and English/Simplified Chinese localization.
- **Local MCP Server**: Optionally exposes a local stdio MCP server (off by default; token required by default when enabled) so AI agents can search the library, read lyrics, and control playback. See the [MCP Guide](docs/mcp.en.md).

## Screenshots

![Mint Player main window](docs/images/Main.png)

| Sidebar View | Lyrics Window |
| --- | --- |
| ![Mint Player sidebar window](docs/images/MainSidebar.png) | ![Mint Player lyrics window](docs/images/MainLyric.png) |

## Installation

Requires **macOS 26.0** or later (supports Apple silicon and Intel Macs).

Download the latest `MintPlayer-<version>-macOS.dmg` from [GitHub Releases](https://github.com/Gouou7/MintPlayer/releases).

> [!NOTE]
> **Release builds use ad-hoc signing and are not signed or notarized with a Developer ID certificate.** If macOS warns on first launch that the developer cannot be verified, right-click `Mint Player.app` and choose **Open**, or go to **System Settings → Privacy & Security** and click **Open Anyway**. If macOS says `"Mint Player.app" is damaged and can't be opened. You should move it to the Trash.`, this is usually caused by the download quarantine attribute. Move the app to `/Applications`, run `xattr -dr com.apple.quarantine "/Applications/Mint Player.app"` in Terminal, and open it again.
>
> To build from source, see the [Development and Build Guide](docs/development.en.md).

## Tech Stack

| Layer | Technologies |
| --- | --- |
| UI Framework | Swift 5, SwiftUI, AppKit (native control bridges), Liquid Glass |
| Audio & System | AVFoundation, MediaPlayer (Now Playing / Control Center / media keys) |
| Data & Config | SQLite (library index & MCP token), `UserDefaults` (preferences) |
| MCP Server | `modelcontextprotocol/swift-sdk` (local stdio helper) |

## Documentation

| Document | Description |
| --- | --- |
| [MCP Guide](docs/mcp.en.md) | Local stdio MCP client setup, token management, verification, and tool reference |
| [Development and Build Guide](docs/development.en.md) | Xcode and CLI builds, Debug/Release differences, versioning rules, and release workflow |
| [Home Widgets Design Spec](docs/home-widgets.md) | Grid dimensions, fixed layout, and section styling for Home widgets (Chinese) |
| [Changelog](CHANGELOG.md) | Release history and changes (Chinese) |

## FAQ

<details>
<summary>No songs appear after adding a folder?</summary>

Make sure the folder contains supported audio files (`mp3`, `m4a`, `wav`, `aac`, `flac`, `ogg`, `aiff`, `aif`). Subfolders are scanned recursively, and blocked songs are hidden from the library.

</details>

<details>
<summary>Lyrics are missing or garbled?</summary>

By default, Mint Player loads an LRC file sharing the same base name as the audio file. You can also pick a custom file, override the text encoding, and fine-tune timing offset from the lyrics view.

</details>

<details>
<summary>The MCP client cannot connect?</summary>

Confirm MCP is enabled in Settings, the stdio command path points to `mintplayer-mcp` inside the right app bundle, and `MINTPLAYER_MCP_TOKEN` matches the current token. See [Verify the connection](docs/mcp.en.md#verify-the-connection).

</details>

## License

Mint Player is open-source under the [GNU GPLv3 License](LICENSE).
