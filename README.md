# FreshGrid

面向 iOS 26 及以上并兼容 iOS 27 SDK 的原生 SwiftUI 食材库存、临期管理、厨具过滤、营养断食与 AI 餐食推荐应用。

- 文档与设计规范：[产品规格与数据模型](./docs/01-product-spec.md) | [iOS 液态玻璃与圆角设计规范](./docs/02-ios-design-system.md) | [分阶段终版开发 Prompt](./docs/03-vibe-coding-prompts.md)
- 当前实现阶段：第一阶段 MVP — 当前生效

## 已实现模块清单

- **导航骨架**：`TabView` 四主标签「冰箱」「推荐」「计划」「厨房」搭配独立悬浮搜索按钮 `Tab(role: .search)`，支持 `.tabBarMinimizeBehavior(.onScrollDown)` 与默认首页切换。
- **冰箱库存与温区**：预置冷藏、半冷藏零至四度、急冻、常温橱柜四类温区；支持自定义增删、宽度跨度与高度权重调整、拖拽排序、删除迁移；支持网格与过期列表切换。
- **混合计量与保质期**：区分生鲜、酱料、速食三大类；生鲜与速食精确计量，酱料默认四档余量「充足/余半/见底/用尽」或百分比；内置 55 条保质期规则，支持温区与开封变更重算提醒、AI 估算天数与本地通知。
- **多通道入库与价格**：手动录入、VisionKit 扫码入库本地缓存优先再查 Open Food Facts、未命中引导拍摄包装与营养成分表解析并自动缓存、AI 拍食材与购物小票或买菜订单截图批量入库与价格记录。
- **端侧食材封面**：调用 `VNGenerateForegroundInstanceMaskRequest` 提取前景并居中裁切，支持 4 套自适应浅深色的俯拍碗盘边缘模板，不支持或无前景时自动降级为居中圆形裁剪。
- **推荐、厨具与扣减**：内置 12 项常见厨具与 24 道一人食、电饭煲、电蒸锅及速食混搭种子食谱；「不知道吃什么」筛选弹窗支持免库存随机与 AI 实时生成 3 道食谱；食谱详情支持人数动态缩放、步骤倒计时与烹饪完成确认扣减卡片。
- **营养目标与断食**：总热量千卡搭配三大营养素，支持按体重估算、16-8 / 18-6 / 自定义进食窗口、手动跳过早中晚餐自动重分配预算与开食封口本地提醒。
- **AI 配置与快捷指令**：OpenAI 兼容接口自带 API Key 与自定义 Base URL，区分文本与视觉双模型槽位，密钥仅存 iOS Keychain；已注册 4 项 `AppIntent` 供 Siri 与快捷指令调用。

## macOS 本地构建步骤 — 待实机核对

在装有 Xcode 26 或 Xcode 27 的 macOS 设备终端运行：

```bash
brew install xcodegen
xcodegen generate
open FreshGrid.xcodeproj
```

1. 在 Xcode 中选中 `FreshGrid` Target，切换至 `Signing & Capabilities`，修改 `Team` 与 `Bundle Identifier`，并在需要 CloudKit 同步时启用对应 `iCloud` 容器；仅本地测试时 `AppModelContainerFactory` 会在 CloudKit 不可用时自动回退至本地存储。
2. 命令行运行单元测试：

```bash
xcodebuild test \
  -project FreshGrid.xcodeproj \
  -scheme FreshGrid \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=latest' \
  CODE_SIGNING_ALLOWED=NO
```

3. **Windows 端通过 GitHub Actions 云端编译与侧载**：
   - 将仓库推送至 GitHub，工作流 [ios-build.yml](./.github/workflows/ios-build.yml) 会在 `macos-26` Runner 上自动执行单元测试并导出 `FreshGrid-unsigned.ipa`。
   - 也可在仓库 `Actions > iOS Build and Unsigned IPA > Run workflow` 手动选择 `both`、`ipa-only` 或 `test-only`；免费 Apple ID 自签时保持 `keep_cloudkit_entitlements` 为关闭状态，应用会自动回退至本地 SwiftData 存储。
   - 在运行记录底部的 `Artifacts` 下载 `FreshGrid-unsigned-ipa` 并解压得到 `FreshGrid-unsigned.ipa`，使用 Windows 端 Sideloadly、AltStore 或 SideStore 连接 iPhone 自签安装。
   - iPhone 需开启「设置 > 隐私与安全性 > 开发者模式」，安装后在「设置 > 通用 > VPN 与设备管理」中信任对应证书。
   - 若编译失败，可直接复制 Actions 摘要页的 `Compiler Errors Summary` 或下载 `ios-build-logs` 排障。

## 暂停或未实施

- 第二阶段：食谱文案/截图/Share Extension 导入拆解、本地视频抽帧转写、每周计划、自动采购清单、周报、拿手菜本地分享海报、AI 按需生图封面。
- 第三阶段：自托管 Docker 轻量后端 REST 与 MCP 接口、跨 Apple ID 家庭共享冰箱、Apple HealthKit 膳食写入、灵动岛 Live Activities 断食倒计时、App Store 官方代理网关。
