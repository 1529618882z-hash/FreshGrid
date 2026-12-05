<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./FreshGrid/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-Dark.png">
  <source media="(prefers-color-scheme: light)" srcset="./FreshGrid/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-Light.png">
  <img alt="FreshGrid App Icon" src="./FreshGrid/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-Light.png" width="112" height="112" style="border-radius: 26px;">
</picture>

# FreshGrid · 鸡面家的饭

A native SwiftUI app for iOS 26+ covering home fridge inventory, structured SOP recipe libraries, custom consumable countdowns, fasting & nutrition budgets, and BYOK AI meal assistance.

[简体中文](./README.md) · **English**

[![iOS Build and Unsigned IPA](https://github.com/1529618882z-hash/FreshGrid/actions/workflows/ios-build.yml/badge.svg)](https://github.com/1529618882z-hash/FreshGrid/actions/workflows/ios-build.yml)
![Platform](https://img.shields.io/badge/iOS-26.0%2B-5F7A61?style=flat)
![Swift](https://img.shields.io/badge/Swift-6.0%20Strict-5F7A61?style=flat)
![UI](https://img.shields.io/badge/SwiftUI-Liquid%20Glass-5F7A61?style=flat)
![Storage](https://img.shields.io/badge/Storage-SwiftData%20%2B%20Keychain-4E6E81?style=flat)
![Tests](https://img.shields.io/badge/Unit%20Tests-21%20Passing-4F8A5B?style=flat)

[Features](#features) · [Architecture](#architecture) · [SOP Template](#standard-sop-template) · [Build & Sideload](#build--sideload) · [Changelog](./CHANGELOG.en.md) · [Docs Index](./docs/README.en.md)

</div>

---

## Overview

- **Display Name**: `鸡面家的饭` (`CFBundleDisplayName`); Xcode project/target remains `FreshGrid` with bundle ID `com.freshgrid.app`
- **Active Baseline**: Phase 1 MVP loop plus early-shipped recipe library management, SOP parser, folder organization, consumable countdowns, and switchable theme palettes
- **Latest Verified Build**: [Run #10 · `f86f766`](https://github.com/1529618882z-hash/FreshGrid/actions/runs/47452953786) (`macos-26` runner, tested on `iPhone 17 Pro / iOS 26.5` simulator, unsigned IPA `4.62 MB`)
- **Repository Snapshot**: `58` app Swift files, `1` test suite with `21` Swift Testing cases, `189` shelf-life & nutrition rules, `18` food category groups, `24` seed recipes, `12` cookware presets, `10` consumable presets, and `7` adaptive theme colors

## Features

| Module | Active Capabilities |
| --- | --- |
| Navigation & Appearance | Four primary tabs (Fridge, Recipes, Plan, Kitchen) plus floating `Tab(role: .search)` with `.tabBarMinimizeBehavior(.onScrollDown)`, configurable launch tab, Light/Dark adaptive app icons, and **7 low-saturation adaptive theme colors** |
| Fridge Grid & Zones | Four default zones (Chilled `4-8°C`, Soft Freeze `0-4°C`, Frozen `-18°C`, Pantry); custom add/delete, column span & height weight tuning, drag reorder, safe item migration, compact 2-row headers, and Grid/Expiry List toggle |
| Hybrid Measurement & Shelf Life | Exact units for fresh/instant items and 4-level fuzzy stock or percentage for condiments; **189 built-in shelf-life & calorie rules** across **18 food categories**, live nutrition refresh when editing item names, `AI Calorie Lookup`, and local expiry reminders |
| Multi-Source Barcode & OCR | 5-tier lookup fallback: local `BarcodeCatalogEntry` cache → MXNZP API → custom HTTP `{barcode}` template → Open Food Facts CN/Global → UPCitemdb; free on-device Vision `VNRecognizeTextRequest` nutrition label OCR with automatic kJ-to-kcal conversion |
| AI Vision & Receipt Import | Recognize items, nutrition labels, and grocery receipts/order screenshots for batch stock entry with price tracking; client-side compression down to `1280px` JPEG |
| On-Device Item Covers | Foreground extraction via `VNGenerateForegroundInstanceMaskRequest` with 4 adaptive ceramic/tray rim templates, backed by `NSCache` and `preparingForDisplay()` |
| Folder-Based Recipe Library | Custom library title, 2-column folder grid, create/rename/delete folders, multi-select batch folder assignment, single-line aligned action bar, card `•••` menus and context menus, and locally anchored iOS 26 confirmation popovers |
| SOP Parsing & AI Optimization | Offline rule parser plus `AI Smart Convert`; merges approximate weights like `4根，约12g` and takes range midpoints like `150—180g`; AI splits semantic groups (main, sides, marinade, sauce, stir-fry seasonings, oil, garnish), assigns step phases, and estimates per-item calories; 3-tier flexible ingredient matcher |
| Consumable Countdowns | Built into `Kitchen > Consumable Countdowns` with 10 household presets, custom replacement cycles, icon & model notes, remaining-life progress bars, one-tap `Replaced` reset with undo, replacement history count, independent local notifications, and a Fridge alert pill when due |
| Nutrition & Fasting | Daily calorie & macro targets with 16:8, 18:6, and custom eating windows; skipping meals automatically redistributes remaining budgets across active slots with local window notifications |
| BYOK AI & AppIntents | OpenAI-compatible `POST /v1/chat/completions` with separate text and vision model slots, LAN gateway support, Keychain-only API key storage; strips `<think>` blocks and trailing commas, salvages truncated recipe arrays, decodes flexible numeric types; exposes 4 native `AppIntent` shortcuts |

## Theme Palettes

Switch the app-wide accent instantly in `Kitchen > Theme Color`, with adaptive Light and Dark contrast:

| Palette | Identifier | Light Hex | Dark Hex |
| --- | --- | --- | --- |
| Sage Green (Default) | `sage` | `#5F7A61` | `#84A586` |
| Celadon Blue | `celadonBlue` | `#4E6E81` | `#7CA0B5` |
| Warm Terracotta | `terracotta` | `#A6634B` | `#C8846B` |
| Oat Camel | `oatCamel` | `#8C6F4C` | `#B89972` |
| Mist Plum | `mistPlum` | `#6F5F7D` | `#9786A8` |
| Rose Clay | `roseClay` | `#9C6268` | `#BE848A` |
| Quiet Graphite | `graphite` | `#3E4340` | `#6A736E` |

## Architecture

```mermaid
flowchart LR
    UI["SwiftUI Views\nFridge / Recipes / Plan / Kitchen / Search"] --> Container["AppContainer\n@Observable DI & Caches"]
    Intents["AppIntents\nSiri & Shortcuts"] --> Container
    Container --> Repo["Repository Protocols\nData Abstraction Layer"]
    Container --> Logic["Domain Logic\nMatcher / SOP Parser / JSON Cleaner"]
    Container --> Services["Services\nAIService / Barcode / Vision OCR / Notifications"]
    Repo --> SD["SwiftData\nCloudKit Sync or Local Fallback"]
    Container --> Files["Local Stores\nMediaFileStore / Consumables / Folders"]
    Services --> Keychain["iOS Keychain\nIsolated API Key Storage"]
```

- **Performance Architecture**: `AppContainer` caches Keychain AI and barcode configs in memory to avoid main-thread IPC; `MediaFileStore` decodes cover photos once via `NSCache` and `preparingForDisplay()`; `RecipeMatcher` uses regex-free character scanning, `UInt64` bitmasks, and `PreparedInventory`; list screens use flat `LazyVStack` children, `dataRevision` guards on tab switches, and 120–150ms search debouncing.
- **SwiftData & CloudKit Rules**: Zero `@Attribute(.unique)`, defaults on all non-optional stored fields for lightweight migration, and optional `@Relationship` properties with explicit `inverse`. Automatically falls back to local SwiftData when unsigned builds lack CloudKit entitlements.

## Standard SOP Template

<details>
<summary>Expand the unified Chinese recipe SOP template</summary>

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

## Build & Sideload

### Option 1: Windows via GitHub Actions Cloud Build (Active)

1. Push to `main` or manually run `Actions > iOS Build and Unsigned IPA > Run workflow` (`both`, `ipa-only`, or `test-only`).
2. [ios-build.yml](./.github/workflows/ios-build.yml) runs `xcodegen generate`, executes iOS Simulator unit tests on `macos-26`, and packages `FreshGrid-unsigned.ipa`.
3. Keep `keep_cloudkit_entitlements` disabled for free Apple ID sideloading; enable it only when signing with a paid Apple Developer account.
4. Download `FreshGrid-unsigned-ipa` from the run `Artifacts` table and extract `FreshGrid-unsigned.ipa`.
5. Sideload onto iPhone using Sideloadly, AltStore, or SideStore on Windows. Keep the same Apple ID and `com.freshgrid.app` when overwriting to preserve local data.
6. On first install, enable Developer Mode under `Settings > Privacy & Security` and trust the certificate under `Settings > General > VPN & Device Management`. Free Apple ID signatures expire after 7 days and can be refreshed in place.

### Option 2: Local macOS Build (Pending Hardware Verification)

Requires Xcode 26 or Xcode 27 on macOS:

```bash
brew install xcodegen
xcodegen generate --spec project.yml
open FreshGrid.xcodeproj
```

Run unit tests from the command line:

```bash
xcodebuild test \
  -project FreshGrid.xcodeproj \
  -scheme FreshGrid \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=latest' \
  CODE_SIGNING_ALLOWED=NO
```

## Directory Layout

```text
.
├── .github/workflows/
│   └── ios-build.yml           # Automated macOS 26 tests & unsigned IPA packaging
├── docs/                       # Product spec, design system, and phased prompts
├── FreshGrid/
│   ├── App/                    # App entry, RootTabView, AppContainer, ModelContainer factory
│   ├── Data/
│   │   ├── Security/           # Keychain wrapper
│   │   ├── Storage/            # NSCache image store & recipe folder persistence
│   │   └── SwiftData/          # Repository implementations & seed bootstrap
│   ├── DesignSystem/           # Theme palettes, concentric corners, cover views, components
│   ├── Domain/
│   │   ├── Logic/              # Shelf life, nutrition budgets, matcher, SOP parser, JSON cleaner
│   │   ├── Models/             # SwiftData @Model types, value types, consumable countdowns
│   │   └── Repositories/       # Repository & service protocols
│   ├── Features/
│   │   ├── Fridge/             # Grid/list inventory, editor, detail, scanner, vision import, zones
│   │   ├── Kitchen/            # Settings, cookware, consumables, AI & barcode configs
│   │   ├── Plan/               # Daily meal slots & fasting window
│   │   ├── Recommend/          # Folder recipe library, detail, editor, importer, deduction sheet
│   │   └── Search/             # Debounced global search
│   ├── Intents/                # Siri & Shortcuts AppIntents
│   ├── Resources/              # Info.plist, Light/Dark AppIcons, 189 rules & 24 seed recipes
│   └── Services/               # OpenAI-compatible AI client, barcode sources, OCR, cutout, alerts
├── FreshGridTests/             # 21 Swift Testing unit tests
├── project.yml                 # XcodeGen project specification
├── README.md                   # Simplified Chinese README
├── README.en.md                # English README
├── CHANGELOG.md                # Simplified Chinese Changelog
├── CHANGELOG.en.md             # English Changelog
├── CONTRIBUTING.md             # Bilingual contribution & coding guidelines
└── SECURITY.md                 # Bilingual security & privacy policy
```

## Roadmap & Status

| Status | Scope |
| --- | --- |
| Active | Adjustable fridge grid, hybrid measurement, 189 shelf-life & calorie rules, multi-source barcode & offline Vision OCR, on-device cutout covers, folder-based recipe library, offline & AI SOP parsing/optimization, editable per-item calories, 3-tier flexible matching, custom consumable countdowns, nutrition & fasting budgets, 7 adaptive theme colors, Light/Dark app icons, 4 AppIntents |
| Planned / Paused | One-tap local JSON backup export/import, weekly meal planner & auto shopping list, keep-awake guided cooking mode with step timers, recipe screenshot & voice import, iOS Share Extension, weekly nutrition & waste analytics, local share posters, self-hosted Docker backend with REST/MCP APIs, Home Assistant integration, cross-Apple-ID family sharing, HealthKit sync, Live Activities |
| Out of Scope | Direct scraping or video downloading from Xiaohongshu/Douyin/Bilibili, bypassing login/anti-bot/CAPTCHA gates, forcing exact gram tracking for all condiments, adding `UIDesignRequiresCompatibility` |

## Documentation

- [English Docs Index](./docs/README.en.md) · [简体中文文档索引](./docs/README.md)
- [Product Specification & Data Model (zh-CN)](./docs/01-product-spec.md)
- [iOS Liquid Glass & Concentric Design System (zh-CN)](./docs/02-ios-design-system.md)
- [Phased Vibe Coding Prompts (zh-CN)](./docs/03-vibe-coding-prompts.md)
- [English Changelog](./CHANGELOG.en.md) · [简体中文更新日志](./CHANGELOG.md)
- [Contributing Guide](./CONTRIBUTING.md) · [Security & Privacy](./SECURITY.md)
