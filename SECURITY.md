# 安全与隐私说明 · Security & Privacy

[简体中文](#简体中文) · [English](#english) · [README](./README.md) · [English README](./README.en.md)

---

## 简体中文

- **本地优先存储**：库存、菜谱、餐次计划、耗材倒计时与封面图片默认存储在设备本地沙盒；仅在付费 Apple Developer 签名且启用 CloudKit 权限时通过用户个人 Apple ID 私有 iCloud 数据库同步。
- **密钥隔离**：用户自行配置的 OpenAI 兼容 API Key 与条码第三方密钥仅通过 [KeychainHelper.swift](./FreshGrid/Data/Security/KeychainHelper.swift) 写入 iOS Keychain，不写入 `UserDefaults`、SwiftData、崩溃日志或代码仓库。
- **网络外发边界**：
  - 未配置 AI Key 时不向任何大模型接口发起请求。
  - `Info.plist` 开启 `NSAllowsLocalNetworking` 仅用于连接用户局域网自建网关。
  - 条码查询按用户配置顺序访问所选数据源，端侧 Vision 营养成分表 OCR 与前景抠图完全离线运行。
- **问题反馈**：提交 Issue 或日志截图前请遮盖 API Key、Base URL 私有路径、MXNZP 密钥与个人 Apple ID。

---

## English

- **Local-First Storage**: Inventory, recipes, meal plans, consumable countdowns, and cover photos live inside the local app sandbox. iCloud sync occurs only when built with a paid Apple Developer account and private CloudKit entitlements.
- **Credential Isolation**: BYOK OpenAI-compatible API keys and optional third-party barcode credentials are stored strictly in iOS Keychain via [KeychainHelper.swift](./FreshGrid/Data/Security/KeychainHelper.swift) — never in `UserDefaults`, SwiftData, logs, or version control.
- **Outbound Network Boundaries**:
  - Zero LLM requests are sent until the user explicitly configures an endpoint and API key.
  - `NSAllowsLocalNetworking` is enabled strictly for self-hosted LAN gateways.
  - Barcode requests query only enabled sources in priority order; Vision nutrition OCR and foreground subject cutouts run 100% on-device.
- **Reporting**: Redact API keys, private relay URLs, barcode provider credentials, and Apple IDs before posting issues or logs.
