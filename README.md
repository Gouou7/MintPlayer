<div align="center">
  <img src="docs/images/MintPlayer-Icon-v2.png" alt="Mint Player" width="96" height="96" />
  <h1>Mint Player</h1>
  <p><strong>原生 macOS 本地音乐播放器，采用 Liquid Glass 设计，专注本地资料库与离线聆听。</strong></p>

  <p>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPLv3-00C387?style=flat-square" alt="License: GPLv3" /></a>
    <a href="https://github.com/Gouou7/MintPlayer/releases"><img src="https://img.shields.io/github/v/release/Gouou7/MintPlayer?style=flat-square&label=Release&color=2496ED" alt="GitHub Release" /></a>
    <img src="https://img.shields.io/badge/macOS-26.0%2B-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS 26.0+" />
    <img src="https://img.shields.io/badge/Swift-SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift & SwiftUI" />
  </p>

  <p>
    <strong>简体中文</strong> · <a href="README.en.md">English</a>
  </p>

  <p>
    <a href="#核心特性">核心特性</a> ·
    <a href="#应用截图">应用截图</a> ·
    <a href="#快速开始">快速开始</a> ·
    <a href="#文档导航">文档导航</a> ·
    <a href="https://github.com/Gouou7/MintPlayer/issues">反馈问题</a>
  </p>
</div>

Mint Player 直接扫描你指定的本地文件夹建立资料库，只读取音频文件，不会修改、移动或删除原文件。同时集成 macOS 系统媒体控制，并提供可选的本机 MCP 服务供 AI Agent 检索与控制播放。

## 核心特性

- **只读本地资料库**：递归扫描本地音乐文件夹（支持 MP3、M4A、FLAC、WAV、AAC、AIFF、OGG 等格式），仅读取不修改原文件；按歌曲、专辑、艺人、歌单、收藏与屏蔽管理，并统计有效播放次数。
- **无缝播放与队列**：队列自然切歌无缝衔接，支持历史重播、「下一首播放」与队列编辑撤销，集成 macOS Now Playing、媒体键、控制中心与 Dock 菜单。
- **歌词展示**：支持主窗口内嵌与独立窗口，兼容双语 LRC、Enhanced LRC 逐字高亮、时间偏移调整、自定义歌词文件与编码，提供封面模糊与动态流光背景。
- **原生体验与个性化**：采用 macOS 26 Liquid Glass 设计，提供首页小组件、原生列表多选拖拽、深浅主题与中英双语界面。
- **本机 MCP 服务**：可选开启本机 stdio MCP 服务（默认关闭，启用后默认校验令牌），供 AI Agent 搜索资料库、读取歌词并控制播放，详见 [MCP 使用指南](docs/mcp.md)。

## 应用截图

![Mint Player 主窗口](docs/images/Main.png)

| 边栏浏览 | 歌词窗口 |
| --- | --- |
| ![Mint Player 边栏窗口](docs/images/MainSidebar.png) | ![Mint Player 歌词窗口](docs/images/MainLyric.png) |

## 安装应用

需要 **macOS 26.0** 或更高版本（支持 Apple Silicon 与 Intel Mac）。

前往 [GitHub Releases](https://github.com/Gouou7/MintPlayer/releases) 下载最新的 `MintPlayer-<版本>-macOS.dmg`。

> [!NOTE]
> **Release 构建包使用 Ad-hoc 签名，未使用开发者证书签名或公证**。首次打开如果提示“无法验证开发者”或“未经安全验证”，请右键点击 `Mint Player.app`，选择“打开”，或在“系统设置 > 隐私与安全性”中点击“仍要打开”。如果提示“Mint Player.app 已损坏，无法打开。您应该将它移到废纸篓”，通常是下载隔离属性导致的。把 App 放入 `/Applications` ，打开终端运行：`xattr -dr com.apple.quarantine "/Applications/Mint Player.app"` 然后重新打开应用。
>
> 如需自行从源码构建，请参阅[开发与构建指南](docs/development.md)。

## 技术栈

| 层级 | 核心技术 |
| --- | --- |
| 界面框架 | Swift 5、SwiftUI、AppKit（原生控件桥接）、Liquid Glass |
| 音频与系统 | AVFoundation、MediaPlayer（Now Playing / 控制中心 / 媒体键） |
| 数据与配置 | SQLite（资料库索引与 MCP 令牌）、`UserDefaults`（偏好设置） |
| MCP 服务 | `modelcontextprotocol/swift-sdk`（本机 stdio 辅助进程） |

## 文档导航

| 文档 | 说明 |
| --- | --- |
| [MCP 使用指南](docs/mcp.md) | 本机 stdio MCP 客户端配置、令牌管理、连接验证与工具参考 |
| [开发与构建指南](docs/development.md) | Xcode 与命令行构建、Debug/Release 差异、版本号规则与发布流程 |
| [首页小组件设计规范](docs/home-widgets.md) | 首页小组件网格尺寸、固定排列与分区样式规范 |
| [更新日志](CHANGELOG.md) | 各版本的新增功能、调整与问题修复记录 |

## 常见问题

<details>
<summary>添加文件夹后没有歌曲？</summary>

请确认文件夹内包含受支持的音频文件（`mp3`、`m4a`、`wav`、`aac`、`flac`、`ogg`、`aiff`、`aif`）。子目录会被递归扫描，被屏蔽的歌曲不会出现在资料库中。

</details>

<details>
<summary>没有显示歌词或歌词乱码怎么办？</summary>

默认读取与音频文件同名的 LRC 文件；也可在歌词界面手动指定其他歌词文件、切换文本编码并微调时间偏移。

</details>

<details>
<summary>MCP 客户端连不上怎么办？</summary>

请确认已在设置中开启 MCP、客户端的 stdio 命令路径指向对应 App 包内的 `mintplayer-mcp`，且 `MINTPLAYER_MCP_TOKEN` 与当前令牌一致。排查步骤见 [MCP 连接验证](docs/mcp.md#验证连接)。

</details>

## 开源许可与免责声明

Mint Player 基于 [GNU GPLv3 许可证](LICENSE) 开源。
