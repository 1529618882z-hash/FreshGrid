# 更新日志

**简体中文** · [English](./CHANGELOG.en.md) · [返回主页](./README.md)

记录 `鸡面家的饭 · FreshGrid` 的全部提交与 GitHub Actions `macos-26` 构建验证结果，明确区分当前生效基线与历史试错记录。

---

## 当前生效

### `f86f766` · Run #10 · 2026-12-05 · 构建通过

- 修复 iOS 26 `.confirmationDialog` 气泡锚点固定飞到屏幕顶部的问题，全应用 7 处确认弹窗全部下沉挂载至触发按钮。
- 应用显示名称 `CFBundleDisplayName` 更名为 `鸡面家的饭`，`PRODUCT_BUNDLE_IDENTIFIER` 维持 `com.freshgrid.app` 以支持无损覆盖安装。
- 新增 1024×1024 无透明通道浅色与深色双版极简应用图标。
- 在 `厨房 > 外观主题色` 新增 7 套低饱和自适应主题色，即时切换全应用强调色并持久化。
- 新增 `AppThemeColor` 持久化与注册表单元测试，总计 21 项测试通过，产物 `FreshGrid-unsigned-ipa` 为 `4.62 MB`，耗时 `5m 2s`。
- 构建链接：https://github.com/1529618882z-hash/FreshGrid/actions/runs/47452953786

### `297b14b` · Run #9 · 2026-12-05 · 构建通过

- 拆分 `RecommendView.body` 为多个轻量 `@ViewBuilder` 子属性与修饰辅助方法，解决 Swift 编译器类型推导超时。
- 新增自定义耗材倒计时模块，入口位于 `厨房 > 耗材倒计时`，内置 10 项预设模板、进度条、一键 `已更换` 与撤销、更换次数历史、本地通知及 `冰箱` 页到期提醒胶囊。
- 产物 `FreshGrid-unsigned-ipa` 为 `1.48 MB`，耗时 `7m 31s`。
- 构建链接：https://github.com/1529618882z-hash/FreshGrid/actions/runs/47449998080

### `c86cd21` · Run #7 · 2026-12-05 · 构建通过

- 扩展 `AIServiceProtocol`：`estimateFoodNutrition`、`optimizeRecipeSOP`、`estimateRecipeNutrition`，默认请求超时提升至 `60s`。
- 菜谱编辑页新增 `AI 一键优化分组、阶段与热量`、逐条可编辑 `kcal` 输入框、`AI 估算每项食材与单份营养`、`按明细求和`、自定义分组/阶段弹窗，并将 `调味`/`可选` 开关替换为 `基础调料`/`可省略` 紧凑标签与说明。
- 列表循环改为 `ForEach($ingredients)` 与 `ForEach($steps)` 并按 `UUID` 定位弹窗，避免左滑删除下标越界。
- 菜谱详情页顶栏新增 `AI 优化 SOP`，库存录入页新增 `AI 查热量`，菜谱快捷栏新增 `AI 推荐`。
- 离线解析新增通用步骤阶段推断 `inferStepPhase`；`ShelfLifeRules.json` 扩充至 `189` 条，补充干拉条子面、小苏打食用碱、花椒水葱姜水。
- 产物 `FreshGrid-unsigned-ipa` 为 `1.25 MB`，耗时 `6m 49s`。
- 构建链接：https://github.com/1529618882z-hash/FreshGrid/actions/runs/47439509428

### `372f5f1` · Run #6 · 2026-12-05 · 构建通过

- 深度适配标准 SOP 模板：合并 `小米辣4根，约12g`、区间取中值 `熟米饭150—180g`、过滤备忘录日期与孤立噪点、保留成品标准四维度与双向 `formatAsSOP` 导出。
- `RecipeMatcher` 升级为三层灵活食材匹配，支持去皮去骨前缀剥离、替代品分组与 `可替代` 状态标识。
- `ShelfLifeRules.json` 增至 `186` 条，补充鱼露、打抛叶罗勒、美人椒。
- 构建链接：https://github.com/1529618882z-hash/FreshGrid/actions/runs/47435432119

### `6b7370d` · Run #5 · 2026-12-05 · 构建通过

- 修复半宽温区卡片双行标题截断。
- 底部第二标签更名为 `菜谱`，新增离线 `LocalRecipeTextParser`、`RecipeImportSheet`、`RecipeEditorSheet`。
- `ShelfLifeRules.json` 扩充至 `183` 条与 `18` 类 `FoodCategoryGroup`，修复录入页退格后营养数据不刷新与新建时误弹重算保质期提示。
- 新增多源条码查询链与端侧 Vision `OfflineNutritionOCRService`。

### `5de833b` · Run #4 · 2026-12-05 · 构建通过

- 首个通过云端编译、模拟器测试并成功侧载到真机的 MVP 基线版本。

---

## 历史试错

| 提交 | 构建 | 失败原因 | 解决方式 |
| --- | --- | --- | --- |
| `35e1d2e` | Run #8 | `RecommendView.swift` 单一 `body` 表达式过长触发 Swift 编译器类型推导超时 | 在 `297b14b` 中拆分 `rootCanvas`、`mainScrollContent`、`attachSheets`、`attachDialogs`、`attachLifecycle` |
| `26fbb9c` | Run #3 | `ConcentricRectangle` 遵循 `Shape` 而非 `InsettableShape`，无 `strokeBorder` 方法 | 在 `5de833b` 中改为 `overlay { shape.stroke(...) }.clipShape(shape)` |
| `c6bec90` | Run #2 | `Edge.Corner.Style.concentric(minimum:)` 接收 `Edge.Corner.Style?` 而非 `CGFloat` | 在 `26fbb9c` 中改为 `.concentric(minimum: .fixed(minimumRadius))` |
| `f33e1ea` | Run #1 | `SortDescriptor(\.isFavorite)` 因 `Bool` 不遵循 `Comparable` 编译失败 | 在 `c6bec90` 中改为按 `createdAt` 查询后在内存中置顶收藏 |
