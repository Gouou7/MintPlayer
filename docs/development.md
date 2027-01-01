# 开发与构建指南

[返回项目说明](../README.md) · [MCP 使用指南](mcp.md) · [更新日志](../CHANGELOG.md) | [English](development.en.md)

本文说明 Mint Player 的本地构建环境、Xcode 与命令行构建方式、Debug 与 Release 的差异、Git 版本号规则以及 GitHub Releases 发布流程。

## 环境要求

- **macOS**：26.0 或更高版本
- **Xcode**：带 macOS 26 SDK 的 Xcode
- **Git**：完整克隆仓库（包含提交历史与标签），用于构建阶段自动生成版本号
- **网络**：首次构建需要联网解析 `MintPlayer.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` 中的 SwiftPM 依赖

## 本地构建

### Xcode

1. 克隆仓库并保留完整历史和标签。
2. 打开 `MintPlayer.xcodeproj`，选择 `MintPlayer` scheme 与 `My Mac`。
3. 按 `Command + R` 运行。

### 命令行

构建 Debug 版本：

```sh
xcodebuild -project MintPlayer.xcodeproj -scheme MintPlayer -configuration Debug -destination 'platform=macOS' build
```

如需构建 Release 版本，将 `-configuration Debug` 改为 `-configuration Release`。

如果当前仓库是浅克隆且 `HEAD` 上没有有效版本标签，请在构建前补全历史和标签：

```sh
git fetch --unshallow --tags
```

## Debug 与 Release 差异

| 项目 | Debug | Release | 是否共享 |
| --- | --- | --- | --- |
| 应用名称 | `Mint Player Debug.app` | `Mint Player.app` | 独立 |
| Bundle ID | `dev.govo.mintplayer.debug` | `dev.govo.mintplayer` | 独立 |
| MCP 辅助进程 Bundle ID | `dev.govo.mintplayer.debug.mcp` | `dev.govo.mintplayer.mcp` | 独立 |
| MCP socket 目录名 | `mp-mcp-debug` | `mp-mcp` | 独立 |
| Application Support 目录 | `MintPlayer`（SQLite 与封面缓存） | `MintPlayer`（SQLite 与封面缓存） | 共享 |
| 偏好设置命名空间 | `dev.govo.mintplayer` / `mintPlayer` | `dev.govo.mintplayer` / `mintPlayer` | 共享 |

## 版本号规则

构建阶段通过 [`Scripts/embed-git-version.sh`](../Scripts/embed-git-version.sh) 根据 Git 标签自动生成应用版本号：

- 当前提交存在有效 `vMAJOR.MINOR.PATCH` 标签（数字分量不含前导零）时，直接显示该标签，例如 `v1.2.3`。
- 否则使用最近的可达有效祖先标签与 8 位提交短哈希，例如 `v1.2.3+g1a2b3c4d`。
- 不存在任何有效祖先标签时，显示 `0.0.0+g1a2b3c4d`。
- 浅克隆仅在 `HEAD` 本身带有有效版本标签时允许构建，此时 `CFBundleVersion` 使用可见提交数；其他浅克隆需先执行 `git fetch --unshallow --tags`。

验证版本生成脚本：

```sh
/bin/sh Scripts/test-embed-git-version.sh
```

## GitHub 发布

在包含发布工作流 [`.github/workflows/release.yml`](../.github/workflows/release.yml) 的提交上新建并推送有效 `vMAJOR.MINOR.PATCH` 标签后，GitHub Actions 会自动：

1. 将应用版本绑定到触发发布的标签（`MINTPLAYER_RELEASE_TAG`）。
2. 构建支持 Apple Silicon（`arm64`）与 Intel（`x86_64`）的 Universal Release 应用（未签名、未公证）。
3. 校验版本与架构并打包为 `MintPlayer-<标签>-macOS.dmg`。
4. 发布到 [GitHub Releases](https://github.com/Gouou7/MintPlayer/releases)。
