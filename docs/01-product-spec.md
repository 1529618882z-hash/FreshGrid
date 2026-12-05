# 食材与食谱 iOS 应用产品规格与数据模型

- 文档状态：当前生效
- 更新日期：2026-12-05
- 关联文档：[文档索引](./README.md) | [iOS 液态玻璃与圆角设计规范](./02-ios-design-system.md) | [分阶段终版开发 Prompt](./03-vibe-coding-prompts.md) | [更新日志](../CHANGELOG.md)
- 应用显示名称：`鸡面家的饭`
- 工程代号与 Target：`FreshGrid`
- Bundle Identifier：`com.freshgrid.app`
- 最新验证基线：Run #10 提交 `f86f766`

## 已锁定设计决策

| 决策维度 | 最终结论 | 关键约束与原因 |
| --- | --- | --- |
| 技术栈与构建路径 | 原生 SwiftUI，面向 iOS 26 及以上，使用自有 Mac 或云端 macOS 编译 | 完整调用系统级 Liquid Glass 与 `ConcentricRectangle` |
| 分发范围 | 暂时自用与小范围试用，后续计划上架 App Store | 前期避开多租户鉴权与计费负担，架构保留扩展能力 |
| 存储与 Agent 接口 | 客户端抽象 Repository 层；首版 SwiftData 搭配 iCloud 与 App Intents，次版挂接 Docker 或云端后端提供 REST 与 MCP 接口 | iOS 后台挂起无法常驻对外开放 HTTP 服务，且避免首版编写复杂双向离线同步 |
| 跨账号共享时机 | 首版仅支持单 Apple ID 多设备同步，跨账号家庭共享冰箱延后至次版后端 | SwiftData 原生 CloudKit 同步不支持跨账号 `CKShare` |
| 首版主闭环 | 库存管理、临期提醒、厨具档案与 AI 餐食推荐，附带免库存快速推荐入口 | 降低首版范围风险，兼顾记录库存与免库存两类习惯 |
| AI 接入与密钥 | OpenAI 兼容协议自带 Key 与自定义 Base URL，密钥写入 iOS Keychain | 兼容主流云端模型与自建中转网关，避开国行 Apple Intelligence 地区限制 |
| 冰箱界面形态 | 结构化可调网格，预置冷藏、半冷藏、急冻与常温橱柜，支持增删温区、调整格块比例与列表切换 | 兼顾冰箱视觉隐喻、小屏单手操作效率与同心圆角规范 |
| 计量与扣减机制 | 混合计量加烹饪后确认扣减 | 生鲜与速食记录重量、体积或件数；酱料默认记录四档余量或百分比并支持切换精确值 |
| 入库与价格策略 | 手动录入、AI 拍照加扫码本地缓存优先，未命中引导拍摄营养成分表并缓存条码；价格支持手动与小票订单截图批量导入 | 弥补开源条码库对国内预包装食品覆盖不足与缺少免费实时价格库的问题 |
| 食谱导入边界 | 粘贴文案、截图识别、分享扩展加内置一人食与电饭煲种子库；次版支持本地视频或字幕导入，不做平台直连抓取 | 避免防盗链失效、反爬拦截与 App Store 审核风险 |
| 营养与断食深度 | 总热量千卡搭配碳水、蛋白质、脂肪三大营养素；支持 16-8、18-6、自定义窗口与手动跳过餐次重分配预算 | 营养成分表可顺带提取三大营养素；HealthKit 与灵动岛放次版 |
| 封面与分享图 | 端侧 Vision 前景抠图加圆形与可选碗缘模板；AI 统一菜式生图放次版按需触发；分享图本地渲染 | 控制延迟与生图费用，离线可用 |
| 导航与默认首页 | 四主标签加独立悬浮搜索按钮：冰箱、推荐、计划、厨房；默认进入冰箱页，设置支持切换默认首页为推荐页 | 贴合 iOS 26 及以上 `TabView` 规范并平衡两类用户入口 |
| 色彩与主题基调 | 自适应浅深色模式，中性底色配低饱和鼠尾草绿强调色，临期与过期用琥珀黄与珊瑚红 | 突出食材照片原色，防止高饱和着色干扰玻璃折射 |

## 分阶段范围规划

### 第一阶段 MVP 核心闭环 — 当前生效

1. **导航与基础骨架**
   - 底部四主标签「冰箱」「推荐」「计划」「厨房」搭配独立悬浮搜索按钮 `Tab(role: .search)`。
   - 首页支持在设置中切换为「冰箱」或「推荐」，默认「冰箱」。
   - 全局搜索覆盖库存条目、温区、内置种子食谱与已收藏 AI 食谱。
2. **冰箱库存与温区管理**
   - 预置四类温区：冷藏区、半冷藏区零至四度、急冻区、常温橱柜区。
   - 支持新增、编辑、删除自定义温区，支持调整温区层架顺序与分格跨度比例。
   - 视图支持「冰箱网格」与「过期时间列表」一键切换，顶部展示临期与已过期预警摘要条。
   - 库存大类区分「生鲜食材」「酱料调味」「速食简餐」。
   - 混合计量模式：生鲜与速食支持重量克或千克、体积毫升或升、件数；酱料默认支持「充足」「余半」「见底」「用尽」四档或百分比滑块，并允许切换精确计量。
3. **保质期规则引擎与提醒**
   - 内置本地默认保质期规则表，按「食材品类 + 温区类型 + 开封状态」返回建议保存天数。
   - 未命中规则表时调用 AI 文本接口估算建议天数，用户始终可手动覆盖具体过期日期或天数。
   - 条目移动至不同温区，或从「未开封」切换为「已开封」时，弹出提示询问是否按新条件重算过期日期。
   - 通过 `UNUserNotificationCenter` 发送本地临期与过期提醒，默认提前三天与一天，支持自定义提醒时间。
4. **多通道入库与价格记录**
   - 手动表单录入。
   - 扫码入库：使用 VisionKit 扫描条形码，依次查询本地历史映射表与 Open Food Facts 公开接口；未命中时引导拍摄包装正面与营养成分表，交由视觉模型提取名称、规格、热量、三大营养素与建议保质期，确认后自动写入本地条码缓存。
   - AI 拍照识别：拍摄纯食材、速食包装或酱料瓶身，自动预填条目信息并支持批量确认。
   - 价格匹配：支持手动填写单价或总价，支持拍摄购物小票或线上买菜订单截图由视觉模型批量拆分条目、数量与价格。
5. **端侧食材封面裁切**
   - 拍摄或从相册选取纯食材照片后，调用 iOS 原生 Vision `VNGenerateForegroundInstanceMaskRequest` 提取主体前景。
   - 自动居中裁切为圆形封面，可选叠加内置俯拍碗盘边缘蒙版。
   - 抠图失败或非纯物体图片时，平滑回退为普通居中圆形裁切。
6. **家庭厨具档案**
   - 预置常见厨具清单：电饭煲、电蒸锅、炒锅、平底不粘锅、汤锅、空气炸锅、微波炉、烤箱、电磁炉、破壁机、养生壶、免开火工具。
   - 支持勾选已拥有厨具与新增自定义厨具，作为推荐引擎的硬过滤条件。
7. **AI 食谱推荐与快速决策窗口**
   - 推荐页内置「不知道吃什么」快速决策弹窗，维度如下：
     - 口味倾向：清淡、咸鲜、酸辣、重口、不限。
     - 饮食目标：减脂、均衡、放纵、不限。
     - 库存策略：优先消耗临期、库内高匹配、免库存随机灵感。
     - 餐食形态：正餐烹饪、速食简餐混搭、电饭煲一锅出、免开火快手、不限。
     - 烹饪时长：十分钟内、二十分钟内、四十分钟内、不限。
     - 用餐人数：默认一人食，支持一至六人动态缩放用量与热量。
     - 厨具过滤：默认仅限已登记厨具，支持临时单选指定厨具如「仅用电饭煲」。
   - 内置二十至三十道结构化种子食谱，覆盖一人食、电饭煲快手、电蒸锅减脂、食材搭配速食简餐风格，确保无网络或未配置 API Key 时仍可浏览、匹配与随机推荐。
   - 烹饪完成后点击「我做好了」，弹出预填好的库存扣减确认卡片；精确计量条目预填扣减数值，酱料条目提供余量档位快捷下调，用户微调确认后一次性更新库存并写入消耗记录。
8. **营养目标与间歇性断食**
   - 支持配置每日目标热量千卡与碳水、蛋白质、脂肪克数。
   - 支持断食方案：无断食、16-8、18-6、自定义进食窗口起止时间。
   - 「计划」页首版聚焦今日餐次视图：展示早餐、午餐、晚餐、加餐卡片与进食窗口状态，支持手动一键跳过任意餐次，并按权重将当日剩余热量与营养预算自动重分配至未跳过餐次。
   - 本地通知支持进食窗口开启与结束提醒。
9. **设置、模型配置与基础快捷指令**
   - 支持配置 OpenAI 兼容 Base URL、API Key，并区分「文本推理模型」与「视觉识别模型」两个槽位，默认可复用同一多模态模型。
   - API Key 仅存 iOS Keychain，严禁写入 UserDefaults、SwiftData、日志或代码仓库。
   - 提供连接测试按钮，返回耗时与状态码。
   - 通过 `AppIntents` 暴露基础本机能力：查询临期食材、查询某温区库存、触发快速入库、触发「今天吃什么」推荐。

### 第二阶段 完整食谱与周计划 — 暂停或未实施

- 完整个人食谱库管理、分类标签与手动编辑。
- 食谱导入拆解：支持粘贴图文文案、截图识别、iOS 系统 Share Extension 分享扩展，统一解析为量化克重、热量、厨具与计时步骤的标准结构。
- 本地视频导入：从系统相册选取烹饪视频，抽帧并调用端侧语音识别或字幕文本转写后交给多模态模型拆解。
- 每周饮食计划排期视图，关联每日断食窗口与餐次跳过状态。
- 自动采购清单：汇总周计划所需食材，扣除当前有效库存与临期损耗风险，生成按品类分组的采购清单，勾选已购后支持一键转入库存。
- 热量与库存周报：统计本周摄入热量、三大营养素达标率、食材消耗率、过期浪费金额与频次。
- 拿手菜分享海报：使用 SwiftUI `ImageRenderer` 本地渲染高分辨率卡片图，包含成品图、热量、耗时与关键食材。
- AI 按需生成统一风格菜式封面，通过 OpenAI 兼容生图接口手动触发，结果缓存本地。

### 第三阶段 后端开放与生态扩展 — 暂停或未实施

- 独立轻量 Docker 后端服务，可部署于 N1、iStoreOS、NAS 或云端 VPS，电脑关机后仍可独立运行。
- 后端对外提供标准 REST API 与 MCP 服务，支持个人 Agent 远程查询库存、录入采购、获取临期预警与写入餐食计划。
- 跨 Apple ID 家庭共享冰箱库存与成员权限。
- Apple HealthKit 膳食营养数据写入与读取。
- 灵动岛与锁屏 Live Activities 断食倒计时及烹饪步骤计时器。
- App Store 公开上架改造：官方服务端 AI 代理网关、用户账号鉴权、请求配额与隐私合规声明。

### 明确非目标 — 禁止实施

- 不开发小红书、抖音、B站等受保护平台的直连爬虫或视频下载器。
- 不绕过任何登录墙、反爬限制或验证码。
- 不强制用户对所有调味品与酱料按克精确称量。
- 不做拟物化开门动画与像素级自由拖拽隔板画布。
- 首版不引入跨 Apple ID 的 CloudKit 共享数据库。

## 核心数据模型

### SwiftData 与 CloudKit 兼容性铁律

开启单 Apple ID iCloud CloudKit 私有数据库同步时，所有 `@Model` 实体必须遵守以下约束：

- 禁止使用 `@Attribute(.unique)` 唯一索引约束，唯一性改由 Repository 层写入前校验。
- 所有非可选存储属性必须提供默认值，或声明为 Optional。
- 所有模型间 `@Relationship` 关联必须声明为 Optional，并显式声明反向关系 `inverse`。
- 大体积二进制图片不直接存入 SwiftData 字段，改存应用沙盒 `Application Support/Media/` 目录并记录相对文件名，或在次版按需启用外部存储同步。

### 实体定义清单

#### 1. `StorageZone` 冰箱温区
| 字段名 | 类型 | 说明 |
| --- | --- | --- |
| `id` | `UUID` | 主键标识 |
| `name` | `String` | 显示名称，如「冷藏上层」「零度保鲜」 |
| `zoneTypeRaw` | `String` | 枚举原始值：`chilled` / `softFreeze` / `frozen` / `pantry` |
| `temperatureLabel` | `String` | 温度标注文本，如 `0-4°C` / `-18°C` / `常温` |
| `sortOrder` | `Int` | 垂直排列顺序 |
| `columnSpan` | `Int` | 网格列跨度，`1` 表示半宽格，`2` 表示通栏格 |
| `heightWeight` | `Double` | 格块视觉高度权重，支持 `1.0` / `1.4` / `1.8` 三档 |
| `iconName` | `String` | SF Symbols 图标名 |
| `isArchived` | `Bool` | 软删除标记 |
| `items` | `[InventoryItem]?` | 反向关联至 `InventoryItem.zone` |

#### 2. `InventoryItem` 库存条目
| 字段名 | 类型 | 说明 |
| --- | --- | --- |
| `id` | `UUID` | 主键标识 |
| `name` | `String` | 食材、酱料或速食名称 |
| `brand` | `String?` | 品牌名 |
| `itemKindRaw` | `String` | `fresh` 生鲜 / `condiment` 酱料调味 / `instantMeal` 速食简餐 |
| `categoryTag` | `String` | 细分类目，用于匹配保质期规则表，如 `leafyGreen` / `poultry` / `egg` / `soySauce` |
| `zone` | `StorageZone?` | 所属温区 |
| `measureModeRaw` | `String` | `exact` 精确计量 / `fuzzyLevel` 四档余量 / `percentage` 百分比 |
| `quantity` | `Double` | 精确数量，默认 `1.0` |
| `unitRaw` | `String` | `g` / `kg` / `ml` / `l` / `piece` / `pack` / `bottle` / `serving` |
| `fuzzyLevelRaw` | `String` | `full` 充足 / `half` 余半 / `low` 见底 / `empty` 用尽 |
| `remainingPercent` | `Int` | 余量百分比，范围 `0...100` |
| `isOpened` | `Bool` | 是否已开封 |
| `openedAt` | `Date?` | 开封时间 |
| `addedAt` | `Date` | 入库时间 |
| `suggestedExpiryAt` | `Date?` | 系统或 AI 计算的建议过期日 |
| `expiryAt` | `Date?` | 最终生效过期日 |
| `expirySourceRaw` | `String` | `ruleTable` / `aiEstimate` / `packageLabel` / `manual` |
| `nutritionBasisRaw` | `String` | `per100g` / `per100ml` / `perServing` / `perPiece` |
| `gramsPerUnit` | `Double?` | 件数或份数折算克重，用于统一汇总热量 |
| `kcal` | `Double` | 基准热量千卡 |
| `proteinG` | `Double` | 基准蛋白质克数 |
| `carbsG` | `Double` | 基准碳水化合物克数 |
| `fatG` | `Double` | 基准脂肪克数 |
| `unitPrice` | `Double?` | 购入单价 |
| `totalPrice` | `Double?` | 购入总价 |
| `currencyCode` | `String` | 默认 `CNY` |
| `barcode` | `String?` | 关联商品条码 |
| `coverFileName` | `String?` | 本地封面相对路径 |
| `coverStyleRaw` | `String` | `symbol` / `circlePhoto` / `cutoutCircle` / `cutoutBowl` / `aiDish` |
| `bowlTemplateId` | `String?` | 可选碗缘模板编号 |
| `statusRaw` | `String` | `active` / `consumed` / `discarded` |
| `notes` | `String` | 备注 |
| `updatedAt` | `Date` | 最近修改时间，供后续后端同步比对 |

#### 3. `BarcodeCatalogEntry` 本地条码缓存
| 字段名 | 类型 | 说明 |
| --- | --- | --- |
| `id` | `UUID` | 主键标识 |
| `barcode` | `String` | 条形码字符串 |
| `name` | `String` | 商品名称 |
| `brand` | `String?` | 品牌 |
| `itemKindRaw` | `String` | 默认大类 |
| `categoryTag` | `String` | 默认细分类目 |
| `defaultQuantity` | `Double` | 标称净含量 |
| `defaultUnitRaw` | `String` | 默认单位 |
| `defaultShelfLifeDays` | `Int?` | 默认未开封保质天数 |
| `openedShelfLifeDays` | `Int?` | 默认开封后保质天数 |
| `nutritionBasisRaw` | `String` | 营养基准 |
| `kcal` | `Double` | 热量千卡 |
| `proteinG` | `Double` | 蛋白质克数 |
| `carbsG` | `Double` | 碳水克数 |
| `fatG` | `Double` | 脂肪克数 |
| `lastKnownPrice` | `Double?` | 最近一次记录价格 |
| `sourceRaw` | `String` | `localHistory` / `openFoodFacts` / `aiNutritionOCR` / `manual` |
| `updatedAt` | `Date` | 更新时间 |

#### 4. `CookwareItem` 家庭厨具
| 字段名 | 类型 | 说明 |
| --- | --- | --- |
| `id` | `UUID` | 主键标识 |
| `code` | `String` | 预设代码如 `rice_cooker` / `steamer`，自定义为空字符串 |
| `name` | `String` | 厨具名称 |
| `categoryRaw` | `String` | `electric` / `stovetop` / `bake` / `prep` / `noCook` |
| `iconName` | `String` | SF Symbols 图标名 |
| `isOwned` | `Bool` | 是否已拥有 |
| `isBuiltIn` | `Bool` | 是否系统预设 |

#### 5. `Recipe` 食谱
| 字段名 | 类型 | 说明 |
| --- | --- | --- |
| `id` | `UUID` | 主键标识 |
| `title` | `String` | 菜品名称 |
| `summary` | `String` | 简短亮点描述 |
| `sourceRaw` | `String` | `seed` / `aiGenerated` / `importedText` / `importedImage` / `importedVideo` / `manual` |
| `baseServings` | `Int` | 基准用餐人数，默认 `1` |
| `prepMinutes` | `Int` | 备菜与烹饪总时长 |
| `flavorTagsJSON` | `String` | 口味标签数组 JSON |
| `goalTagsJSON` | `String` | 目标标签数组 JSON |
| `includesInstantFood` | `Bool` | 是否包含速食简餐混搭 |
| `requiredCookwareCodesJSON` | `String` | 所需厨具代码数组 JSON |
| `ingredientsJSON` | `String` | 结构化食材列表 JSON，含名称、用量、单位、是否可选、是否非量化调料、参考单克热量 |
| `stepsJSON` | `String` | 结构化步骤列表 JSON，含序号、正文、可选计时秒数 |
| `perServingKcal` | `Double` | 单份热量千卡 |
| `perServingProteinG` | `Double` | 单份蛋白质克数 |
| `perServingCarbsG` | `Double` | 单份碳水克数 |
| `perServingFatG` | `Double` | 单份脂肪克数 |
| `coverFileName` | `String?` | 本地封面路径 |
| `isFavorite` | `Bool` | 是否收藏 |
| `cookedCount` | `Int` | 累计制作次数 |
| `createdAt` | `Date` | 创建时间 |
| `updatedAt` | `Date` | 更新时间 |

#### 6. `MealPlanEntry` 餐次记录与计划
| 字段名 | 类型 | 说明 |
| --- | --- | --- |
| `id` | `UUID` | 主键标识 |
| `dateKey` | `String` | 格式 `yyyy-MM-dd`，规避时区跨日偏移 |
| `slotRaw` | `String` | `breakfast` / `lunch` / `dinner` / `snack` |
| `isSkipped` | `Bool` | 是否手动跳过 |
| `recipeId` | `UUID?` | 关联食谱 ID |
| `customTitle` | `String?` | 临时餐食名称 |
| `servings` | `Double` | 实际食用份数 |
| `kcal` | `Double` | 实际摄入热量千卡 |
| `proteinG` | `Double` | 实际蛋白质克数 |
| `carbsG` | `Double` | 实际碳水克数 |
| `fatG` | `Double` | 实际脂肪克数 |
| `isCompleted` | `Bool` | 是否已食用并完成记录 |
| `inventoryDeducted` | `Bool` | 是否已执行库存扣减 |

#### 7. `UserProfileSettings` 用户偏好配置
| 字段名 | 类型 | 说明 |
| --- | --- | --- |
| `id` | `UUID` | 单例标识 |
| `defaultServings` | `Int` | 默认用餐人数，默认 `1` |
| `defaultGoalRaw` | `String` | `fatLoss` / `balanced` / `indulgent` |
| `dailyKcalTarget` | `Double` | 每日目标热量，默认 `1600` |
| `dailyProteinTargetG` | `Double` | 每日目标蛋白质克数 |
| `dailyCarbsTargetG` | `Double` | 每日目标碳水克数 |
| `dailyFatTargetG` | `Double` | 每日目标脂肪克数 |
| `fastingModeRaw` | `String` | `none` / `16:8` / `18:6` / `custom` |
| `eatingWindowStartMinute` | `Int` | 进食窗口开始分钟数，如 `720` 代表 12:00 |
| `eatingWindowEndMinute` | `Int` | 进食窗口结束分钟数，如 `1200` 代表 20:00 |
| `defaultLaunchTabRaw` | `String` | `fridge` / `recommend` |
| `expiryLeadDaysJSON` | `String` | 默认 `[3, 1, 0]` |
| `reminderHour` | `Int` | 每日提醒小时，默认 `9` |
| `reminderMinute` | `Int` | 每日提醒分钟，默认 `0` |

#### 8. `InventoryActivityLog` 变动与消费日志
| 字段名 | 类型 | 说明 |
| --- | --- | --- |
| `id` | `UUID` | 主键标识 |
| `itemId` | `UUID?` | 关联库存条目 |
| `itemNameSnapshot` | `String` | 条目名称快照 |
| `actionRaw` | `String` | `added` / `deducted` / `consumedAll` / `discardedExpired` / `adjusted` |
| `deltaQuantity` | `Double?` | 数量变化 |
| `unitRaw` | `String?` | 单位 |
| `priceSnapshot` | `Double?` | 关联金额，供次版周报统计花费与浪费 |
| `createdAt` | `Date` | 记录时间 |

## Repository 抽象层约定

视图层与 ViewModel 禁止直接散落硬编码 SwiftData 写入逻辑，统一通过协议访问：

- `InventoryRepositoryProtocol`：温区与库存增删改查、温区移动、确认扣减事务、临期筛选、全局搜索。
- `BarcodeRepositoryProtocol`：本地缓存读写、Open Food Facts 远端查询。
- `CookwareRepositoryProtocol`：预设初始化、拥有状态切换、自定义厨具管理。
- `RecipeRepositoryProtocol`：种子库加载、收藏管理、按条件检索。
- `MealPlanRepositoryProtocol`：按 `dateKey` 读取当日或当周餐次、跳过餐次切换、热量预算重分配。
- `AIServiceProtocol`：保质期估算、食材与营养表视觉识别、小票批量解析、食谱推荐生成、连接测试。

首版注入 `SwiftData*Repository` 实现；第三阶段接入自托管 Docker 或云端后端时，新增 `RemoteSynced*Repository` 而不改动视图层。

## 关键业务算法与规则

### 1. 临期状态分级
- `expired`：剩余天数 `< 0`，珊瑚红警示。
- `urgent`：剩余天数 `0...1`，珊瑚红高亮。
- `soon`：剩余天数 `2...3`，琥珀黄提醒。
- `fresh`：剩余天数 `> 3`，中性或鼠尾草绿正常态。
- `unknown`：未设置过期日，灰色中性态。

### 2. 跳过餐次热量预算重分配
默认三餐权重：早餐 `0.25`、午餐 `0.40`、晚餐 `0.35`；启用加餐时先扣除加餐已记录或固定占比 `0.10`。当用户开启 16-8、18-6 断食或手动跳过任意餐次时，设未跳过餐次集合为 $S$，剩余待分配预算为 $B_{\text{rem}}$，每个未跳过且未完成餐次 $i \in S$ 的目标预算为：

$$B_i = B_{\text{rem}} \times \frac{w_i}{\sum_{j \in S} w_j}$$

蛋白质、碳水与脂肪按相同比例同步重分配。当全部餐次均被跳过时，预算显示为待安排并提示用户手动开启至少一个餐次。

### 3. 库存食谱匹配度评分
针对每道候选食谱，排除非量化基础调料后，主料匹配率 $M$ 为在库可用主料数除以必需主料总数；若命中临期或紧急消耗条目，每命中一项追加权重加分 $U$；若缺失所需厨具，在默认硬过滤模式下直接剔除。排序分值：

$$\text{Score} = 0.7 \times M + 0.3 \times \min(1, U)$$

### 4. 扫码入库降级链路
1. VisionKit 扫描条形码。
2. 优先检索 `BarcodeCatalogEntry` 本地缓存，命中即直接预填。
3. 未命中则请求 Open Food Facts 接口，超时阈值 `5s`，命中后预填并允许用户修订保存。
4. 仍未命中或网络不可用时，直接展示「拍摄包装与营养成分表」按钮；视觉模型解析完成后写入 `BarcodeCatalogEntry` 供复购复用。

## AI 接口契约与成本控制

- 协议格式：OpenAI `POST /v1/chat/completions` 兼容格式，强制请求结构化 JSON 输出并在客户端进行严格 `Decodable` 校验与 Markdown 代码块剥离容错。
- 图像压缩：上传至视觉模型前在端侧缩放长边至 `1280px` 以内并以 JPEG 质量 `0.75` 编码，降低流量与 Token 消耗。
- 模型槽位：
  - `textModel`：用于食谱推荐、保质期估算、后续文案拆解。
  - `visionModel`：用于纯食材拍照、包装营养表 OCR、小票与订单截图批量识别。
- 失败降级：
  - 请求超时默认 `30s`，不自动无限重试，仅允许用户手动重试。
  - 未配置 API Key 或断网时，库存录入自动走手动与本地规则表，推荐页自动切换为本地种子食谱库匹配与随机推荐。
- 核心输出 Schema 约定：
  - `VisionItemRecognitionResponse`：返回 `items[]`，每项含 `name`、`itemKind`、`categoryTag`、`quantity`、`unit`、`nutritionBasis`、`kcal`、`proteinG`、`carbsG`、`fatG`、`suggestedZoneType`、`suggestedShelfLifeDays`、`confidence`。
  - `ReceiptParseResponse`：返回 `merchant`、`purchasedAt`、`currencyCode`、`items[]` 含 `name`、`quantity`、`unit`、`totalPrice`、`itemKind`、`categoryTag`。
  - `RecipeRecommendationResponse`：返回 `recipes[]`，数量固定 `3` 道，每道含完整 `Recipe` 字段、`matchedInventoryNames[]`、`missingIngredients[]`、`matchReason`。

## 核对状态说明

- **当前生效增量**：相对初版第一阶段规划，以下能力已落地并通过 GitHub Actions `macos-26` 第 10 次构建 `f86f766` 单元测试与未签名归档打包：
  - 底部第二标签更名为「菜谱」，保留 `AppTab.recommend` 原始键值兼容。
  - 个人菜谱库自定义名称、双列文件夹分类、批量移入、离线 `LocalRecipeTextParser` 与 `AI 智能转化`、`AI 一键优化 SOP`、单条热量编辑、三层灵活食材匹配。
  - `ShelfLifeRules.json` 扩充至 `189` 条与 `18` 类 `FoodCategoryGroup`。
  - 五层多源条码查询链与端侧免费 Vision 营养成分表 OCR。
  - 自定义耗材周期倒计时模块与独立本地通知调度。
  - `鸡面家的饭` 浅深双色 1024×1024 应用图标与 7 套自适应主题色即时切换。
  - AI 默认超时调整为 `60s`，支持 `max_tokens: 4096`、`<think>` 剥离、尾随逗号剔除、截断数组抢救与宽松数值解码。
  - 全应用 7 处 iOS 26 `.confirmationDialog` 均下沉锚定至触发按钮。
- **已确认**：全部 14 项产品与架构决策、SwiftData 与 CloudKit 模型约束、Apple HIG Liquid Glass 与同心圆角官方规范、`macos-26` Runner 下 Xcode 26 与 `iPhone 17 Pro / iOS 26.5` 模拟器 21 项单元测试全部通过。
- **历史试错**：`f33e1ea`、`c6bec90`、`26fbb9c`、`35e1d2e` 四次构建报错及修复过程已归档至 [CHANGELOG.md](../CHANGELOG.md)。
- **待实机核对**：macOS 本地签名构建流程、第 10 次构建 `f86f766` 真机弹窗锚点随动、浅深双色图标、7 套主题色切换、`ds4.1flash` 下 `AI 推荐` 稳定性与耗材倒计时实测效果。
