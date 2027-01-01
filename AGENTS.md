# Mint Player Agent 指南

## 项目与代码结构

Mint Player 是原生 macOS 本地音乐播放器，使用 Swift 与 SwiftUI，需要 macOS 26.0 或更高版本以及带 macOS 26 SDK 的 Xcode；完整技术栈见 [README.md](README.md)。`MintPlayer.xcodeproj` 是唯一的构建入口。

本文档包含项目开发规则、实现约束及验证指南。

| 位置 | 职责 |
| --- | --- |
| `MintPlayer/App/` | 应用入口、场景、应用代理、配置及 Info.plist 模板 |
| `MintPlayer/Models/` | 歌曲、专辑、艺人、播放列表、资料库来源和主题 |
| `MintPlayer/Stores/` | `MusicLibrary` 状态与索引；`SettingsManager` 偏好设置与本地化 |
| `MintPlayer/Services/` | 音频播放、SQLite 持久化、歌词解析及 Now Playing |
| `MintPlayer/Views/` | `Root`、`Sidebar`、`Library`、`Player`、`Settings` 及可复用的 `Shared` 视图和 AppKit 桥接 |
| `Scripts/embed-git-version.sh` | 在构建阶段根据 Git 标签生成版本信息 |
| [docs/mcp.md](docs/mcp.md)、[英文版](docs/mcp.en.md) | MCP 客户端配置、连接验证与工具参考 |
| [docs/home-widgets.md](docs/home-widgets.md) | 首页小组件的网格尺寸、间隙、固定排列与卡片样式规范 |
| `docs/images/` | README 截图与图片资源 |

`MintPlayerApp` 在 `init()` 中创建并装配共享状态（`@State` + `@MainActor @Observable`），并通过 `@Environment` 注入主窗口、歌词窗口和设置场景。`MusicLibrary` 通过 `LibraryScanner` actor 扫描文件、在后台重建专辑和艺人索引，并通过 `LibraryPersistenceStore` 保存资料库状态；`ArtworkStore` 通过 `ArtworkStorageActor` 串行处理封面解码、编码与回收。`AudioPlayer` 负责 `AVAudioPlayer`、队列、播放状态恢复、有效播放次数统计及系统媒体信息更新。SQLite 保存资料库记录；带命名空间的偏好设置保存设置和界面状态；Application Support 保存数据库和封面缓存。

## 工作规则

- 在当前分支工作，保留用户未提交的改动。只修改任务相关文件。
- 修改行为前先阅读相关实现；扩展现有辅助逻辑，避免重写子系统。
- 除非用户明确要求，否则不要运行构建或测试。
- 除非用户明确批准破坏性变更或迁移，否则保持公开 API 和 SQLite 兼容性。
- 除非用户明确要求，否则不要新增第三方依赖、包管理器、测试 target、脚本、Lint 工具或 CI 配置。现有 SwiftPM 依赖见 `MintPlayer.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`，不要擅自增删或升级版本；首次构建需联网解析这些依赖。
- 遵循现有 Swift 风格：四空格缩进、视图文件以主要类型命名、视图局部状态使用状态属性包装器、共享状态通过 `@Observable` 与 `@Environment` 传递（`SettingsManager` 的 `MintPlayerMCP` 辅助程序通过 `#if !MCP_HELPER` 排除 UI/Observation 依赖）。保持改动聚焦，仅为不明显的行为或平台限制添加注释。
- 面向用户的文案，包括菜单、错误、标签和辅助功能描述，须在 `SettingsManager.swift` 的 `en` 与 `zh` 两张表中同时补齐。查找顺序为 `zh` → `en` → key，缺失 `zh` 条目会静默回退英文而不报错；改动后逐条核对两张表的 key 是否对应。

## 数据与播放约束

### 资料库与持久化

- 资料库操作不得修改、移动或删除用户的音频文件。移除文件夹只删除应用内引用和内部索引记录。权限范围仅限本地音乐管理所需。
- 重新扫描时保留歌曲 ID、喜欢状态、播放次数、屏蔽状态、来源及播放列表引用。将扫描结果与当前主线程快照合并，保留扫描期间的编辑。
- 通过 `LibraryScanner` actor 与串行异步任务链在后台提取元数据，并分批发布进度。枚举失败时保留该来源的旧索引；单个文件处理失败时保留该文件的记录。只有完整遍历后才能移除缺失曲目。保存前先校正播放列表条目。
- 为每个来源使用扫描 token，移除来源后丢弃迟到的结果，并忽略重复的活动扫描。拖入导入通过原生 `.dropDestination(for: URL.self)` 先收集 URL；在主线程应用屏蔽歌曲及来源归属过滤。
- 在 schema 版本 3 上增量保留曲目编号、碟片编号和专辑艺人列：旧版本会破坏性地重置未知版本。检查 `PRAGMA table_info(songs)`，并在事务中补齐缺失列。拒绝不受支持的 schema；快照加载失败后禁止写入。绝不能通过删除表来处理版本不匹配。
- 保留合辑的专辑艺人分组，以及按碟片/曲目顺序播放的行为，包括元数据缺失的情况。

### 播放与队列

- 根据实际收听时长而不是播放点击次数计数；当前阈值为曲目时长的 60%。
- 队列重排和移除作用于待播歌曲。同步来源队列，使切换随机播放及恢复会话时保留编辑。重播历史歌曲时保留待播歌曲；“下一首播放”可重新定位队列中已有条目。
- 清空队列时保留一份撤销快照。后续队列编辑或曲目切换会使其失效；资料库刷新必须从快照中移除不可用歌曲。
- 自然切歌时可提前准备一首待播歌曲，使用 `AVAudioPlayer` 的设备时钟调度衔接。暂停、跳转及待播顺序变化时撤销旧调度，预载失败时按原播放路径处理。
- 用户明确执行随机播放时须生成新的排列。若有多首歌曲且排列与先前队列相同，需重新生成；仅调用 `shuffled()` 不能保证顺序变化。

### 歌词数据

- 按 `timestamp - fileOffsetMilliseconds / 1000 + userAdjustmentSeconds` 计算时间。正的 LRC 偏移会使歌词提前显示；负的用户调整也会使歌词提前显示。
- 将同时间戳的文字按文件顺序合为主行和译文。同一时间既有空标记又有文字时优先显示文字；连续的间奏只保留首个标记，有效首句晚于 5 秒时在 0 秒补前奏标记。相同内容重载时保持行 ID。首页小组件只显示主行，MCP 跳过间奏标记。
- Enhanced LRC 的词时间戳与行时间戳应用相同的文件偏移和用户调整。逐字高亮使用精确播放时间，完整文本与 MCP 输出移除词时间标记。
- 将每首歌曲的自定义歌词文件路径、编码选择和时间调整保存在带命名空间的偏好设置中。在主线程之外加载并解析；丢弃已取消视图任务产生的结果。

## 界面与 AppKit 边界

### 原生控件与实现边界

- 优先使用原生 macOS 控件与系统行为，除非用户要求自定义实现。不要留下缺少实际功能的占位界面。
- 右键菜单默认为重要（用户经常点击）的选项添加 SF Symbols，不重要的选项可不添加图标。
- 将 AppKit 对象限制在 representable、coordinator、职责明确的辅助类或服务中。不要用定时器、强制重建或关闭再打开等变通方式掩盖原生控件问题。
- 各 Tab 顶部跟随系统原生工具栏滚动边缘效果，不在页面外层裁切滚动内容。[macOS 27 的自动样式](https://developer.apple.com/videos/play/wwdc2026/289/)会根据窗口标题和工具栏内容决定过渡样式。

### 资料库、搜索与窗口

- 保留原生 `NavigationSplitView` 侧栏和 Liquid Glass 行为（使用系统原生选中高亮、`.contextMenu` 和 `.dropDestination`，侧栏折叠状态通过 `@SceneStorage` 按窗口保存；通过 `SidebarSelectionConfigurator` 对 source-list `NSTableView` 设置 `refusesFirstResponder = true` 保持原生中性色选中高亮，不要在视图销毁阶段修改表格；分组头使用固定槽位的 `CollapsibleSidebarHeader`，避免 `Section(isExpanded:)` 悬停插入箭头引起 `+` 按钮跳动与贴边）。居中的悬浮播放器栏必须拦截点击，不能让点击穿透到资料库。
- 歌曲列表使用 `NativeSongTableView`；保留单选、多选、排序、双击播放、右键菜单、行尾操作、列自定义和拖拽功能。
- 专辑、艺人和首页详情使用 `ZStack` 下钻并保留列表滚动位置，搭配封面/头像 `matchedGeometryEffect` 位移与页面过渡动画；各页面在 `.toolbar` 中直接声明返回按钮（支持 `⌘[`）。专辑和艺人使用响应式网格；在最小窗口宽度下，每行至少显示四个主要项目。
- 各页面直接声明各自的 `.toolbar` 和原生 `.searchable(placement: .toolbar)`（通过 `.librarySearchable` + `.searchFocused` + `.task(id:)` 200ms 防抖），在详情页和内嵌歌词期间隐藏搜索框。列表和详情搜索使用不同的绑定。
- 通过场景级 `defaultWindowPlacement` 恢复歌词和设置窗口的位置及大小。`WindowFrameObserver` 仅用于保存后续变化（歌词窗口同时设置 `.fullScreenPrimary`）；窗口出现后再恢复会导致可见的跳动。

### 歌词展示

- 两种模式共用深色 `LyricsOverlayView`。歌词滚动使用原生 `ScrollView` + `LazyVStack` + `.scrollTargetLayout()` + `ScrollPosition`，用弹簧动画滚动，并按行到焦点线的距离计算 `.visualEffect`。仅在开启模糊时附加 `.blur`。歌词选项使用原生 SwiftUI `Menu` 和 `.fileImporter`。
- 首页小组件和歌词页共用 `LyricsPlaybackFollower`，根据精确播放时间调度换行。逐字高亮只在当前歌词行调度。周期进度更新写入独立的 `PlaybackClock`，播放计时器继续处理播放统计和会话保存。
- `LyricsBackdropPrewarmer` 预热封面模糊图和流光色板，渲染时直接读缓存。流光时间线最高 30 fps，暂停时只允许运行换色过渡。减少动态效果、低电量模式、窗口不可见或内嵌歌词进出动画期间关闭时间线。
- 封面和背景图片之间直接交叉淡入淡出（使用 `withAnimation(_:completion:)` 清理过渡图）。缺少封面时过渡到灰色占位图和灰色背景；不要显示空白帧或上一首歌曲的图片。
- 内嵌歌词期间，资料库保持挂载，禁用交互并从辅助功能树中隐藏，以保留侧栏、滚动、选择和导航状态。`EmbeddedLyricsSlideHost` 用 Core Animation 过渡整页，并在两个宿主间用独立图层衔接封面。系统启用「减少动态效果」时使用整页透明度过渡，工具栏继续由 SwiftUI 管理。
- 在 `MainView` 中由所属的 `SidebarView` 有条件地移除侧栏切换按钮，使用 `.toolbar(removing: isLyricsMounted ? .sidebarToggle : nil)`。永久移除会破坏正常侧栏行为。页面工具栏项目必须遵守 `isPlayerOverlayPresented`。
- 内嵌歌词使用原生工具栏修饰符（`.toolbar(removing:)`、`.toolbarBackgroundVisibility`、`.toolbarVisibility`）控制标题、工具栏背景透明与全屏显隐，并在全屏展开期间保留不可见的占位工具栏项（配合 `.sharedBackgroundVisibility(.hidden)`），避免 `NSToolbar` 清空导致 `NSToolbarFullScreenWindow` 跳动与关闭后工具栏内容丢失。全屏关闭操作使用系统 `.buttonStyle(.glass)` 圆形按钮。
- 窗口模式的关闭操作放在工具栏尾部，在 `.automatic` 项目前添加 `ToolbarSpacer(.flexible)`。macOS 不支持 `.topBarTrailing`，语义位置也不能保证尾部对齐。
- 主窗口原生全屏时，隐藏的工具栏仍可能拦截顶部点击。`FullScreenToolbarMousePassthrough` 通过 AppKit 命中检测识别主窗口上方的 `NSToolbarFullScreenWindow`，仅在内嵌歌词挂载期间让该窗口忽略鼠标事件，关闭歌词或退出全屏时恢复。

## MCP 服务

- 新增或修改 MCP 工具时，同步 `MCPToolCatalog.swift` 的工具定义、`MCPToolRouter.swift` 的路由与参数校验，以及 `docs/mcp.md` 和 `docs/mcp.en.md` 的工具参考。文案变更同时更新 `SettingsManager.swift` 的中英两张表。功能概述或客户端配置有变化时，同步中英文 README 或 MCP 指南的配置章节。
- MCP 默认关闭。客户端通过 App 包内的 `mintplayer-mcp` 使用 stdio。首次工具调用可按需启动播放器，通过当前 macOS 账户专用的 Unix socket 访问 App 内的工具路由。Release 与 Debug 使用独立的 socket。
- 令牌保存在 `MintPlayer.sqlite` 的配置表中，不访问钥匙串或单独创建令牌文件。数据库及 WAL/SHM 文件权限为 `0600`；客户端为辅助程序设置 `MINTPLAYER_MCP_TOKEN` 环境变量。不要把令牌写入日志、错误信息或工具输出。
- 工具结果不得包含本地音频路径，只返回资料库 UUID 与搜索结果中的 ID。

## 构建与验证

无需手动安装依赖：Xcode 在构建时解析 `Package.resolved` 中的 SwiftPM 依赖，首次构建需要联网。本仓库没有 Xcode 测试 target 或 Lint 配置。Xcode 会在构建阶段运行版本脚本。用户要求验证版本生成时，运行 `/bin/sh Scripts/test-embed-git-version.sh`。

仅在用户明确要求时，使用以下命令检查或构建：

```sh
xcodebuild -list -project MintPlayer.xcodeproj
xcodebuild -project MintPlayer.xcodeproj -scheme MintPlayer -configuration Debug -destination 'platform=macOS' build
```

获得 Release 构建授权后，将 `Debug` 改为 `Release`。打包正式版本时，当前提交应有有效的发布标签。在 Xcode 中运行时，打开工程，选择 `MintPlayer` 和 `My Mac`，然后按 `Command + R`。

Debug 使用 `Mint Player Debug.app`、Bundle ID `dev.govo.mintplayer.debug` 以及独立的 MCP socket，但与 Release 共用 `MintPlayer` Application Support 目录和 `dev.govo.mintplayer` / `mintPlayer` 偏好设置命名空间（通过 `AppConfiguration.sharedUserDefaults` 访问）。Release 使用 `Mint Player.app` 和 Bundle ID `dev.govo.mintplayer`。

用户要求手动验证时，覆盖受影响的范围：

| 范围 | 回归检查内容 |
| --- | --- |
| 资料库 | 添加/移除及重复添加文件夹；后台导入、进度与重试；重新扫描时的身份和元数据保留；文件不可读、离线文件夹、扫描期间移除、屏蔽歌曲及数据库读取失败 |
| 播放 | 播放/暂停淡入淡出、跳转、停止、上一首/下一首、播放结束、随机/循环、音量、状态恢复、Now Playing/Dock 操作、文件缺失/解码错误重试、队列编辑/撤销、历史重播及“下一首播放” |
| 表格与浏览 | 原生选择与操作、列/排序、拖到播放列表/Finder、响应式网格、空资料库导入、搜索范围与中文输入法组合、详情导航/封面过渡、合辑分组及碟片/曲目顺序 |
| 歌词 | 两种模式、反复打开/关闭及全屏切换、Esc、整体表面动画/减少动态效果、工具栏/侧栏恢复、时间同步/滚动/点击跳转、模糊、曲目/封面变化及缺失封面 |
| 歌词文件 | 正负 LRC 偏移与用户调整/重置；UTF-8/UTF-16/GB18030/Big5 及编码覆盖；自定义文件/重新加载/文件缺失；加载期间快速切歌 |
| 设置与布局 | 英文/中文、主题、歌词选项、文件夹重新扫描/移除确认、屏蔽歌曲、窗口恢复/缩放、窄窗口布局、侧栏宽度、窗口控制按钮、顶部滚动边缘覆盖及播放器栏点击拦截 |
| 键盘与辅助功能 | Command-F 定位可见搜索框；Command-P 切换播放；Command-Left/Right 切歌；Command-Shift-O 导入文件夹；两个进度滑块都支持键盘焦点、方向键和 VoiceOver 调整 |

仅修改文档时，核对内容与仓库是否一致、检查本地链接和最终 diff；无需构建应用。

## 文档维护

- README.md
    - `README.md` 为仓库默认入口，使用中文；`README.en.md` 是对应的英文翻译。
    - 用户要求或你认为非常有必要时，可修改 `README.md`，内容要精简，并保持 README 中英文两份文档内容同步。
    - 两份文档内容冲突时，以中文 `README.md` 为准。

- CHANGELOG.md
    - 每次对代码进行实质性改动后应该在 CHANGELOG.md 的 Unrelease（未发布）区写下记录。
    - 当 Unrelease 区已有内容的时候，把 Unreleased 中同一功能的多轮调整合并为最终效果，而不是简单机械添加条目。删去构建、调试和实现细节，保留用户能感知的变化。

## 版本与发布

- Debug 和 Release 使用同一套 Git 版本规则，默认使用八位提交短哈希。有效标签严格匹配 `vMAJOR.MINOR.PATCH`，数字分量不含前导零。按标签到 HEAD 之间的提交数选出最近标签，距离相同时选择数值最高的版本。不要手动维护 Xcode 中 `MARKETING_VERSION` 或 `CURRENT_PROJECT_VERSION` 的占位值。
- `Scripts/embed-git-version.sh` 在 DerivedData 生成 Info.plist，将完整版本写入 `MintDisplayVersion`，将数字版本写入 `CFBundleShortVersionString`，将可达提交数写入 `CFBundleVersion`。浅克隆有当前提交的有效标签时可构建，构建号使用可见提交数。其余浅克隆须先补全历史和标签。构建脚本需要能解析 HEAD。
- [GitHub 发布工作流](.github/workflows/release.yml)使用 `MINTPLAYER_RELEASE_TAG` 将应用版本绑定到触发发布的标签。脚本只接受指向 HEAD 的有效版本标签。仓库的自动发布目标为 Universal DMG，Xcode 应用签名已在工作流中禁用。

## Git 与数据安全

- 除非用户明确要求，否则不要 Commit、Tag、Push 或 Pull；Commit 之前需要用户确认 Commit Message。
- Commit Message 使用中文的 Conventional Commits 格式。
- Commit 前运行 `git status --short`，确认暂存区只有与任务相关的文件。
- 不要暂存密钥、Token、`.env` 文件、个人路径、真实资料库数据、用户音乐、构建产物、Xcode 用户状态、DerivedData、`.DS_Store` 或本地缓存。不要在源码或文档中硬编码用户本机的绝对路径。
