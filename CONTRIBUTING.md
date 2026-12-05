# 开发与贡献规范 · Contributing

[简体中文](#简体中文) · [English](#english) · [README](./README.md) · [English README](./README.en.md)

---

## 简体中文

### 核心工程约束

- **语言与并发**：`SWIFT_VERSION = 6.0`，`SWIFT_STRICT_CONCURRENCY = complete`。新增跨并发域类型必须遵循 `Sendable`，共享可变状态使用 actor 或 `OSAllocatedUnfairLock`。
- **最低系统与外观**：面向 iOS 26.0+，严禁添加 `UIDesignRequiresCompatibility`。Liquid Glass 仅用于功能层控件，不在内容卡片上套玻璃或玻璃叠玻璃。
- **SwiftData 与 CloudKit 兼容**：
  - 严禁使用 `@Attribute(.unique)`。
  - 所有 `@Model` 的非可选存储属性必须提供默认值以保证轻量迁移。
  - 所有 `@Relationship` 必须为可选并显式声明 `inverse`。
  - 严禁在 `SortDescriptor` 中传入 `Bool` 字段。
- **SwiftUI 性能与编译约束**：
  - 避免在 `body` 内同步读取 Keychain、解码磁盘图片或编译正则表达式。
  - 将复杂 `body` 拆分为小粒度 `@ViewBuilder` 子属性，防止 Swift 类型推导超时。
  - iOS 26 `.confirmationDialog` 必须挂载在具体触发按钮或卡片菜单上，不得统一挂在外层根容器。
- **行尾与编码**：UTF-8 编码，文本文件统一使用 LF 换行，见 [.gitattributes](./.gitattributes)。
- **资源校验**：修改 `ShelfLifeRules.json` 后需确保 JSON 合法、`categoryTag` 唯一且 `foodGroup` 属于有效枚举值。

### 变更范围边界

- 提交前不得包含任何 API Key、Token、Apple ID 凭据或本地 `.env` 文件。
- 严禁实现受保护内容平台的直连爬虫、视频下载或 CAPTCHA 绕过逻辑。
- 纯文档改动（`*.md`、`docs/**`）不会触发 macOS CI 构建；代码与资源改动推送至 `main` 或发起 PR 后由 [ios-build.yml](./.github/workflows/ios-build.yml) 自动运行单元测试并打包。

---

## English

### Core Engineering Rules

- **Swift & Concurrency**: `SWIFT_VERSION = 6.0` with `SWIFT_STRICT_CONCURRENCY = complete`. Types crossing concurrency domains must conform to `Sendable`; guard shared mutable state with actors or `OSAllocatedUnfairLock`.
- **Target OS & Design**: Targets iOS 26.0+. Never add `UIDesignRequiresCompatibility`. Restrict Liquid Glass strictly to the functional control layer (no glass on content cards, no glass-on-glass).
- **SwiftData & CloudKit Compatibility**:
  - Never use `@Attribute(.unique)`.
  - Every non-optional stored `@Model` property must have a default value for lightweight migrations.
  - All `@Relationship` properties must be optional with explicit `inverse`.
  - Never pass `Bool` key paths to `SortDescriptor`.
- **SwiftUI Performance & Compile Discipline**:
  - Never perform synchronous Keychain reads, disk image decoding, or regex compilation inside `body`.
  - Keep `body` expressions split into focused `@ViewBuilder` helpers to avoid type-checker timeouts.
  - Anchor iOS 26 `.confirmationDialog` directly on the triggering button or row menu rather than root containers.
- **Encoding & Line Endings**: UTF-8 with LF line endings for all text assets (see [.gitattributes](./.gitattributes)).
- **Seed Data Checks**: After editing `ShelfLifeRules.json`, verify valid JSON, unique `categoryTag` values, and valid `foodGroup` identifiers.

### Scope Boundaries

- Never commit API keys, tokens, Apple ID credentials, or local `.env` files.
- Do not add direct scrapers, video downloaders, or CAPTCHA bypass logic for protected platforms.
- Markdown-only edits (`*.md`, `docs/**`) skip the macOS CI runner; code and asset changes pushed to `main` or PRs trigger [ios-build.yml](./.github/workflows/ios-build.yml).
