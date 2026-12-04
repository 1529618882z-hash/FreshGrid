import AppIntents
import Foundation

struct QueryExpiringItemsIntent: AppIntent {
    static let title: LocalizedStringResource = "查询临期食材"
    static let description = IntentDescription("列出冰箱内指定天数内即将过期或已过期的食材、酱料与速食。")

    @Parameter(title: "天数范围", default: 3)
    var withinDays: Int

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let container = AppContainer.shared
        let days = max(0, min(30, withinDays))
        let expiring = (try? container.inventory.fetchExpiringItems(withinDays: days)) ?? []

        guard !expiring.isEmpty else {
            let text = "未来 \(days) 天内没有临期或已过期的库存。"
            return .result(value: text, dialog: IntentDialog(stringLiteral: text))
        }

        let lines = expiring.prefix(10).map { item in
            "\(item.name)（\(item.zone?.name ?? "未分区")，\(item.formattedAmount)，\(item.expiryBadgeText())）"
        }
        let summary = "共找到 \(expiring.count) 项临期或过期库存：\(lines.joined(separator: "；"))。"
        return .result(value: summary, dialog: IntentDialog(stringLiteral: summary))
    }
}

struct QueryZoneInventoryIntent: AppIntent {
    static let title: LocalizedStringResource = "按温区查询库存"
    static let description = IntentDescription("按温区名称关键词查询当前冰箱库存。")

    @Parameter(title: "温区名称", default: "冷藏")
    var zoneKeyword: String

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let container = AppContainer.shared
        let zones = (try? container.inventory.fetchZones(includeArchived: false)) ?? []
        let keyword = zoneKeyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        let matchedZone = zones.first {
            $0.name.lowercased().contains(keyword) || $0.zoneType.title.lowercased().contains(keyword)
        }
        guard let zone = matchedZone else {
            let available = zones.map(\.name).joined(separator: "、")
            let msg = "未找到包含「\(zoneKeyword)」的温区。当前温区有：\(available)。"
            return .result(value: msg, dialog: IntentDialog(stringLiteral: msg))
        }

        let items = zone.activeItems
        guard !items.isEmpty else {
            let msg = "\(zone.name)当前为空。"
            return .result(value: msg, dialog: IntentDialog(stringLiteral: msg))
        }

        let preview = items.prefix(12).map { "\($0.name) \($0.formattedAmount)" }.joined(separator: "、")
        let msg = "\(zone.name)共有 \(items.count) 项：\(preview)。"
        return .result(value: msg, dialog: IntentDialog(stringLiteral: msg))
    }
}

struct OpenQuickAddIntent: AppIntent {
    static let title: LocalizedStringResource = "打开快速入库"
    static let description = IntentDescription("打开 FreshGrid 冰箱页并弹出入库选项。")
    static let openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppContainer.shared.triggerQuickAddFromIntent()
        return .result(dialog: "已打开快速入库。")
    }
}

struct RecommendMealIntent: AppIntent {
    static let title: LocalizedStringResource = "今天吃什么随机推荐"
    static let description = IntentDescription("按现有库存与已登记厨具快速推荐一道食谱，并可免库存随机抽选。")

    @Parameter(title: "忽略库存随机", default: false)
    var ignoreInventory: Bool

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let container = AppContainer.shared
        let items = ((try? container.inventory.fetchActiveItems()) ?? []).map { $0.makeSnapshot() }
        let owned = (try? container.cookware.fetchOwnedCodes()) ?? []
        let recipes = ((try? container.recipe.fetchAll()) ?? []).map { $0.makeSnapshot() }

        var filter = RecommendationFilter()
        filter.strategy = ignoreInventory ? .randomNoInventory : .expiringFirst

        let results = RecipeMatcher.match(
            recipes: recipes,
            inventory: items,
            ownedCookwareCodes: owned,
            filter: filter
        )

        guard let top = results.first else {
            let msg = "暂未匹配到符合当前厨具的食谱，请在应用内调整筛选条件。"
            return .result(value: msg, dialog: IntentDialog(stringLiteral: msg))
        }

        let kcal = Int(top.recipe.perServingNutrition.kcal.rounded())
        let text = "推荐「\(top.recipe.title)」，耗时 \(top.recipe.prepMinutes) 分钟，约 \(kcal) kcal/份。\(top.reasonText)。"
        return .result(value: text, dialog: IntentDialog(stringLiteral: text))
    }
}

struct FreshGridShortcutsProvider: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: QueryExpiringItemsIntent(),
            phrases: [
                "用 \(.applicationName) 查临期食材",
                "问 \(.applicationName) 冰箱有什么快过期"
            ],
            shortTitle: "查临期食材",
            systemImageName: "clock.badge.exclamationmark"
        )
        AppShortcut(
            intent: RecommendMealIntent(),
            phrases: [
                "问 \(.applicationName) 今天吃什么",
                "用 \(.applicationName) 推荐菜谱"
            ],
            shortTitle: "今天吃什么",
            systemImageName: "sparkles"
        )
        AppShortcut(
            intent: OpenQuickAddIntent(),
            phrases: [
                "用 \(.applicationName) 录入食材"
            ],
            shortTitle: "快速入库",
            systemImageName: "plus.circle"
        )
    }
}
