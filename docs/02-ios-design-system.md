# iOS 液态玻璃与圆角设计规范

- 文档状态：当前生效
- 目标系统：iOS 26 及以上 SDK，兼容 iOS 27
- 更新日期：2026-12-05
- 官方参考：[Adopting Liquid Glass](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass)
- 关联文档：[产品规格与数据模型](./01-product-spec.md) | [分阶段终版开发 Prompt](./03-vibe-coding-prompts.md)

## 核心视觉分层原则

Liquid Glass 是悬浮于主内容之上的**功能交互层**，负责呈现折射、镜面高光与动态形变，禁止侵占内容表达空间。

| 层级 | 职责范围 | 允许使用的材质 | 典型组件 |
| --- | --- | --- | --- |
| 背景画布层 | 承托整个页面底色 | 自适应中性纯色或极弱渐变 | `Color.appCanvas` |
| 主内容层 | 呈现数据、卡片、正文与食材照片 | 实色卡片表面或标准材质 `ultraThin` / `thin` / `regular` / `thick` | 冰箱温区卡片、食材网格项、食谱详情、营养进度卡 |
| 富媒体浮层 | 叠加在照片或视频上的轻量角标与按钮 | Liquid Glass `.clear` 变体，需校验文字对比度 | 食材封面快捷按钮、食谱头图返回与收藏钮 |
| 功能交互层 | 全局导航、工具栏、筛选条与主悬浮按钮 | Liquid Glass `.regular` 变体 | `TabView` 标签栏、`NavigationStack` 导航栏、`.toolbar`、`.sheet`、`.popover`、悬浮录入按钮 |

### 强制禁令
- **禁止玻璃叠放玻璃**：禁止在已有 `glassEffect` 的容器内部再嵌套另一个玻璃卡片。
- **禁止内容层泛用玻璃**：冰箱里的每一格食材卡片、每一条列表行不得全部套用 `.glassEffect()`，否则会导致折射噪点、可读性下降与滚动掉帧。
- **禁止覆盖系统栏不透明背景**：移除旧式 `toolbarBackground(.visible)` 不透明纯色填充，让内容自然滚过导航栏与标签栏底部以触发系统折射与边缘渐隐。
- **禁止依赖兼容回退键**：iOS 27 SDK 已忽略 `Info.plist` 中的 `UIDesignRequiresCompatibility`，新工程严禁写入该键。

## 材质变体与系统可读性适配

- **`.regular`**：默认变体，具备均衡的光学扩散与背板对比，用于导航栏、底部标签栏、工具栏、筛选胶囊与悬浮主操作按钮。
- **`.clear`**：高透变体，仅用于覆盖在摄影图片、深色遮罩或富媒体背景之上的悬浮控件；禁止直接盖在浅色文字列表上方。
- **系统外观动态滑块兼容**：
  - iOS 26.1 起用户在系统设置中可切换 `Clear` 与 `Tinted` 两档液态玻璃外观。
  - iOS 27 升级为连续透明度与着色滑块，且受「设置 > 辅助功能 > 显示与文字大小」中的「降低透明度」与「增强对比度」覆盖。
  - 自定义玻璃控件中的文字与图标必须使用系统语义前景色 `.primary`、`.secondary` 或高对比前景，严禁硬编码半透明浅灰文字。
- **应用图标规范**：使用苹果官方 Icon Composer 制作多图层液态玻璃图标，确保在默认、深色与着色主屏外观下层次清晰。

## SwiftUI 关键 API 规范

```swift
// 1. 底部四主标签加独立悬浮搜索按钮，向下滚动自动收缩
TabView(selection: $selectedTab) {
    Tab("冰箱", systemImage: "refrigerator", value: AppTab.fridge) {
        FridgeView()
    }
    Tab("推荐", systemImage: "sparkles", value: AppTab.recommend) {
        RecommendView()
    }
    Tab("计划", systemImage: "calendar", value: AppTab.plan) {
        PlanView()
    }
    Tab("厨房", systemImage: "frying.pan", value: AppTab.kitchen) {
        KitchenView()
    }
    Tab(value: AppTab.search, role: .search) {
        GlobalSearchView()
    }
}
.tabBarMinimizeBehavior(.onScrollDown)
```

```swift
// 2. 相邻悬浮玻璃控件包裹于 GlassEffectContainer 以启用融合动效
GlassEffectContainer(spacing: 12) {
    HStack(spacing: 12) {
        Button {
            openBarcodeScanner()
        } label: {
            Image(systemName: "barcode.viewfinder")
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.glass)

        Button {
            openQuickAdd()
        } label: {
            Label("入库", systemImage: "plus")
                .padding(.horizontal, 16)
                .frame(height: 44)
        }
        .buttonStyle(.glassProminent)
        .tint(Color.appAccent)
    }
}
```

```swift
// 3. 自定义玻璃控件修饰顺序：先定内边距与外观，再加 glassEffect
Text("3 项临期")
    .font(.subheadline.weight(.medium))
    .padding(.horizontal, 14)
    .padding(.vertical, 8)
    .glassEffect(.regular.interactive(), in: .capsule)
```

- 滚动边界过渡统一使用系统默认或 `.scrollEdgeEffectStyle`，配合边缘到边缘布局，确保列表内容可以穿透底部标签栏上下滚动。
- 强调色 `.tint` 在玻璃层仅用于每屏唯一的主操作按钮，其余辅助按钮保持无着色原生玻璃。

## 连续曲率圆角与同心圆角规范

### 连续曲率 Squircle
- iOS 全部圆角均采用曲率平滑过渡的连续圆角，而非标准几何圆弧。
- SwiftUI `RoundedRectangle(cornerRadius:style: .continuous)` 显式保持 `.continuous`。
- UIKit 组件设置 `layer.cornerCurve = .continuous`。
- Figma 设计稿同步设置约 `60%` 的 `Corner Smoothing`。

### 同心圆角公式
嵌套容器的内外圆角必须共享同一圆心，避免出现平行度断裂与边角挤压。设外层圆角半径为 $R_{\text{outer}}$，内外边缘间距为 $D$，内层圆角半径满足：

$$R_{\text{inner}} = \max(0,\; R_{\text{outer}} - D)$$

### 优先使用系统动态同心 API
禁止在屏幕边缘容器与弹窗内硬编码固定圆角数值，优先按以下顺序选用 SwiftUI 原生接口：

1. `ConcentricRectangle` 与 `clipShape(.rect(corners: .concentric))`：自动读取父容器 `.containerShape` 或设备屏幕圆角。
2. `.rect(corners: .concentric(minimum: 12))`：当元素远离屏幕边角或内边距较大时，保证内角不低于最小视觉圆角。
3. `ContainerRelativeShape()`：用于小组件与已声明 `.containerShape` 的子卡片。
4. `geometry.concentricCornerRadii`：需要数值驱动自定义绘制或动画时在 `GeometryReader` 中读取。
5. `Capsule()`：悬浮工具栏、筛选标签、按钮默认使用胶囊形态，半径自动锁定为短边的一半。

```swift
// 冰箱温区卡片与内部食材格同心嵌套示例
VStack(alignment: .leading, spacing: 12) {
    ZoneHeaderView(zone: zone)
    LazyVGrid(columns: columns, spacing: 10) {
        ForEach(items) { item in
            IngredientTileView(item: item)
                .clipShape(.rect(corners: .concentric(minimum: 14)))
        }
    }
}
.padding(14)
.background(Color.appSurface, in: .rect(cornerRadius: 28, style: .continuous))
.containerShape(.rect(cornerRadius: 28, style: .continuous))
```

### 内容层嵌套参考标尺
当父容器脱离屏幕边角且未继承设备外框时，采用固定同心阶梯，确保全应用视觉统一：

| 嵌套层级 | 外层半径 | 内边距 | 内层计算半径 | 典型用途 |
| --- | --- | --- | --- | --- |
| 弹窗或主外框 | 跟随系统 Sheet 或 `28pt` | `14pt` | `14pt` | 冰箱温区大卡片、决策弹窗外框 |
| 次级内容卡片 | `22pt` | `10pt` | `12pt` | 食谱推荐卡片、今日餐次卡片 |
| 紧凑信息块 | `16pt` | `8pt` | `8pt` | 营养素小块、厨具勾选块 |
| 悬浮按钮与标签 | `Capsule` | `8-16pt` | 短边一半 | 筛选标签、工具条按钮、临期胶囊 |

## 色彩与明暗主题 Token

整体采用**自适应浅深色模式**、**中性低饱和底色**与**低饱和鼠尾草绿主强调色**，避免高饱和色块干扰食材摄影原色与玻璃折射。

| Token 名称 | 浅色模式参考值 | 深色模式参考值 | 语义用途 |
| --- | --- | --- | --- |
| `appCanvas` | `#F5F6F4` | `#0E100E` | 页面主背景画布 |
| `appSurface` | `#FFFFFF` | `#181B18` | 冰箱温区卡片与食谱主卡片 |
| `appSurfaceSecondary` | `#ECEFEA` | `#232723` | 内部食材格、输入框与次级分区 |
| `appBorderSubtle` | `rgba(0,0,0,0.06)` | `rgba(255,255,255,0.09)` | 极细描边分隔 |
| `appAccent` | `#5F7A61` | `#84A586` | 低饱和鼠尾草绿，主操作按钮、选中态 |
| `appAccentSoft` | `rgba(95,122,97,0.14)` | `rgba(132,165,134,0.20)` | 柔和标签底色、进度条背景 |
| `statusFresh` | `#4F8A5B` | `#74B481` | 剩余天数大于三天、达标态 |
| `statusSoon` | `#C88A1E` | `#E4AD45` | 临期二至三天，琥珀黄 |
| `statusUrgent` | `#C94A3F` | `#E66E63` | 临期零至一天及已过期，珊瑚红 |
| `zoneChilledTint` | `#4E7FA3` | `#77A9CE` | 冷藏温区微小图标点缀 |
| `zoneSoftFreezeTint` | `#3B8B8C` | `#64B5B6` | 零至四度半冷藏图标点缀 |
| `zoneFrozenTint` | `#5C6FA8` | `#889BD3` | 急冻温区图标点缀 |
| `zonePantryTint` | `#9E7B56` | `#C5A27B` | 常温橱柜图标点缀 |

## 排版、间距与触控规范

- **字体族**：遵循系统原生 SF Pro 与苹方，不引入厚重装饰字体。
- **等宽数字**：所有热量千卡、克重、毫升、余量百分比、过期倒计时天数、单价与断食计时统一附加 `.monospacedDigit()`，避免数值跳动与对不齐。
- **字号层级**：
  - 页面大标题：`.largeTitle.weight(.bold)`
  - 温区与区块标题：`.headline.weight(.semibold)`
  - 食材与食谱名称：`.body.weight(.medium)`
  - 计量与保质期副文：`.footnote`
  - 营养指标大数值：`.title2.weight(.semibold)` 搭配 `.monospacedDigit()`
- **页面边距**：水平安全边距 `16pt`，温区卡片间距 `12pt`，卡片内边距 `14pt`，内部食材格间距 `10pt`。
- **触控热区**：所有可点击图标、档位切换钮与勾选框最小热区不低于 `44pt × 44pt`。
- **动态字体**：支持系统 Dynamic Type，关键横向行在超大字号下自动换行或切换纵向布局。

## 核心页面视觉映射

### 1. 冰箱页
- 顶部导航栏：左侧标题与视图切换胶囊，右侧「编辑分区」图标按钮。
- 顶部摘要条：仅存在临期或过期条目时显示横向可滚动预警条，点击直接筛选。
- 主体内容区：两列自适应网格渲染 `StorageZone` 卡片；`columnSpan = 2` 为通栏层架，`columnSpan = 1` 为并排双格。每个温区卡片以极细色点区分温区类型，右上角展示温度与条目数。
- 内部食材格：圆形食材封面或俯拍碗缘封面居中，下方两行紧凑展示名称、计量或四档余量条、临期状态点。
- 右下角悬浮操作组：用 `GlassEffectContainer` 包裹「扫码」与「入库」主按钮。

### 2. 推荐页
- 顶部主卡：「不知道吃什么」快捷入口卡片，一键弹出半屏 `.sheet` 决策窗。
- 决策窗：分组胶囊筛选器，底部固定 `.buttonStyle(.glassProminent)` 主按钮「生成推荐」。
- 结果区：纵向卡片流展示三道推荐菜品，显著标出库存匹配度、优先消耗的临期食材徽章、所需厨具图标、耗时与单份热量。
- 免库存模式：顶栏支持一键切换「仅随机灵感」，不依赖任何已录入库存即可使用。

### 3. 计划页
- 顶部断食状态卡：展示当前方案如 `16-8`、进食窗口起止时间、今日剩余热量与三大营养素环形或分段条。
- 餐次列表：早、午、晚、加餐四张同心圆角卡片，每张提供「跳过此餐」快捷切换，切换后平滑动画更新其余餐次重分配预算。
- 次版扩展位：顶部预留「今日 / 本周」分段结构，首版不显示残缺占位页。

### 4. 食材圆形与碗缘封面组件
- 画布比例 `1:1` 圆形裁剪。
- 可选碗缘模板采用轻微顶视内阴影与素色陶瓷边缘，浅深色模式各自匹配边缘亮度。
- 封面叠加临期天数角标时使用 `.glassEffect(.clear, in: .capsule)` 并辅以极弱暗角确保白字可读。

## 反模式禁止清单

- 禁止使用大面积高饱和霓虹渐变、紫色发光阴影或赛博毛玻璃背景。
- 禁止给所有内容卡片统一写死 `cornerRadius: 16` 而不考虑父子内边距同心关系。
- 禁止使用多于一种主强调色，禁止将警告红或琥珀黄当作普通装饰按钮色。
- 禁止在单屏放置超过一个 `.glassProminent` 着色主按钮。
- 禁止在首版中塞入点击后仅弹「敬请期待」的无效按钮。

## 实机视觉验收清单 — 待实机核对

1. 在 iOS 26 与 iOS 27 真机上分别将系统 Liquid Glass 调至最透明 Clear 档与最实色 Tinted 档，确认全部导航栏、悬浮按钮与封面角标文字可读。
2. 开启系统「降低透明度」与「增强对比度」辅助功能，确认无白底白字或黑底黑字退化。
3. 切换浅色与深色模式，确认碗缘模板、温区描边与鼠尾草绿强调色无刺眼反差。
4. 在不同屏幕尺寸 iPhone 上检查弹窗与温区卡片的嵌套圆角是否保持同心。
5. 向下滚动冰箱与推荐长列表，确认底部 `TabView` 自动收缩平滑且滚动帧率稳定。
6. 将系统字体调大两档，确认计量数字、餐次预算与筛选胶囊无截断重叠。
