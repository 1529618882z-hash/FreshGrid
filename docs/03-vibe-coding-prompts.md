# 分阶段终版 Vibe Coding Prompt

- 文档状态：当前生效
- 更新日期：2026-12-05
- 关联文档：[产品规格与数据模型](./01-product-spec.md) | [iOS 液态玻璃与圆角设计规范](./02-ios-design-system.md)

## 使用方式

- 每次开启新开发会话，先粘贴「通用系统约束头」，再粘贴对应阶段的执行 Prompt。
- 按 `Prompt 0` 至 `Prompt 5` 顺序推进，每完成一步在 Xcode 预览或真机编译通过后再进入下一步。
- 如需让规划模型一次性了解项目全貌，直接使用文末「单次总览版主 Prompt」。

---

## 通用系统约束头

```text
你正在开发一款名为 FreshGrid 的原生 iOS 食材与食谱应用。严格遵守以下工程与设计铁律：

1. 目标平台与技术栈
- 语言与框架：Swift 6 并发规范、SwiftUI、SwiftData、VisionKit、Vision、UserNotifications、AppIntents。
- 最低系统版本：iOS 26.0，兼容 iOS 27 SDK。严禁在 Info.plist 中添加 UIDesignRequiresCompatibility。
- 界面语言：简体中文。

2. iOS 液态玻璃与圆角铁律
- Liquid Glass 仅用于功能交互层：TabView、NavigationStack、.toolbar、.sheet、.popover 与悬浮控制按钮。
- 严禁在主内容卡片、列表行、食材网格背景上大面积使用 .glassEffect()，严禁玻璃叠放玻璃。
- 移除不透明自定义导航栏与标签栏背景，确保滚动内容自然穿透底部标签栏并启用 .tabBarMinimizeBehavior(.onScrollDown)。
- 相邻悬浮玻璃控件必须包裹在 GlassEffectContainer 中；每屏最多一个 .buttonStyle(.glassProminent) 着色主按钮。
- 全部圆角使用连续曲率 .continuous，嵌套容器严格遵守同心圆角规则 R_inner = max(0, R_outer - D)，优先使用 ConcentricRectangle、.clipShape(.rect(corners: .concentric(minimum:))) 与 .containerShape。
- 配色遵循自适应浅深色模式、中性低饱和底色与低饱和鼠尾草绿强调色，临期用琥珀黄，紧急与过期用珊瑚红。
- 所有数值如热量、重量、百分比、价格、倒计时统一添加 .monospacedDigit()。

3. 数据层与安全铁律
- 所有 SwiftData @Model 必须兼容单 Apple ID CloudKit 私有数据库同步：严禁使用 @Attribute(.unique)，全部非可选属性提供默认值，全部 @Relationship 为 Optional 并声明 inverse。
- 视图层禁止直接写入 SwiftData，必须经由 Repository 协议访问，为后续接入自托管 Docker REST 与 MCP 后端保留无痛替换能力。
- API Key 仅存 iOS Keychain，严禁硬编码或写入 UserDefaults、SwiftData 与日志。
- 大图片文件存入 Application Support/Media/ 目录，仅在数据库中保存相对文件名。

4. 合规与代码质量铁律
- 严禁编写任何小红书、抖音、B站等平台的直连爬虫、视频下载或反爬绕过代码。
- 严禁在首版界面留下点击无反应的假按钮或「敬请期待」死入口。
- 完整实现错误处理、空状态与断网降级逻辑。
```

---

## Prompt 0 项目初始化与架构骨架 — 当前生效

```text
请先搭建 FreshGrid 的第一阶段 iOS 工程骨架，暂不实现复杂业务页面细节，确保代码结构清晰且可直接通过 Xcode 编译。

目录结构要求：
- App/：入口 FreshGridApp、依赖注入容器 AppContainer、根导航 RootTabView
- Domain/Models/：SwiftData 实体与纯值类型 DTO、枚举
- Domain/Repositories/：Repository 协议定义
- Data/SwiftData/：SwiftData 模型容器配置与 Repository 实现
- Data/Security/：KeychainHelper 密钥存取封装
- Data/Storage/：MediaFileStore 本地图片文件管理
- Data/Seed/：预设温区、预设厨具、保质期默认规则表、精简种子食谱 JSON
- Services/：AIService、OpenFoodFactsService、NotificationService、CutoutService 协议与占位实现
- DesignSystem/：ThemeTokens、颜色扩展、同心圆角辅助修饰符、共用徽章与空状态组件
- Features/：Fridge、Recommend、Plan、Kitchen、Search 五个独立模块目录

必须完整实现的实体：
StorageZone、InventoryItem、BarcodeCatalogEntry、CookwareItem、Recipe、MealPlanEntry、UserProfileSettings、InventoryActivityLog。
全部实体严格满足 CloudKit 兼容约束。

根导航 RootTabView 要求：
- 使用 iOS 26 TabView：冰箱、推荐、计划、厨房四个主标签，加独立的 Tab(role: .search) 悬浮搜索按钮。
- 启用 .tabBarMinimizeBehavior(.onScrollDown)。
- 首次启动自动幂等初始化四个默认温区：冷藏区、半冷藏区 0-4°C、急冻区、常温橱柜区，以及十二项常见家庭厨具预设。
- 根据 UserProfileSettings.defaultLaunchTabRaw 决定启动默认页，默认进入冰箱页。

同时生成一份 project.yml 供 XcodeGen 在 macOS 上一键生成 .xcodeproj。完成后输出文件清单与关键设计说明。
```

---

## Prompt 1 冰箱可调网格、温区管理与库存录入 — 当前生效

```text
基于现有工程骨架，完整实现「冰箱」核心模块、保质期规则引擎、本地通知与手动录入表单。

功能要求：
1. 冰箱主视图 FridgeView
- 顶栏提供「网格 / 列表」视图切换与「编辑分区」入口。
- 仅在存在临期或已过期条目时，顶部显示可横向滚动的预警摘要条，点击可快速筛选。
- 网格模式使用两列自适应布局渲染 StorageZone 卡片：columnSpan 为 2 时占满通栏，为 1 时半宽并排，高度按 heightWeight 三档呈现。
- 温区卡片采用中性实色背景与同心圆角 .containerShape，内部食材格使用 .clipShape(.rect(corners: .concentric(minimum: 14)))。
- 每个食材格展示圆形封面、名称、计量文本或四档余量指示条、临期状态色点。
- 列表模式按过期时间升序排列，分组展示已过期、三天内临期、正常、未设日期。
- 右下角使用 GlassEffectContainer 悬浮两个按钮：「扫码」与「入库」主按钮。

2. 温区自定义管理 ZoneEditorSheet
- 支持新增、重命名、修改温区类型与温度标注、切换半宽或通栏、调整高度权重三档、拖拽排序、归档删除。
- 删除含库存条目的温区前，必须要求用户选择将条目迁移至哪个目标温区。

3. 混合计量与手动录入 ItemEditorSheet
- 大类切换：生鲜食材 fresh、酱料调味 condiment、速食简餐 instantMeal。
- 计量模式：生鲜与速食默认精确计量，支持 g、kg、ml、l、piece、pack、bottle、serving；酱料默认四档余量「充足」「余半」「见底」「用尽」或百分比滑块，并允许一键切换精确计量。
- 支持填写热量千卡、蛋白质、碳水、脂肪及基准单位、单价或总价、开封状态、备注。
- 详情页支持快捷加减数量、一键切换酱料余量档位、一键标记已用尽或已丢弃，并记录 InventoryActivityLog。

4. 保质期规则引擎与本地提醒
- 在 Data/Seed/ShelfLifeRules.json 维护至少 50 种常见食材、酱料与速食在不同温区及未开封/已开封状态下的默认保存天数。
- 录入时自动给出建议过期日，允许手动改写为具体日期或天数；若已配置 AI 接口，提供「AI 估算保质期」按钮。
- 修改温区或切换开封状态时，弹出确认提示询问是否按新规则重算过期日。
- 接入 UNUserNotificationCenter，按用户设置的提前天数与提醒时刻调度本地通知。

完成后列出新增与修改的文件及可自检的交互场景。
```

---

## Prompt 2 扫码缓存优先、AI 视觉识别与小票批量导入 — 当前生效

```text
请实现 OpenAI 兼容 AI 服务层、厨房设置页模型配置，以及扫码入库、拍照识别、小票与订单截图批量导入功能。

功能要求：
1. AI 设置与 OpenAI 兼容客户端
- 在「厨房」页新增 AI 配置入口：自定义 Base URL、API Key 写入 Keychain、文本推理模型名、视觉识别模型名、复用同一模型开关、连接测试按钮。
- AIService 封装 OpenAI /v1/chat/completions 兼容请求，默认超时 30 秒，支持严格 JSON 解析与 Markdown 代码块剥离容错。
- 上传图片前在端侧缩放长边至不超过 1280px 并转为 JPEG 质量 0.75。
- 明确区分未配置 Key、网络超时、鉴权失败、JSON 格式异常四类错误并给出中文提示。

2. 扫码入库降级链路 BarcodeScanFlow
- 使用 VisionKit DataScannerViewController 扫描 EAN-13、EAN-8、UPC-A、UPC-E 条形码，不支持扫码或无相机权限时展示清晰引导与手动输入条码框。
- 扫码命中顺序：
  第一步查本地 BarcodeCatalogEntry 缓存，命中后直接预填 ItemEditorSheet。
  第二步请求 Open Food Facts API，超时 5 秒，解析名称、品牌、净含量与每百克营养数据。
  第三步若未命中，直接呈现「拍摄包装正面与营养成分表」引导页，调用视觉模型提取字段并预填。
- 用户保存条目时，同步更新或写入 BarcodeCatalogEntry 缓存，保证复购扫码离线秒出。

3. AI 拍照识别与小票/订单截图批量导入
- 支持从相机或系统相册导入一至两张图片，区分两种模式：
  - 食材与包装识别：返回单个或多个候选条目含名称、大类、建议温区、计量、营养与建议保质期。
  - 小票与买菜订单截图解析：批量提取商户、日期、商品列表、数量、单位与总价。
- 识别结果进入可编辑的批量确认列表，支持逐条勾选、修改温区、修改数量与价格后一键入库，并写入 InventoryActivityLog。
```

---

## Prompt 3 端侧 Vision 前景抠图与碗缘食材封面 — 当前生效

```text
请实现端侧食材封面生成组件 CutoutService 与封面选择交互，离线免费运行，不依赖云端生图接口。

功能要求：
1. CutoutService
- 使用 iOS Vision 框架 VNGenerateForegroundInstanceMaskRequest 对用户拍摄或选取的纯食材照片进行主体前景分割。
- 异步在后台任务执行，计算前景非透明像素包围盒，自动居中缩放并留出 12% 视觉呼吸边距，输出 512x512 透明底 PNG。
- 当主体检测失败、图像无显著前景或运行在不支持该请求的模拟器环境时，自动降级为居中正方形裁剪并提示用户。

2. 碗缘模板与封面样式
- 支持五种 coverStyleRaw：symbol 分类图标、circlePhoto 原图圆形、cutoutCircle 纯白或浅灰底抠图圆形、cutoutBowl 抠图叠加碗缘、aiDish 预留字段。
- 使用 SwiftUI Canvas 或矢量绘制内置 4 套俯拍器皿边缘模板：素白陶瓷碗、浅灰磨砂盘、原木托盘、透明玻璃碗，分别适配浅色与深色模式亮度。
- 在 ItemEditorSheet 中提供实时预览与样式切换胶囊，保存时将渲染后的缩略图写入 MediaFileStore 并清理旧文件，避免沙盒冗余堆积。
```

---

## Prompt 4 厨具档案、种子食谱库、AI 推荐与烹饪扣减 — 当前生效

```text
请完整实现「厨具档案」「推荐」「全局搜索」、烹饪后确认扣减卡片与基础 App Intents。

功能要求：
1. 厨具档案 CookwareView
- 位于「厨房」页，展示预置厨具网格卡片，支持一键切换是否已拥有，支持新增与删除自定义厨具。

2. 内置种子食谱库 SeedRecipes.json
- 编写 24 道结构化中文种子食谱，覆盖以下风格：
  - 一人食电饭煲一锅出与电蒸锅快手菜
  - 减脂高蛋白低卡餐
  - 生鲜食材搭配速食简餐混搭，如方便面升级、即食鸡胸肉拌面、冷冻饺子汤锅、速食咖喱饭
  - 免开火十分钟快手简餐
- 每道食谱包含完整量化食材、单份热量与三大营养素、预计耗时、口味标签、目标标签、所需厨具代码、带可选计时秒数的分步说明。

3. 推荐页与「不知道吃什么」决策窗 RecommendView
- 顶部提供「不知道吃什么」决策入口，弹出支持高度切换的 .sheet 筛选窗，维度包括：
  口味倾向、饮食目标、库存策略含优先消耗临期与库内高匹配与免库存随机灵感、餐食形态、烹饪时长、用餐人数一至六人、厨具约束含默认仅限已拥有与临时指定单件厨具。
- 本地匹配算法：排除非量化基础调料，硬过滤缺失厨具，按 Score = 0.7 * M + 0.3 * min(1, U) 排序，其中 M 为主料匹配率，U 为命中临期条目加权值。
- 已配置 AI Key 时支持调用 textModel 结合当前库存、临期清单、已拥有厨具、今日剩余热量预算与所选维度实时生成 3 道结构化食谱，允许一键收藏保存至 SwiftData。
- 未配置 AI Key 或断网时，无缝使用本地种子库匹配与随机推荐，界面清楚标明当前为本地推荐模式。

4. 食谱详情与确认扣减 RecipeDetailView
- 顶部支持按用餐人数动态缩放全部食材用量与热量。
- 逐行标出食材库存状态：在库充足、在库临期、在库余量不足、缺失。
- 点击「我做好了」后弹出确认扣减卡片 DeductionConfirmSheet：
  - 精确计量条目预填按人数缩放后的扣减数值，支持手动微调与取消勾选。
  - 酱料条目提供余量档位一键下调如充足改为余半。
  - 确认后在单一事务中更新库存、记录 InventoryActivityLog、递增 Recipe.cookedCount，并询问是否同步记入今日对应餐次。

5. 全局搜索 GlobalSearchView 与 App Intents
- 绑定 Tab(role: .search)，实时检索在库条目、温区、种子食谱与收藏食谱，支持快速跳转详情。
- 实现四个基础 AppIntent：查询临期食材清单、按温区查询库存、打开快速入库、触发今日吃什么随机推荐，便于 Siri 与 Apple 快捷指令联动。
```

---

## Prompt 5 营养目标与间歇性断食模块 — 当前生效

```text
请实现「计划」页首版今日餐次视图、营养目标配置与间歇性断食逻辑。

功能要求：
1. 营养与断食偏好配置
- 在「厨房」页与「计划」页顶部均可进入配置页。
- 支持设置每日目标热量千卡、蛋白质、碳水、脂肪克数，提供按体重与目标一键估算的辅助计算器。
- 支持断食模式：无断食、16-8、18-6、自定义进食窗口起止时间。
- 切换 16-8 或 18-6 时，修改开始时间自动联动计算结束时间。

2. 今日餐次与跳过重分配 PlanView
- 顶部状态卡展示当前处于「进食窗口」或「断食窗口」、距下次切换倒计时、今日已摄入与剩余热量及三大营养素进度。
- 下方展示早餐、午餐、晚餐、加餐四张同心圆角卡片。
- 每张餐次卡片支持一键「跳过此餐」开关；开启 16-8 或 18-6 时可一键建议跳过窗口外餐次。
- 跳过任意餐次后，按默认权重早餐 0.25、午餐 0.40、晚餐 0.35 将剩余待分配预算自动重分配至未跳过且未完成餐次，四大营养指标同步更新并附带平滑数值过渡动画。
- 支持为每个餐次关联种子或收藏食谱，或快速添加临时自定义餐食与热量，一键标记已食用。
- 全部餐次均被跳过时，展示清晰提示而非除零异常。

3. 本地提醒
- 在 NotificationService 中补充进食窗口开启与结束的每日重复本地通知，支持独立开关控制。
- 为预算重分配算法、保质期重算逻辑与库存匹配评分补充 Swift Testing 单元测试。
```

---

## Phase 2 续作 Prompt 模板 — 暂停或未实施

```text
在第一阶段实机验收通过后，扩展以下第二阶段能力，严格沿用现有 Repository 协议与 HIG 液态玻璃规范：
1. 完整食谱库与导入拆解：支持手动编辑、粘贴图文文案、截图 OCR 与 iOS Share Extension 分享扩展，经 AI textModel 或 visionModel 转为标准量化 Recipe 结构；不做小红书等平台直连抓取。
2. 本地视频导入：从 PhotosPicker 选取用户本地视频，使用 AVAssetImageGenerator 抽关键帧并结合端侧语音转写提取文本，汇总发送至多模态模型拆解食谱。
3. 每周饮食计划与自动采购清单：新增周视图排期，联动每日断食跳过状态；汇总周计划所需食材并扣减当前有效库存，生成按品类分组的采购清单，勾选已购后一键批量入库。
4. 热量与库存周报：基于 MealPlanEntry 与 InventoryActivityLog，使用 Swift Charts 绘制近七日热量、三大营养素达标趋势、食材消耗率与过期浪费金额。
5. 拿手菜分享海报：基于 SwiftUI ImageRenderer 本地导出 1080px 宽高清卡片图，调用 ShareLink 分享。
6. AI 按需生图封面：在食谱详情页增加手动触发按钮，调用 OpenAI 兼容 Images 接口生成统一俯拍美食风格封面并缓存本地。
```

---

## Phase 3 续作 Prompt 模板 — 暂停或未实施

```text
在第二阶段稳定运行后，扩展以下第三阶段能力：
1. 独立轻量 Docker 后端：使用 FastAPI 或 Go 加 SQLite/PostgreSQL，提供 Dockerfile 与 docker-compose.yml，支持部署在 ARM64 或 x86_64 家庭服务器如 N1、iStoreOS 与 NAS，电脑关机后独立运行。
2. 对外接口与个人 Agent 集成：暴露鉴权 REST API 与标准 MCP Server 工具集，支持查询全量与临期库存、录入采购条目、扣减库存、查询厨具与生成餐次计划。
3. 客户端同步层：新增 RemoteSyncedRepository 实现，基于 updatedAt 与软删除标记同步本地 SwiftData，并支持跨 Apple ID 家庭组共享同一冰箱。
4. iOS 生态联动：接入 HealthKit 写入膳食营养记录，新增 ActivityKit 灵动岛与锁屏 Live Activities 断食倒计时及步骤计时器。
5. App Store 上架改造：将客户端自带 Key 模式切换或兼容官方服务端 AI 代理网关，补齐用户鉴权、速率限制、隐私清单 PrivacyInfo.xcprivacy 与审核说明。
```

---

## 单次总览版主 Prompt

```text
请以原生 SwiftUI 开发面向 iOS 26 及以上并兼容 iOS 27 SDK 的食材与食谱应用 FreshGrid。

产品定位：先面向个人与小范围自用，架构预留后续上架 App Store 与独立 Docker 后端扩展能力。

核心分期：
- 第一阶段聚焦日常闭环：冰箱库存与临期管理、厨具档案、营养与断食控制、AI 餐食推荐含免库存随机入口。
- 第二阶段扩展：食谱文案/截图/分享扩展与本地视频导入拆解、每周计划、自动采购单、周报、拿手菜本地分享图、AI 按需生图封面。
- 第三阶段扩展：独立 Docker 后端提供 REST 与 MCP 接口供个人 Agent 调用、跨 Apple ID 家庭共享冰箱、HealthKit 与灵动岛。

视觉与交互规范：
- 严格遵循 Apple Liquid Glass 规范：仅在 TabView、NavigationStack、.toolbar、.sheet、.popover 与悬浮控制按钮等交互层使用液态玻璃；禁止玻璃叠放玻璃，禁止内容卡片泛用玻璃，移除不透明导航栏背景，禁止写入 UIDesignRequiresCompatibility。
- 采用连续曲率圆角与同心圆角，公式 R_inner = max(0, R_outer - D)，优先使用 ConcentricRectangle、.clipShape(.rect(corners: .concentric(minimum:))) 与 .containerShape。
- 四主标签加独立悬浮搜索按钮：冰箱、推荐、计划、厨房，启用 .tabBarMinimizeBehavior(.onScrollDown)，默认进入冰箱页并允许在设置中切换默认首页为推荐页。
- 自适应浅深色模式，中性低饱和底色配低饱和鼠尾草绿强调色，临期用琥珀黄，紧急与过期用珊瑚红，全部数字使用 .monospacedDigit()。

数据与功能要求：
- 客户端抽离 Repository 协议层，首版采用 SwiftData 加单 Apple ID iCloud 同步与 App Intents，所有 @Model 严格遵守 CloudKit 兼容要求。
- 冰箱视图为结构化可调网格，预置冷藏、半冷藏 0-4°C、急冻、常温橱柜四类温区，支持增删温区、调整格块比例、拖拽排序与过期时间列表切换。
- 区分生鲜食材、酱料调味、速食简餐三类对象；采用混合计量，生鲜与速食记录重量体积或件数，酱料默认四档余量「充足/余半/见底/用尽」或百分比并允许切换精确值；烹饪完成后弹出预填确认卡片微调扣减。
- 保质期按品类、温区与开封状态查询本地规则表，支持 AI 估算、手动覆盖及变更温区或开封时提示重算，配合本地临期通知。
- 入库支持手动、AI 拍照识别、扫码本地缓存优先再查 Open Food Facts 未命中时引导拍摄营养表解析并缓存条码，价格支持手动与小票或买菜订单截图批量解析。
- 食材封面采用端侧 Vision VNGenerateForegroundInstanceMaskRequest 前景抠图与圆形裁切，可选叠加 4 套内置俯拍碗盘边缘模板。
- 内置 24 道一人食、电饭煲、电蒸锅与速食混搭结构化种子食谱，不做小红书等平台直连抓取。
- 推荐页提供「不知道吃什么」决策窗，支持口味、目标、库存匹配与免库存随机、餐食形态、时长、用餐人数缩放与厨具硬过滤。
- 营养记录总热量千卡与碳水、蛋白质、脂肪；断食支持 16-8、18-6、自定义窗口与手动跳过早中晚餐，自动按权重重分配剩余餐次预算并发送本地提醒。
- AI 采用 OpenAI 兼容协议，支持自定义 Base URL 与文本/视觉双模型槽位，API Key 仅存 iOS Keychain。
```
