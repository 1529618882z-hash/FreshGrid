# Changelog

[简体中文](./CHANGELOG.md) · **English** · [Back to README](./README.en.md)

Tracks all commits and GitHub Actions `macos-26` CI verification runs for `FreshGrid · 鸡面家的饭`, separating active releases from historical build fixes.

---

## Active Releases

### `f86f766` · Run #10 · 2026-12-05 · Success

- Fixed iOS 26 `.confirmationDialog` popovers floating to the top of the screen by anchoring all 7 dialogs directly onto their triggering buttons and menus.
- Renamed `CFBundleDisplayName` to `鸡面家的饭` while preserving `com.freshgrid.app` for seamless overwrite installs.
- Added opaque 1024×1024 24-bit RGB Light and Dark adaptive minimalist app icons.
- Added 7 adaptive low-saturation theme palettes in `Kitchen > Theme Color` with instant app-wide switching and persistence.
- Added `AppThemeColor` persistence tests (21 total unit tests passing); artifact `FreshGrid-unsigned-ipa` is `4.62 MB`, total duration `5m 2s`.
- Run URL: https://github.com/1529618882z-hash/FreshGrid/actions/runs/47452953786

### `297b14b` · Run #9 · 2026-12-05 · Success

- Split `RecommendView.body` into lightweight `@ViewBuilder` properties and modifier helpers to resolve Swift type-checker timeout.
- Added custom consumable countdown tracking under `Kitchen > Consumable Countdowns` with 10 presets, progress bars, one-tap replace & undo, replacement count history, local notifications, and a Fridge due-soon alert pill.
- Artifact `FreshGrid-unsigned-ipa` is `1.48 MB`, total duration `7m 31s`.
- Run URL: https://github.com/1529618882z-hash/FreshGrid/actions/runs/47449998080

### `c86cd21` · Run #7 · 2026-12-05 · Success

- Extended `AIServiceProtocol` with `estimateFoodNutrition`, `optimizeRecipeSOP`, and `estimateRecipeNutrition`; raised default timeout to `60s`.
- Upgraded recipe editor with one-tap AI SOP optimization, editable per-ingredient `kcal` inputs, AI per-item calorie estimation, sum-from-items action, custom group/phase alerts, and clearer `基础调料` / `可省略` compact chips.
- Switched ingredient and step `ForEach` loops to binding-based iteration with `UUID` alert targets to prevent swipe-to-delete index crashes.
- Added AI SOP optimize action in recipe detail, `AI Calorie Lookup` in item editor, and quick `AI Recommend` in the recipe bar.
- Added offline step phase inference (`inferStepPhase`) and expanded `ShelfLifeRules.json` to `189` rules (dry latiaozi noodles, baking soda, spice water).
- Artifact `FreshGrid-unsigned-ipa` is `1.25 MB`, total duration `6m 49s`.
- Run URL: https://github.com/1529618882z-hash/FreshGrid/actions/runs/47439509428

### `372f5f1` · Run #6 · 2026-12-05 · Success

- Upgraded SOP parser for approximate weights (`小米辣4根，约12g`), weight ranges (`熟米饭150—180g`), note header/noise filtering, 4-axis quality standards, and bidirectional `formatAsSOP` export.
- Upgraded `RecipeMatcher` to a 3-tier flexible culinary matcher with prep-prefix stripping and substitution groups.
- Expanded `ShelfLifeRules.json` to `186` rules.
- Run URL: https://github.com/1529618882z-hash/FreshGrid/actions/runs/47435432119

### `6b7370d` · Run #5 · 2026-12-05 · Success

- Fixed half-width fridge zone header truncation with a compact 2-row layout.
- Renamed second tab to `Recipes`, added offline `LocalRecipeTextParser`, `RecipeImportSheet`, and `RecipeEditorSheet`.
- Expanded `ShelfLifeRules.json` to `183` rules and `18` `FoodCategoryGroup` values; fixed stale nutrition on name backspace and spurious recalculation alerts.
- Added 5-tier barcode lookup and on-device Vision `OfflineNutritionOCRService`.

### `5de833b` · Run #4 · 2026-12-05 · Success

- First green CI build passing simulator tests and sideloaded onto iPhone.

---

## Historical Trial-and-Error Fixes

| Commit | Run | Failure Cause | Fix |
| --- | --- | --- | --- |
| `35e1d2e` | Run #8 | `RecommendView.swift` monolithic `body` triggered Swift type-checker timeout | Split into `rootCanvas`, `mainScrollContent`, `attachSheets`, `attachDialogs`, `attachLifecycle` in `297b14b` |
| `26fbb9c` | Run #3 | `ConcentricRectangle` conforms to `Shape` rather than `InsettableShape` (no `.strokeBorder`) | Switched to `overlay { shape.stroke(...) }.clipShape(shape)` in `5de833b` |
| `c6bec90` | Run #2 | `Edge.Corner.Style.concentric(minimum:)` expects `Edge.Corner.Style?` instead of `CGFloat` | Passed `.concentric(minimum: .fixed(minimumRadius))` in `26fbb9c` |
| `f33e1ea` | Run #1 | `SortDescriptor(\.isFavorite)` rejected because `Bool` is not `Comparable` | Fetched by `createdAt` desc and sorted favorites in memory in `c6bec90` |
