# 首页小组件与分区设计规范

首页顶部使用固定尺寸的 `75 pt` 基准网格小组件横向滚动区，与下方的开放画布分区（最近播放、探索专辑、常听艺人、快速歌单）保持严格居中并齐边对齐。所有尺寸均为 macOS 逻辑点（pt），不以屏幕像素计算。

## 网格尺寸与响应式布局

- 卡片间距：`16 pt`，统一圆角 `20 pt`，页面最小左右边距各 `32 pt`，主要分区纵向间距 `28 pt`。
- 固定小组件规格：
  - 快捷操作列：`2 × 1`（`166 × 75 pt`）两张纵向排布，总尺寸 `166 × 166 pt`。
  - 继续播放（合并歌词切换）：`4 × 2`（`348 × 166 pt`）。
  - 待播 / 资料库概览：`4 × 2`（`348 × 166 pt`）。
- 完整三列总宽：`166 + 16 + 348 + 16 + 348 = 894 pt`。
- 内容主轴宽度：`min(可用视口宽度 - 64, 894)`，页面始终按主轴宽度居中；所有横向滚动区通过对称 `contentMargins(.horizontal, sideInset)` 使首尾内容与主轴左右严格齐平。
- 顶部小组件整体作为原生横向 `ScrollView`：宽窗（可用宽度 ≥ `894 pt`）全部展开居中；变窄或横向滚动时，左右两侧滑出视口的小组件通过 `.scrollTransition(.interactive, axis: .horizontal)` 自动向中间卡片下方收拢并叠加缩放（`0.90`）与透明度衰减（减少动态效果时仅保留透明度）。

## 卡片外观与内容参数

卡片共用系统字体、黑白深浅配色与 `.regularMaterial` 原生材质，外描边为 `1 pt`、主前景色 `6%` 不透明度。

- **喜欢的音乐与随机播放**：`166 × 75 pt` 上下排布（间距 `16 pt`），`40 × 40 pt` 圆形图标底座，标题 `13.5 pt` 半粗体，副标题 `.caption` 显示收藏曲数或资料库总曲数；没有可播放歌曲时显示空状态并禁用。
- **继续播放（含封面 / 歌词切换）**：`348 × 166 pt`，左侧 `134 × 134 pt` 区域（圆角 `11 pt`）默认显示专辑封面，右侧底部左侧为 `38 × 38 pt` 圆形封面/歌词切换开关、右侧为胶囊播放/下一首按钮，可在封面与同步歌词间原地切换（使用 `.transition(.blurReplace)` 与符号替换动效）。歌词态下点击歌词区域可直接打开全屏歌词；背后叠加低不透明度（`14%`）模糊封面氛围光晕。
- **待播 / 资料库概览**：`348 × 166 pt`，待播队列非空时以无嵌套底色的扁平行展示最多 3 首曲目（`26 × 26 pt` 封面、标题、艺人与等宽时长，行间 `1 pt` 极淡分割线与悬停高亮），点击直接跳转播放；待播队列为空时自动切换为 2×2 资料库统计网格（歌曲、专辑、喜欢、累计播放）。

## 下方开放画布分区

所有下方分区标题行与「最近播放」列表均与主轴宽度保持一致并居中对齐：

1. **最近播放**：无外框直接排布，标题行含「显示更多 >」，下方保留原生 `DetailedSongList`（`NativeSongTableView`）。
2. **探索专辑**：采用中性半透明胶囊在「最近添加 / 常听专辑」间切换，单行横向滚动展示（悬停显示左右翻页箭头与封面播放按钮），点击进入专辑详情。
3. **常听艺人**：无外框圆形头像（`104 × 104 pt`）单行横向滚动展示，按播放次数排序，点击进入艺人详情。
4. **快速歌单**：单行横向滚动展示「最多播放 Top 25」与用户歌单。

## 实现入口

- [HomeWidgetArea.swift](../MintPlayer/Views/Library/Home/HomeWidgetArea.swift)：固定尺寸小组件横向滚动区、双向 `.scrollTransition` 堆叠景深效果、快捷操作及合并封面/歌词切换的继续播放卡片。
- [HomeLyricsWidget.swift](../MintPlayer/Views/Library/Home/HomeLyricsWidget.swift)：歌词组件的加载、紧凑方框内嵌模式、单双行居中与背景遮罩。
- [HomeUpNextWidget.swift](../MintPlayer/Views/Library/Home/HomeUpNextWidget.swift)：扁平待播列表与空队列资料库统计。
- [HomeDiscoverySections.swift](../MintPlayer/Views/Library/Home/HomeDiscoverySections.swift)：Apple Music 风格单行横向滚动货架（探索专辑、常听艺人与快速歌单）。
- [HomeView.swift](../MintPlayer/Views/Library/Home/HomeView.swift)：视口宽度监听、全页居中主轴对齐、开放画布「最近播放」与详情导航。
- [MintTheme.swift](../MintPlayer/Views/Shared/MintTheme.swift)：共用悬停和按下效果。
