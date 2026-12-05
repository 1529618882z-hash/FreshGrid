<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./FreshGrid/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-Dark.png">
  <source media="(prefers-color-scheme: light)" srcset="./FreshGrid/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-Light.png">
  <img alt="鸡面家的饭 App Icon" src="./FreshGrid/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-Light.png" width="112" height="112" style="border-radius: 26px;">
</picture>

# 鸡面家的饭 · FreshGrid

面向 iOS 26 及以上系统打造的原生 SwiftUI 家庭冰箱库存、标准 SOP 菜谱库、耗材周期倒计时、营养断食与自带密钥 AI 备餐应用。

**简体中文** · [English](./README.en.md)

[![iOS Build and Unsigned IPA](https://github.com/1529618882z-hash/FreshGrid/actions/workflows/ios-build.yml/badge.svg)](https://github.com/1529618882z-hash/FreshGrid/actions/workflows/ios-build.yml)
![Platform](https://img.shields.io/badge/iOS-26.0%2B-5F7A61?style=flat)
![Swift](https://img.shields.io/badge/Swift-6.0%20Strict-5F7A61?style=flat)
![UI](https://img.shields.io/badge/SwiftUI-Liquid%20Glass-5F7A61?style=flat)
![Storage](https://img.shields.io/badge/Storage-SwiftData%20%2B%20Keychain-4E6E81?style=flat)
![Tests](https://img.shields.io/badge/Unit%20Tests-21%20Passing-4F8A5B?style=flat)

[功能总览](#功能总览) · [架构设计](#架构设计) · [标准 SOP 模板](#标准-sop-模板) · [构建与侧载](#构建与侧载) · [更新日志](./CHANGELOG.md) · [文档索引](./docs/README.md)

</div>

---

## 项目概览

- **应用显示名称**：`鸡面家的饭`（Xcode 工程与 Target 名称保留 `FreshGrid`，Bundle ID 为 `com.freshgrid.app`）
- **当前生效基线**：第一阶段 MVP 闭环及提前落地的菜谱库、SOP 解析、文件夹管理、耗材倒计时与多主题色能力
- **最新通过构建**：[Run #10 · `f86f766`](https://github.com/1529618882z-hash/FreshGrid/actions/runs/47452953786)（`macos-26` Runner，`iPhone 17 Pro / iOS 26.5` 模拟器测试通过，产物 `4.62 MB`）
- **数据规模**：`58` 个应用 Swift 源文件、`1` 个测试文件共 `21` 项 Swift Testing 用例、`189` 条内置保质期与热量规则、`18` 类细分食材大类、`24` 道种子食谱、`12` 项预设厨具、`10` 项耗材模板、`7` 套自适应主题色

## 功能总览

| 模块 | 当前生效能力 |
| --- | --- |
| 导航与外观 | 四主标签「冰箱」「菜谱」「计划」「厨房」加独立悬浮搜索 `Tab(role: .search)`，支持 `.tabBarMinimizeBehavior(.onScrollDown)`、默认首页切换、浅深双色应用图标与 **7 套低饱和自适应主题色**实时切换 |
| 冰箱网格与温区 | 预置冷藏 `4-8°C`、半冷藏 `0-4°C`、急冻 `-18°C`、常温橱柜四类温区；支持自定义增删、跨列与高度权重、拖拽排序、删除迁移、半宽双行自适应标题及网格/过期列表切换 |
| 混合计量与保质期 | 生鲜与速食采用精确计量，酱料支持四档余量「充足/余半/见底/用尽」或百分比；内置 **189 条**保质期与热量规则及 **18 类**食材分类，退格修改名称时自动刷新营养数据，支持 `AI 查热量` 与本地临期通知 |
| 多源扫码与 OCR | 五层降级链路：本地 `BarcodeCatalogEntry` 缓存 → MXNZP 69 码接口 → 自定义 HTTP `{barcode}` 模板 → Open Food Facts 中国/全球库 → UPCitemdb；内置端侧免费 Vision `VNRecognizeTextRequest` 营养成分表 OCR，自动将千焦换算为千卡 |
| AI 视觉与小票入库 | 支持拍摄食材、营养成分表与购物小票/买菜订单截图批量入库与价格记录；上传前端侧压缩长边至 `1280px` JPEG |
| 端侧食材封面 | 基于 `VNGenerateForegroundInstanceMaskRequest` 提取主体前景，支持 4 套自适应浅深色的碗盘边缘模板，搭配 `NSCache` 与 `preparingForDisplay()` 内存预解码缓存 |
| 文件夹式菜谱库 | 支持自定义菜谱库名称、双列文件夹视图、新建/重命名/删除文件夹、批量勾选移入菜谱、单行对齐操作栏、卡片 `•••` 菜单及长按操作，删除确认气泡就近锚定于当前卡片 |
| 标准 SOP 解析与 AI 优化 | 支持离线规则秒转与 `AI 智能转化`；合并「4根，约12g」并取「150—180g」中值；AI 区分主料、配菜辅料、肉类腌料、酱汁料汁、炒制调料、炒制用油与出锅点缀，自动分配步骤阶段并支持逐条编辑或 AI 估算热量；内置三层灵活食材匹配如「去皮去骨鸡腿肉 → 鸡腿」 |
| 耗材周期倒计时 | 位于 `厨房 > 耗材倒计时`，内置 10 项常见家庭耗材模板，支持自定义周期天数、图标与型号备注、剩余进度条、一键 `已更换` 重置与撤销、更换次数记录及独立本地通知，到期前在 `冰箱` 页顶部显示提醒胶囊 |
| 营养预算与断食 | 每日热量与三大营养素目标，支持 16-8、18-6 与自定义进食窗口；手动跳过早中晚餐自动重分配剩余预算，支持开食/封口本地提醒 |
| BYOK AI 与快捷指令 | OpenAI 兼容协议 `POST /v1/chat/completions`，区分文本与视觉双模型槽位，支持局域网自建网关，API Key 仅存 iOS Keychain；内建 `<think>` 标签清理、尾随逗号剔除、截断数组抢救与宽松数值解码；注册 4 项 `AppIntent` 供 Siri 与快捷指令调用 |

## 主题色系

在「厨房 > 外观主题色」内点击色块即时切换全应用强调色，自动适配浅色与深色模式：

| 主题名 | 代码 | 浅色 Hex | 深色 Hex |
| --- | --- | --- | --- |
| 鼠尾草绿（默认） | `sage` | `#5F7A61` | `#84A586` |
| 雾岚青蓝 | `celadonBlue` | `#4E6E81` | `#7CA0B5` |
| 暖陶赤褐 | `terracotta` | `#A6634B` | `#C8846B` |
| 燕麦焦糖 | `oatCamel` | `#8C6F4C` | `#B89972` |
| 烟紫藤灰 | `mistPlum` | `#6F5F7D` | `#9786A8` |
| 豆沙蔷薇 | `roseClay` | `#9C6268` | `#BE848A` |
| 静谧石墨 | `graphite` | `#3E4340` | `#6A736E` |

## 架构设计

```mermaid
flowchart LR
    UI["SwiftUI Views\n冰箱 / 菜谱 / 计划 / 厨房 / 搜索"] --> Container["AppContainer\n@Observable 依赖与内存缓存"]
    Intents["AppIntents\nSiri 与快捷指令"] --> Container
    Container --> Repo["Repository Protocols\n仓储抽象层"]
    Container --> Logic["Domain Logic\nMatcher / SOP Parser / JSON Cleaner"]
    Container --> Services["Services\nAIService / Barcode / Vision OCR / Notifications"]
    Repo --> SD["SwiftData\nCloudKit 自动同步或本地回退"]
    Container --> Files["Local Stores\nMediaFileStore / Consumables / Folders"]
    Services --> Keychain["iOS Keychain\nAPI Key 隔离存储"]
```

- **性能关键设计**：`AppContainer` 缓存 Keychain AI 配置与条码配置避免主线程 IPC；`MediaFileStore` 使用 `NSCache` 缓存预解码图片；`RecipeMatcher` 采用无正则字符扫描、`UInt64` 位掩码与 `PreparedInventory` 预归一化；列表页采用扁平 `LazyVStack`、`dataRevision` 变更跳过与 120–150ms 搜索防抖。
- **SwiftData 兼容约束**：无 `@Attribute(.unique)`，全部非可选持久化字段具备默认值以支持轻量迁移，所有 `@Relationship` 均为可选并声明 `inverse`。免费自签缺少 CloudKit 权限时自动回退至本地存储。

## 标准 SOP 模板

<details>
<summary>点击展开或复制标准菜谱 SOP 模板</summary>

```text
[菜品名称] SOP

份量：1份

主料：
[食材名称][重量]g
[食材名称][重量]g
炒制用油[X]g

腌料：
[调料名称][重量]g
[调料名称][重量]g

炒制调料：
[调料名称][重量]g
[调料名称][重量]g

预处理：
1. [食材切制方式、大小及厚度]。
2. [腌制顺序及操作方式]。
3. [腌制时间]。
4. [辅料处理方式]。
5. [调味汁预先混合方式]。

炒制：
1. [锅具预热、火力及用油量]。
2. [食材下锅顺序、火力及炒制时间]。
3. [辅料加入时机]。
4. [调味料加入时机及炒制方式]。
5. [出锅条件]。

成品标准：
- 色泽：
- 口感：
- 味道：
- 状态：

热量及营养：
总热量：约[X]kcal
蛋白质：约[X]g
脂肪：约[X]g
碳水化合物：约[X]g
```

</details>

## 构建与侧载

### 方式一：Windows 通过 GitHub Actions 云端打包（当前生效）

1. 推送代码到 `main` 分支，或在 `Actions > iOS Build and Unsigned IPA > Run workflow` 手动触发，模式支持 `both`、`ipa-only` 与 `test-only`。
2. 工作流 [ios-build.yml](./.github/workflows/ios-build.yml) 会在 `macos-26` Runner 上运行 `xcodegen generate`、执行模拟器单元测试并打包未签名 `FreshGrid-unsigned.ipa`。
3. 免费 Apple ID 自签时保持 `keep_cloudkit_entitlements` 为关闭状态；付费开发者账号如需启用 CloudKit 同步再勾选开启。
4. 在成功构建记录底部的 `Artifacts` 下载 `FreshGrid-unsigned-ipa` 并解压出 `FreshGrid-unsigned.ipa`。
5. 在 Windows 打开 Sideloadly、AltStore 或 SideStore，保持相同 Apple ID 与 `com.freshgrid.app` 进行安装或覆盖更新。
6. 首次安装需在 iPhone 开启「设置 > 隐私与安全性 > 开发者模式」，并在「设置 > 通用 > VPN 与设备管理」中信任证书。免费账号签名有效期为 7 天，到期后保留相同 Bundle ID 覆盖重签即可。

### 方式二：macOS 本地 Xcode 构建（待实机核对）

在安装 Xcode 26 或 Xcode 27 的 macOS 终端执行：

```bash
brew install xcodegen
xcodegen generate --spec project.yml
open FreshGrid.xcodeproj
```

命令行运行单元测试：

```bash
xcodebuild test \
  -project FreshGrid.xcodeproj \
  -scheme FreshGrid \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=latest' \
  CODE_SIGNING_ALLOWED=NO
```

## 目录结构

```text
.
├── .github/workflows/
│   └── ios-build.yml           # macOS 26 自动化测试与未签名 IPA 打包
├── docs/                       # 规格说明、设计规范与开发 Prompt
├── FreshGrid/
│   ├── App/                    # 入口、RootTabView、AppContainer 与容器工厂
│   ├── Data/
│   │   ├── Security/           # Keychain 密钥读写封装
│   │   ├── Storage/            # 图片 NSCache 缓存与菜谱文件夹持久化
│   │   └── SwiftData/          # Repository 实现与种子数据引导
│   ├── DesignSystem/           # 主题色系统、同心圆角、封面渲染与通用组件
│   ├── Domain/
│   │   ├── Logic/              # 保质期、营养预算、灵活匹配、SOP 解析、JSON 清洗
│   │   ├── Models/             # SwiftData @Model、值类型与耗材倒计时模型
│   │   └── Repositories/       # 仓储与服务协议
│   ├── Features/
│   │   ├── Fridge/             # 冰箱网格、录入、详情、扫码、视觉导入、温区编辑
│   │   ├── Kitchen/            # 设置、厨具档案、耗材倒计时、AI 与条码源配置
│   │   ├── Plan/               # 每日餐次预算与断食窗口
│   │   ├── Recommend/          # 文件夹菜谱库、详情、编辑器、导入、扣减确认
│   │   └── Search/             # 防抖全局检索
│   ├── Intents/                # Siri 与快捷指令 AppIntents
│   ├── Resources/              # Info.plist、双色 AppIcon、189 条规则与 24 道种子菜谱
│   └── Services/               # OpenAI 兼容 AI 服务、多源条码、OCR、抠图与通知
├── FreshGridTests/             # 21 项 Swift Testing 单元测试
├── project.yml                 # XcodeGen 工程声明
├── README.md                   # 简体中文主页
├── README.en.md                # English README
├── CHANGELOG.md                # 简体中文更新日志
├── CHANGELOG.en.md             # English Changelog
├── CONTRIBUTING.md             # 双语开发与提交规范
└── SECURITY.md                 # 双语隐私与安全说明
```

## 路线图与状态

| 状态 | 范围内容 |
| --- | --- |
| 当前生效 | 冰箱可调网格、混合计量、189 条保质期与热量库、多源扫码与离线 OCR、端侧抠图封面、文件夹式菜谱库、SOP 离线与 AI 解析优化、逐条热量编辑、三层灵活食材匹配、自定义耗材倒计时、营养预算与断食、7 套主题色、浅深双色图标、4 项 AppIntents |
| 暂停或未实施 | 本地 JSON 一键备份导出与恢复、周计划排期与自动采购清单、全屏防息屏跟做模式与步骤计时、菜谱截图与语音口述导入、Share Extension 分享扩展、营养与损耗周报、拿手菜本地分享海报、独立 Docker 后端与 REST/MCP 接口、Home Assistant 联动、跨 Apple ID 家庭共享、HealthKit 读写、灵动岛 Live Activities |
| 禁止实施 | 小红书/抖音/B站等受保护平台直连爬虫或视频下载、绕过登录墙/反爬/验证码、强制调味品精确称重、添加 `UIDesignRequiresCompatibility` 回退旧版外观 |

## 相关文档

- [文档目录索引](./docs/README.md) · [English Docs Index](./docs/README.en.md)
- [产品规格与数据模型](./docs/01-product-spec.md)
- [iOS 液态玻璃与圆角设计规范](./docs/02-ios-design-system.md)
- [分阶段开发 Prompt](./docs/03-vibe-coding-prompts.md)
- [更新日志](./CHANGELOG.md) · [English Changelog](./CHANGELOG.en.md)
- [开发规范](./CONTRIBUTING.md) · [安全与隐私说明](./SECURITY.md)
