# Mint Player Agent 指南

## 项目与代码结构

Mint Player 是原生 macOS 本地音乐播放器，使用 Swift 5 与 SwiftUI，需要 macOS 26.0 及带 macOS 26 SDK 的 Xcode；完整技术栈见 [README.md](README.md)。`MintPlayer.xcodeproj` 是唯一构建入口。

| 位置 | 职责 |
| --- | --- |
| `MintPlayer/App/` | 应用入口、场景、应用代理、配置及 `Info.plist` 模板 |
| `MintPlayer/Models/` | 歌曲、专辑、艺人、播放列表、资料库来源和主题 |
| `MintPlayer/Stores/` | `MusicLibrary` 状态与索引；`SettingsManager` 偏好设置与本地化 |
| `MintPlayer/Services/` | 音频播放、SQLite 持久化、歌词解析及 Now Playing |
| `MintPlayer/Views/` | `Root`、`Sidebar`、`Library`、`Player`、`Settings` 及 `Shared` 视图与 AppKit 桥接 |
| `Scripts/embed-git-version.sh` | 在构建阶段根据 Git 标签生成版本信息 |
| [docs/mcp.md](docs/mcp.md)、[英文版](docs/mcp.en.md) | MCP 客户端配置、连接验证与工具参考 |
| [docs/development.md](docs/development.md)、[英文版](docs/development.en.md) | 本地构建、Debug/Release 差异、版本号规则与发布流程 |
| [docs/home-widgets.md](docs/home-widgets.md) | 首页小组件的网格尺寸、间隙、固定排列与卡片样式规范 |
| `docs/images/` | README 截图与图片资源 |

`MintPlayerApp` 在 `init()` 中创建并装配共享状态（`@State` + `@MainActor @Observable`），通过 `@Environment` 注入主窗口、歌词窗口和设置场景。`MusicLibrary` 经 `LibraryScanner` actor 扫描文件、在后台重建专辑和艺人索引，由 `LibraryPersistenceStore` 持久化；`ArtworkStore` 经 `ArtworkStorageActor` 串行处理封面解码、编码与回收；`AudioPlayer` 负责 `AVAudioPlayer`、队列、播放状态恢复、有效播放次数统计及系统媒体信息更新。SQLite 保存资料库记录，带命名空间的 `UserDefaults` 保存偏好与界面状态，Application Support 保存数据库和封面缓存。

## 工作规则

- **构建与测试时机**：仅在用户明确要求时运行构建或测试（本仓库无 Xcode 测试 target 或 Lint 配置）。
- **兼容性与依赖**：除非用户明确批准，保持公开 API 与 SQLite 兼容性；不要擅自增删或升级 `MintPlayer.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved` 中的 SwiftPM 依赖，也不要新增包管理器、测试 target、脚本、Lint 工具或 CI 配置。
- **MCP 辅助程序隔离**：`SettingsManager` 被 `MintPlayerMCP` 共用，须通过 `#if !MCP_HELPER` 排除 UI / Observation 依赖。
- **双语文案同步**：面向用户的文案（菜单、错误、标签、旁白）须在 `SettingsManager.swift` 的 `en` 与 `zh` 两张表中同时补齐。查找顺序为 `zh` → `en` → key，缺失 `zh` 会静默回退英文而不报错；改后逐条核对 key 是否对应。
- **文档与变更日志**：`README.md`（中文主入口）与 `README.en.md`、`docs/` 下中英文文档须保持精简与同步，内容冲突时以中文为准。每次实质性代码改动须在 `CHANGELOG.md` 的 `Unreleased` 区记录，并将同一功能的多轮调整合并为最终的用户可感知效果（纯文档改动不记入）。
- **Git 约定**：除非用户明确要求，不要执行 `commit`、`tag`、`push` 或 `pull`；提交前须由用户确认中文 Conventional Commits 格式的提交信息。

## 数据与播放约束

### 资料库与持久化

- 不得修改、移动或删除用户的音频文件；移除文件夹仅删除应用内引用和内部索引记录，权限范围仅限本地音乐管理所需。
- 重新扫描时保留歌曲 ID、喜欢状态、播放次数、屏蔽状态、来源及播放列表引用，并将结果与当前主线程快照合并以保留扫描期间的编辑。
- 通过 `LibraryScanner` actor 与串行异步任务链在后台提取元数据并分批发布进度；枚举或单文件处理失败时保留原有记录，仅完整遍历后才移除缺失曲目，保存前先校正播放列表条目。为每个来源维护扫描 token，移除来源后丢弃迟到结果并忽略重复活动扫描。拖入导入先通过 `.dropDestination(for: URL.self)` 收集 URL，再在主线程应用屏蔽与来源归属过滤。
- 在 schema v3 上增量保留曲目编号、碟片编号和专辑艺人列（旧版本会破坏性重置未知版本）：检查 `PRAGMA table_info(songs)` 并在事务中补齐缺失列；拒绝不受支持的 schema，快照加载失败后禁止写入，绝不能通过删除表处理版本不匹配。保留合辑的专辑艺人分组及按碟片/曲目顺序播放的行为（含元数据缺失情况）。

### 播放与队列

- 按实际收听时长（曲目时长的 60%）而非播放点击次数计次。
- 队列重排和移除仅作用于待播歌曲，并同步来源队列以便切换随机播放与恢复会话时保留编辑。重播历史歌曲时保留待播歌曲；“下一首播放”可重新定位队列中已有条目。清空队列时保留一份撤销快照，后续队列编辑或切歌会使其失效，资料库刷新须移除快照中不可用歌曲。
- 自然切歌时可提前准备一首待播歌曲，使用 `AVAudioPlayer` 设备时钟调度衔接；暂停、跳转及待播顺序变化时撤销旧调度，预载失败时回退原播放路径。
- 用户明确执行随机播放时，若多首歌曲的 `shuffled()` 结果与先前队列相同须重新生成。

### 歌词数据

- 按 `timestamp - fileOffsetMilliseconds / 1000 + userAdjustmentSeconds` 计算时间（正的 LRC 偏移与负的用户调整都会使歌词提前）。Enhanced LRC 词时间戳应用相同偏移和调整，逐字高亮使用精确播放时间，完整文本与 MCP 输出移除词时间标记。
- 将同时间戳文字按文件顺序合为主行与译文；同时间兼有空标记和文字时优先文字；连续间奏只保留首个标记；有效首句晚于 5 秒时在 0 秒补前奏标记；相同内容重载时保持行 ID。首页小组件仅显示主行，MCP 省略前奏和间奏标记。
- 每首歌的自定义歌词路径、编码选择和时间调整存于带命名空间的偏好设置中，在主线程之外加载解析并丢弃已取消视图任务的结果。

## 界面与 AppKit 边界

### 原生控件、列表与窗口

- 优先使用原生 macOS 控件与系统行为。右键菜单仅为重要/高频选项添加 SF Symbols。将 AppKit 对象限制在 representable、coordinator 及职责明确的辅助类/服务中，不要用定时器、强制重建或开关窗口等变通方式掩盖原生控件问题。各 Tab 顶部跟随原生工具栏滚动边缘效果，不在页面外层裁切滚动内容（[macOS 27 自动样式](https://developer.apple.com/videos/play/wwdc2026/289/)）。
- 保留原生 `NavigationSplitView` 侧栏和 Liquid Glass 行为（原生选中高亮、`.contextMenu`、`.dropDestination`，侧栏折叠状态用 `@SceneStorage` 按窗口保存）。通过 `SidebarSelectionConfigurator` 为 source-list `NSTableView` 设置 `refusesFirstResponder = true` 以保持中性色选中高亮，不要在视图销毁阶段修改表格；分组头使用固定槽位的 `CollapsibleSidebarHeader`，避免 `Section(isExpanded:)` 悬停插入箭头导致 `+` 按钮跳动与贴边。居中的悬浮播放器栏须拦截点击，防止穿透到资料库。
- 歌曲列表使用 `NativeSongTableView`，保留单选、多选、排序、双击播放、右键菜单、行尾操作、列自定义和拖拽功能。
- 专辑、艺人和首页详情使用 `ZStack` 下钻以保留列表滚动位置，搭配封面/头像 `matchedGeometryEffect` 位移与页面过渡，在 `.toolbar` 中直接声明返回按钮（支持 `⌘[`）。专辑和艺人使用响应式网格，最小窗口宽度下每行至少显示 4 个主要项目。
- 各页面直接声明各自的 `.toolbar` 和原生 `.searchable(placement: .toolbar)`（通过 `.librarySearchable` + `.searchFocused` + `.task(id:)` 200ms 防抖），在详情页和内嵌歌词期间隐藏搜索框；列表和详情搜索使用不同绑定。
- 通过场景级 `defaultWindowPlacement` 恢复歌词与设置窗口的位置和大小（歌词窗口同时设置 `.fullScreenPrimary`）；`WindowFrameObserver` 仅用于保存后续变化，避免窗口出现后跳动。

### 歌词展示

- 两种模式共用深色 `LyricsOverlayView`：使用原生 `ScrollView` + `LazyVStack` + `.scrollTargetLayout()` + `ScrollPosition` 弹簧动画滚动，按到焦点线的距离计算 `.visualEffect`，仅在开启模糊时附加 `.blur`；歌词选项使用原生 `Menu` 与 `.fileImporter`。
- 首页小组件和歌词页共用 `LyricsPlaybackFollower` 按精确播放时间调度换行；逐字高亮仅在当前行调度；周期进度更新写入独立的 `PlaybackClock`，播放计时器继续负责播放统计和会话保存。
- `LyricsBackdropPrewarmer` 预热封面模糊图和流光色板，渲染时直接读缓存。流光时间线最高 30 fps，暂停时仅允许换色过渡；减少动态效果、低电量模式、窗口不可见或内嵌歌词进出动画期间关闭时间线。封面与背景直接交叉淡入淡出（用 `withAnimation(_:completion:)` 清理过渡图），缺少封面时过渡到灰色占位图和灰色背景，不显示空白帧或上一首图片。
- 内嵌歌词期间资料库保持挂载、禁用交互并从辅助功能树隐藏，以保留侧栏、滚动、选择与导航状态。`EmbeddedLyricsSlideHost` 使用 Core Animation 过渡整页并在两宿主间以独立图层衔接封面；「减少动态效果」时改为整页透明度过渡，工具栏继续由 SwiftUI 管理。
- 在 `MainView` 中由 `SidebarView` 使用 `.toolbar(removing: isLyricsMounted ? .sidebarToggle : nil)` 条件移除侧栏切换按钮（永久移除会破坏正常侧栏）；页面工具栏项须遵守 `isPlayerOverlayPresented`。内嵌歌词使用 `.toolbar(removing:)`、`.toolbarBackgroundVisibility`、`.toolbarVisibility` 控制标题与全屏显隐，全屏展开期间保留不可见占位工具栏项（配合 `.sharedBackgroundVisibility(.hidden)`），避免 `NSToolbar` 清空导致 `NSToolbarFullScreenWindow` 跳动与关闭后工具栏丢失；全屏关闭按钮使用 `.buttonStyle(.glass)` 圆形样式。窗口模式关闭按钮放在尾部，并在 `.automatic` 项前加 `ToolbarSpacer(.flexible)`（macOS 不支持 `.topBarTrailing`）。
- 原生全屏下隐藏工具栏仍可能拦截顶部点击。`FullScreenToolbarMousePassthrough` 仅在内嵌歌词挂载期间让主窗口上方的 `NSToolbarFullScreenWindow` 忽略鼠标事件，关闭歌词或退出全屏时恢复。

## MCP 服务

- 新增或修改 MCP 工具时，同步 `MCPToolCatalog.swift`、`MCPToolRouter.swift`、`docs/mcp.md` 与 `docs/mcp.en.md`（文案同步遵循工作规则中的 `SettingsManager.swift` 双语要求；功能概述或配置变更时同步中英文 README 或 MCP 指南）。
- MCP 默认关闭，客户端通过 App 包内的 `mintplayer-mcp` 使用 stdio，首次调用可按需启动播放器，经当前 macOS 账户专用的 Unix socket 访问 App 内工具路由（Release 与 Debug 使用独立 socket）。
- 令牌保存在 `MintPlayer.sqlite` 配置表中（不访问钥匙串或单独建令牌文件），数据库及 WAL/SHM 权限为 `0600`；客户端通过 `MINTPLAYER_MCP_TOKEN` 环境变量传入，不要写入日志、错误信息或工具输出。工具结果不得包含本地音频路径，只返回资料库 UUID 与搜索结果中的 ID。

## 构建、版本与验证

环境要求、Xcode 操作、Debug/Release 差异表、Git 版本号规则与 GitHub Releases 流程见 [docs/development.md](docs/development.md)。以下是改动代码时易踩的隐式约束：

- **存储共享**：Debug 与 Release 仅隔离应用名、Bundle ID 与 MCP socket，**共用** `Application Support/MintPlayer` 与 `dev.govo.mintplayer` / `mintPlayer` 偏好设置命名空间（经 `AppConfiguration.sharedUserDefaults` 访问）。
- **版本脚本**：不要手动维护 Xcode 中 `MARKETING_VERSION` 或 `CURRENT_PROJECT_VERSION` 占位值；`Scripts/embed-git-version.sh` 会在 DerivedData 生成 `Info.plist`，发布工作流 [`.github/workflows/release.yml`](.github/workflows/release.yml) 通过 `MINTPLAYER_RELEASE_TAG` 校验 HEAD 上的有效标签并输出未签名的 Universal DMG。

仅在用户明确要求时运行以下命令（首次构建需联网解析 `Package.resolved`）：

```sh
xcodebuild -list -project MintPlayer.xcodeproj
xcodebuild -project MintPlayer.xcodeproj -scheme MintPlayer -configuration Debug -destination 'platform=macOS' build
/bin/sh Scripts/test-embed-git-version.sh
```

- **仅改文档**：核对内容与仓库事实一致、检查相对链接和最终 diff，无需构建。
- **改代码或界面**：无自动化测试 target；需要人工验证时，在交付说明中列出受影响的回归检查范围（资料库/播放/表格浏览/歌词/设置布局/键盘与旁白）。
