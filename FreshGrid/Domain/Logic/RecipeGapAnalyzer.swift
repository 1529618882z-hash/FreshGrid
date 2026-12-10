import Foundation

struct RecipeSelectionItem: Hashable, Sendable, Identifiable {
    var recipe: RecipeSnapshot
    var servings: Int

    var id: UUID { recipe.id }

    init(recipe: RecipeSnapshot, servings: Int? = nil) {
        self.recipe = recipe
        self.servings = max(1, servings ?? recipe.baseServings)
    }
}

enum IngredientGapStatus: String, Hashable, Sendable {
    case missing
    case insufficient
    case lowStock
    case verifyAmount
    case substitute
    case sufficient

    var badgeTitle: String {
        switch self {
        case .missing: return "缺货"
        case .insufficient: return "余量不足"
        case .lowStock: return "库存见底"
        case .verifyAmount: return "核对余量"
        case .substitute: return "可替代"
        case .sufficient: return "充足"
        }
    }

    var needsPurchase: Bool {
        self == .missing || self == .insufficient
    }

    var needsAttention: Bool {
        self == .lowStock || self == .verifyAmount || self == .substitute
    }
}

struct RecipeIngredientUsage: Hashable, Sendable {
    let recipeTitle: String
    let amountText: String
}

struct IngredientGapEntry: Hashable, Sendable, Identifiable {
    let id: String
    let displayName: String
    let isPantrySeasoning: Bool
    let isOptional: Bool
    let requiredText: String
    let missingText: String?
    let stockSummaryText: String?
    let matchedItemNames: [String]
    let isFlexibleMatch: Bool
    let status: IngredientGapStatus
    let usages: [RecipeIngredientUsage]
    let suggestedRestockAmount: Double?
    let suggestedRestockUnit: MeasurementUnit?
}

struct RecipeGapReport: Hashable, Sendable {
    let selections: [RecipeSelectionItem]
    let entries: [IngredientGapEntry]

    func filtered(includeSeasonings: Bool, includeOptional: Bool) -> [IngredientGapEntry] {
        entries.filter { entry in
            if entry.isPantrySeasoning && !includeSeasonings { return false }
            if entry.isOptional && !includeOptional { return false }
            return true
        }
    }

    var missingMainCount: Int {
        entries.filter { !$0.isPantrySeasoning && !$0.isOptional && $0.status.needsPurchase }.count
    }

    var missingSeasoningCount: Int {
        entries.filter { $0.isPantrySeasoning && !$0.isOptional && $0.status.needsPurchase }.count
    }

    var attentionMainCount: Int {
        entries.filter { !$0.isPantrySeasoning && !$0.isOptional && $0.status.needsAttention }.count
    }

    var sufficientMainCount: Int {
        entries.filter { !$0.isPantrySeasoning && !$0.isOptional && $0.status == .sufficient }.count
    }
}

enum RecipeGapAnalyzer {
    private enum QuantityDimension: Hashable {
        case mass
        case volume
        case discrete(String)
        case unquantified
    }

    private struct NormalizedQty {
        let dimension: QuantityDimension
        let baseAmount: Double
    }

    private struct Accumulator {
        let key: String
        var displayName: String
        var rawQueryNames: [String]
        var allSeasoning: Bool
        var allOptional: Bool
        var massGrams: Double = 0
        var volumeMl: Double = 0
        var discreteTotals: [String: Double] = [:]
        var discreteOrder: [String] = []
        var hasUnquantified: Bool = false
        var usages: [RecipeIngredientUsage] = []
    }

    private struct RemainingStock {
        let dimension: QuantityDimension
        let originalBase: Double
        var remainingBase: Double
    }

    static func analyze(
        selections: [RecipeSelectionItem],
        inventory: [InventoryItemSnapshot]
    ) -> RecipeGapReport {
        guard !selections.isEmpty else {
            return RecipeGapReport(selections: [], entries: [])
        }

        let available = inventory.filter(\.isAvailableForCooking)
        var order: [String] = []
        var buckets: [String: Accumulator] = [:]

        for selection in selections {
            let recipe = selection.recipe
            let scale = Double(max(1, selection.servings)) / Double(max(1, recipe.baseServings))

            for ing in recipe.ingredients {
                let trimmedName = ing.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmedName.isEmpty else { continue }
                if RecipeMatcher.isAlwaysAvailableBasic(trimmedName) { continue }

                let primaryAlt = RecipeMatcher.expandAlternatives(trimmedName).first ?? trimmedName
                let core = RecipeMatcher.canonicalCore(primaryAlt)
                let key = core.isEmpty ? trimmedName.lowercased() : core

                let scaledAmount = max(0, ing.amount * scale)
                let norm = normalizeQuantity(amount: scaledAmount, unit: ing.unit, isSeasoning: ing.isPantrySeasoning)
                let usageText = ing.formattedAmount(scale: scale)

                if var existing = buckets[key] {
                    if !existing.rawQueryNames.contains(trimmedName) {
                        existing.rawQueryNames.append(trimmedName)
                    }
                    // Prefer concise representative display name when merging
                    if trimmedName.count < existing.displayName.count {
                        existing.displayName = trimmedName
                    }
                    existing.allSeasoning = existing.allSeasoning && ing.isPantrySeasoning
                    existing.allOptional = existing.allOptional && ing.isOptional
                    addNormalized(norm, into: &existing)
                    appendUsage(recipeTitle: recipe.title, amountText: usageText, into: &existing)
                    buckets[key] = existing
                } else {
                    var acc = Accumulator(
                        key: key,
                        displayName: trimmedName,
                        rawQueryNames: [trimmedName],
                        allSeasoning: ing.isPantrySeasoning,
                        allOptional: ing.isOptional
                    )
                    addNormalized(norm, into: &acc)
                    appendUsage(recipeTitle: recipe.title, amountText: usageText, into: &acc)
                    buckets[key] = acc
                    order.append(key)
                }
            }
        }

        let prepared = RecipeMatcher.prepareInventory(available)
        var stockPool: [UUID: RemainingStock] = [:]
        stockPool.reserveCapacity(available.count)
        for item in available where item.measureMode == .exact {
            let itemNorm = normalizeQuantity(amount: item.quantity, unit: item.unit.displaySymbol, isSeasoning: false)
            stockPool[item.id] = RemainingStock(
                dimension: itemNorm.dimension,
                originalBase: itemNorm.baseAmount,
                remainingBase: itemNorm.baseAmount
            )
        }

        // Pre-match every accumulator and allocate exact stock from most-specific tier first
        // so specific cuts (e.g. 牛里脊) reserve stock before generic parents (e.g. 牛肉).
        let planned: [(index: Int, acc: Accumulator, matchGroup: InventoryMatchGroup)] = order.enumerated().compactMap { idx, key in
            guard let acc = buckets[key] else { return nil }
            let group = RecipeMatcher.allMatchingItems(for: acc.rawQueryNames, in: prepared)
            return (idx, acc, group)
        }

        let allocationOrder = planned.sorted { lhs, rhs in
            if lhs.matchGroup.tier != rhs.matchGroup.tier {
                return lhs.matchGroup.tier < rhs.matchGroup.tier
            }
            if lhs.acc.allSeasoning != rhs.acc.allSeasoning {
                return !lhs.acc.allSeasoning
            }
            if lhs.acc.allOptional != rhs.acc.allOptional {
                return !lhs.acc.allOptional
            }
            return lhs.index < rhs.index
        }

        let entries: [IngredientGapEntry] = allocationOrder.compactMap { item in
            if item.matchGroup.items.isEmpty
                && item.acc.rawQueryNames.allSatisfy(RecipeMatcher.hasAlwaysAvailableFallback) {
                return nil
            }
            return buildEntry(from: item.acc, matchGroup: item.matchGroup, stockPool: &stockPool)
        }

        let sorted = entries.sorted { lhs, rhs in
            let lRank = sortPriority(lhs)
            let rRank = sortPriority(rhs)
            if lRank != rRank { return lRank < rRank }
            if lhs.isPantrySeasoning != rhs.isPantrySeasoning { return !lhs.isPantrySeasoning }
            if lhs.isOptional != rhs.isOptional { return !lhs.isOptional }
            return lhs.displayName < rhs.displayName
        }

        return RecipeGapReport(selections: selections, entries: sorted)
    }

    static func formatShoppingList(
        report: RecipeGapReport,
        checkedIds: Set<String> = [],
        includeSeasonings: Bool = true,
        includeOptional: Bool = false
    ) -> String {
        let visible = report.filtered(includeSeasonings: includeSeasonings, includeOptional: includeOptional)
        let toBuy = visible.filter { $0.status.needsPurchase && !checkedIds.contains($0.id) }
        let toCheck = visible.filter { ($0.status == .lowStock || $0.status == .verifyAmount) && !checkedIds.contains($0.id) }

        var lines: [String] = []
        lines.append("【鸡面家的饭 · 缺料采购清单】")
        let titles = report.selections.map { "\($0.recipe.title) \($0.servings)份" }.joined(separator: "、")
        lines.append("已选菜谱：\(titles)")

        if toBuy.isEmpty && toCheck.isEmpty {
            lines.append("")
            lines.append("当前所选菜谱食材齐备，无需额外采购。")
            return lines.joined(separator: "\n")
        }

        let buyMains = toBuy.filter { !$0.isPantrySeasoning }
        let buySeasonings = toBuy.filter(\.isPantrySeasoning)

        if !buyMains.isEmpty {
            lines.append("")
            lines.append("需采购主辅料：")
            for item in buyMains {
                lines.append(formatShoppingLine(item))
            }
        }

        if !buySeasonings.isEmpty {
            lines.append("")
            lines.append("需补基础调料：")
            for item in buySeasonings {
                lines.append(formatShoppingLine(item))
            }
        }

        if !toCheck.isEmpty {
            lines.append("")
            lines.append("待核对或即将见底：")
            for item in toCheck {
                let stock = item.stockSummaryText ?? ""
                lines.append("- \(item.displayName) 需 \(item.requiredText)（\(stock)）")
            }
        }

        return lines.joined(separator: "\n")
    }

    private static func formatShoppingLine(_ item: IngredientGapEntry) -> String {
        let optTag = item.isOptional ? "（可选）" : ""
        if item.status == .insufficient, let missing = item.missingText, let stock = item.stockSummaryText {
            return "- \(item.displayName)\(optTag) \(missing)（共需 \(item.requiredText)，\(stock)）"
        }
        return "- \(item.displayName)\(optTag) \(item.requiredText)"
    }

    private static func sortPriority(_ entry: IngredientGapEntry) -> Int {
        switch entry.status {
        case .missing: return 0
        case .insufficient: return 1
        case .lowStock: return 2
        case .verifyAmount: return 3
        case .substitute: return 4
        case .sufficient: return 5
        }
    }

    private static func addNormalized(_ qty: NormalizedQty, into acc: inout Accumulator) {
        switch qty.dimension {
        case .mass:
            acc.massGrams += qty.baseAmount
        case .volume:
            acc.volumeMl += qty.baseAmount
        case .discrete(let unit):
            if acc.discreteTotals[unit] == nil {
                acc.discreteOrder.append(unit)
            }
            acc.discreteTotals[unit, default: 0] += qty.baseAmount
        case .unquantified:
            acc.hasUnquantified = true
        }
    }

    private static func appendUsage(recipeTitle: String, amountText: String, into acc: inout Accumulator) {
        if let idx = acc.usages.firstIndex(where: { $0.recipeTitle == recipeTitle }) {
            let prev = acc.usages[idx].amountText
            acc.usages[idx] = RecipeIngredientUsage(recipeTitle: recipeTitle, amountText: "\(prev)+\(amountText)")
        } else {
            acc.usages.append(RecipeIngredientUsage(recipeTitle: recipeTitle, amountText: amountText))
        }
    }

    private static func buildEntry(
        from acc: Accumulator,
        matchGroup: InventoryMatchGroup,
        stockPool: inout [UUID: RemainingStock]
    ) -> IngredientGapEntry {
        let requiredText = formatRequiredSummary(acc)
        let singleDim = singleQuantifiedDimension(acc)

        guard !matchGroup.items.isEmpty else {
            let restock = suggestedRestock(for: singleDim)
            return IngredientGapEntry(
                id: acc.key,
                displayName: acc.displayName,
                isPantrySeasoning: acc.allSeasoning,
                isOptional: acc.allOptional,
                requiredText: requiredText,
                missingText: requiredText == "适量" ? "缺货" : "需买 \(requiredText)",
                stockSummaryText: nil,
                matchedItemNames: [],
                isFlexibleMatch: false,
                status: .missing,
                usages: acc.usages,
                suggestedRestockAmount: restock.amount,
                suggestedRestockUnit: restock.unit
            )
        }

        let matchedItems = matchGroup.items
        let matchKind = matchGroup.matchKind
        let isFlexible = matchKind != .exact
        let isSubstitute = matchKind == .substitute
        let okStatus: IngredientGapStatus = isSubstitute ? .substitute : .sufficient
        let uniqueNames = deduplicatedNames(matchedItems.map(\.name))
        let namesLabel = uniqueNames.prefix(2).joined(separator: "、")
        let showMatchedNames = matchKind == .subtype
            || (uniqueNames.count == 1 && uniqueNames[0] != acc.displayName)
            || uniqueNames.count > 1
        let stockLabelPrefix: String
        if isSubstitute {
            stockLabelPrefix = "可替代：\(uniqueNames.joined(separator: "、")) "
        } else if showMatchedNames {
            stockLabelPrefix = "库内 \(namesLabel) "
        } else {
            stockLabelPrefix = "库内 "
        }
        let exactItems = matchedItems.filter { $0.measureMode == .exact }

        // If requirement is unquantified ("适量"), only warn when fuzzy/percentage stock is critically low
        guard let req = singleDim else {
            let stockDesc = stockLabelPrefix + formatMixedStockSummary(matchedItems)
            if hasOnlyLowNonExactStock(matchedItems) {
                return IngredientGapEntry(
                    id: acc.key,
                    displayName: acc.displayName,
                    isPantrySeasoning: acc.allSeasoning,
                    isOptional: acc.allOptional,
                    requiredText: requiredText,
                    missingText: nil,
                    stockSummaryText: stockDesc,
                    matchedItemNames: uniqueNames,
                    isFlexibleMatch: isFlexible,
                    status: .lowStock,
                    usages: acc.usages,
                    suggestedRestockAmount: nil,
                    suggestedRestockUnit: nil
                )
            }
            let hasMixedQuantities = (acc.massGrams > 0 ? 1 : 0) + (acc.volumeMl > 0 ? 1 : 0) + acc.discreteOrder.count > 1
            let status: IngredientGapStatus = hasMixedQuantities ? .verifyAmount : okStatus
            return IngredientGapEntry(
                id: acc.key,
                displayName: acc.displayName,
                isPantrySeasoning: acc.allSeasoning,
                isOptional: acc.allOptional,
                requiredText: requiredText,
                missingText: nil,
                stockSummaryText: stockDesc,
                matchedItemNames: uniqueNames,
                isFlexibleMatch: isFlexible,
                status: status,
                usages: acc.usages,
                suggestedRestockAmount: nil,
                suggestedRestockUnit: nil
            )
        }

        // Exact unit comparison using shared remaining stock pool (FIFO order from RecipeMatcher)
        var convertibleItemIds: [UUID] = []
        var convertibleRemainingBase: Double = 0
        var allocatedElsewhereBase: Double = 0
        var hasConvertibleExact = false
        var hasInconvertibleStock = false

        for item in matchedItems {
            switch item.measureMode {
            case .exact:
                if let entry = stockPool[item.id], entry.dimension == req.dimension {
                    convertibleItemIds.append(item.id)
                    convertibleRemainingBase += entry.remainingBase
                    allocatedElsewhereBase += max(0, entry.originalBase - entry.remainingBase)
                    hasConvertibleExact = true
                } else {
                    hasInconvertibleStock = true
                }
            case .fuzzyLevel, .percentage:
                hasInconvertibleStock = true
            }
        }

        if hasConvertibleExact && !hasInconvertibleStock {
            let formattedStock = formatDimensionAmount(req.dimension, baseAmount: convertibleRemainingBase)
            let stockDesc = formatExactStockDescription(
                matchKind: matchKind,
                displayName: acc.displayName,
                uniqueNames: uniqueNames,
                formattedStock: formattedStock,
                dimension: req.dimension,
                allocatedElsewhereBase: allocatedElsewhereBase
            )

            reserveFromPool(req.baseAmount, ids: convertibleItemIds, stockPool: &stockPool)

            if convertibleRemainingBase + 0.01 < req.baseAmount {
                let deficit = max(0, req.baseAmount - convertibleRemainingBase)
                let deficitText = formatDimensionAmount(req.dimension, baseAmount: deficit)
                let restock = suggestedRestock(for: NormalizedQty(dimension: req.dimension, baseAmount: deficit))
                return IngredientGapEntry(
                    id: acc.key,
                    displayName: acc.displayName,
                    isPantrySeasoning: acc.allSeasoning,
                    isOptional: acc.allOptional,
                    requiredText: requiredText,
                    missingText: "还差 \(deficitText)",
                    stockSummaryText: stockDesc,
                    matchedItemNames: uniqueNames,
                    isFlexibleMatch: isFlexible,
                    status: .insufficient,
                    usages: acc.usages,
                    suggestedRestockAmount: restock.amount,
                    suggestedRestockUnit: restock.unit
                )
            }

            return IngredientGapEntry(
                id: acc.key,
                displayName: acc.displayName,
                isPantrySeasoning: acc.allSeasoning,
                isOptional: acc.allOptional,
                requiredText: requiredText,
                missingText: nil,
                stockSummaryText: stockDesc,
                matchedItemNames: uniqueNames,
                isFlexibleMatch: isFlexible,
                status: okStatus,
                usages: acc.usages,
                suggestedRestockAmount: nil,
                suggestedRestockUnit: nil
            )
        }

        // Non-exact (fuzzy / percentage) condiments or unit mismatch (e.g. 50g required vs "3袋" in fridge)
        let stockDesc = stockLabelPrefix + formatMixedStockSummary(matchedItems)
        if hasOnlyLowNonExactStock(matchedItems) {
            return IngredientGapEntry(
                id: acc.key,
                displayName: acc.displayName,
                isPantrySeasoning: acc.allSeasoning,
                isOptional: acc.allOptional,
                requiredText: requiredText,
                missingText: nil,
                stockSummaryText: stockDesc,
                matchedItemNames: uniqueNames,
                isFlexibleMatch: isFlexible,
                status: .lowStock,
                usages: acc.usages,
                suggestedRestockAmount: nil,
                suggestedRestockUnit: nil
            )
        }

        if exactItems.isEmpty {
            // Pantry condiments stored in fuzzyLevel/percentage (e.g. "充足" / "余半" / "70%")
            return IngredientGapEntry(
                id: acc.key,
                displayName: acc.displayName,
                isPantrySeasoning: acc.allSeasoning,
                isOptional: acc.allOptional,
                requiredText: requiredText,
                missingText: nil,
                stockSummaryText: stockDesc,
                matchedItemNames: uniqueNames,
                isFlexibleMatch: isFlexible,
                status: okStatus,
                usages: acc.usages,
                suggestedRestockAmount: nil,
                suggestedRestockUnit: nil
            )
        }

        // Exact stock exists alongside non-convertible units (e.g. "1份" vs "200g" or "3袋" vs "12g")
        if hasConvertibleExact && convertibleRemainingBase + 0.01 >= req.baseAmount {
            reserveFromPool(req.baseAmount, ids: convertibleItemIds, stockPool: &stockPool)
            return IngredientGapEntry(
                id: acc.key,
                displayName: acc.displayName,
                isPantrySeasoning: acc.allSeasoning,
                isOptional: acc.allOptional,
                requiredText: requiredText,
                missingText: nil,
                stockSummaryText: stockDesc,
                matchedItemNames: uniqueNames,
                isFlexibleMatch: isFlexible,
                status: okStatus,
                usages: acc.usages,
                suggestedRestockAmount: nil,
                suggestedRestockUnit: nil
            )
        }

        if hasConvertibleExact {
            reserveFromPool(convertibleRemainingBase, ids: convertibleItemIds, stockPool: &stockPool)
        }

        return IngredientGapEntry(
            id: acc.key,
            displayName: acc.displayName,
            isPantrySeasoning: acc.allSeasoning,
            isOptional: acc.allOptional,
            requiredText: requiredText,
            missingText: nil,
            stockSummaryText: stockDesc,
            matchedItemNames: uniqueNames,
            isFlexibleMatch: isFlexible,
            status: .verifyAmount,
            usages: acc.usages,
            suggestedRestockAmount: nil,
            suggestedRestockUnit: nil
        )
    }

    private static func reserveFromPool(
        _ needed: Double,
        ids: [UUID],
        stockPool: inout [UUID: RemainingStock]
    ) {
        var left = needed
        for id in ids where left > 0 {
            guard var entry = stockPool[id], entry.remainingBase > 0 else { continue }
            let take = min(entry.remainingBase, left)
            entry.remainingBase = max(0, entry.remainingBase - take)
            stockPool[id] = entry
            left -= take
        }
    }

    private static func formatExactStockDescription(
        matchKind: InventoryMatchKind,
        displayName: String,
        uniqueNames: [String],
        formattedStock: String,
        dimension: QuantityDimension,
        allocatedElsewhereBase: Double
    ) -> String {
        let joinedNames = uniqueNames.prefix(3).joined(separator: "、")
        let hasSharedAllocation = allocatedElsewhereBase > 0.01
        let sharedSuffix = hasSharedAllocation
            ? "（已供他菜 \(formatDimensionAmount(dimension, baseAmount: allocatedElsewhereBase))）"
            : ""
        let qtyPrefix = hasSharedAllocation ? "剩 " : ""

        switch matchKind {
        case .substitute:
            let first = uniqueNames.first ?? joinedNames
            return "可替代「\(first)」\(qtyPrefix)\(formattedStock)\(sharedSuffix)"
        case .subtype:
            return "库内 \(joinedNames) \(qtyPrefix)\(formattedStock)\(sharedSuffix)"
        case .exact:
            if uniqueNames.count == 1 && uniqueNames[0] == displayName {
                return "库内 \(qtyPrefix)\(formattedStock)\(sharedSuffix)"
            }
            return "库内 \(joinedNames) \(qtyPrefix)\(formattedStock)\(sharedSuffix)"
        }
    }

    private static func hasOnlyLowNonExactStock(_ items: [InventoryItemSnapshot]) -> Bool {
        guard !items.isEmpty else { return false }
        return items.allSatisfy { item in
            switch item.measureMode {
            case .exact: return false
            case .fuzzyLevel: return item.fuzzyLevel == .low
            case .percentage: return item.remainingPercent <= 20
            }
        }
    }

    private static func formatMixedStockSummary(_ items: [InventoryItemSnapshot]) -> String {
        let parts = items.prefix(3).map { item -> String in
            items.count > 1 ? "\(item.name) \(item.formattedAmount)" : item.formattedAmount
        }
        return parts.joined(separator: " + ")
    }

    private static func deduplicatedNames(_ names: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for n in names where seen.insert(n).inserted {
            result.append(n)
        }
        return result
    }

    private static func singleQuantifiedDimension(_ acc: Accumulator) -> NormalizedQty? {
        let count = (acc.massGrams > 0 ? 1 : 0) + (acc.volumeMl > 0 ? 1 : 0) + acc.discreteOrder.count
        guard count == 1 else { return nil }
        if acc.massGrams > 0 { return NormalizedQty(dimension: .mass, baseAmount: acc.massGrams) }
        if acc.volumeMl > 0 { return NormalizedQty(dimension: .volume, baseAmount: acc.volumeMl) }
        if let u = acc.discreteOrder.first, let amt = acc.discreteTotals[u] {
            return NormalizedQty(dimension: .discrete(u), baseAmount: amt)
        }
        return nil
    }

    private static func formatRequiredSummary(_ acc: Accumulator) -> String {
        var parts: [String] = []
        if acc.massGrams > 0 {
            parts.append(formatDimensionAmount(.mass, baseAmount: acc.massGrams))
        }
        if acc.volumeMl > 0 {
            parts.append(formatDimensionAmount(.volume, baseAmount: acc.volumeMl))
        }
        for u in acc.discreteOrder {
            if let amt = acc.discreteTotals[u], amt > 0 {
                parts.append(formatDimensionAmount(.discrete(u), baseAmount: amt))
            }
        }
        if parts.isEmpty {
            return "适量"
        }
        if acc.hasUnquantified {
            parts.append("适量")
        }
        return parts.joined(separator: " + ")
    }

    private static func normalizeQuantity(amount: Double, unit: String, isSeasoning: Bool) -> NormalizedQty {
        let u = unit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if amount <= 0 || u == "适量" || (isSeasoning && u.isEmpty && amount <= 0) {
            return NormalizedQty(dimension: .unquantified, baseAmount: 0)
        }
        switch u {
        case "g", "克", "gram", "grams":
            return NormalizedQty(dimension: .mass, baseAmount: amount)
        case "kg", "千克", "公斤", "kilogram":
            return NormalizedQty(dimension: .mass, baseAmount: amount * 1000)
        case "斤":
            return NormalizedQty(dimension: .mass, baseAmount: amount * 500)
        case "两":
            return NormalizedQty(dimension: .mass, baseAmount: amount * 50)
        case "ml", "毫升", "milliliter":
            return NormalizedQty(dimension: .volume, baseAmount: amount)
        case "l", "升", "liter":
            return NormalizedQty(dimension: .volume, baseAmount: amount * 1000)
        case "个", "枚", "只", "颗", "piece":
            return NormalizedQty(dimension: .discrete("个"), baseAmount: amount)
        case "袋", "包", "pack":
            return NormalizedQty(dimension: .discrete("袋"), baseAmount: amount)
        case "瓶", "bottle":
            return NormalizedQty(dimension: .discrete("瓶"), baseAmount: amount)
        case "份", "serving":
            return NormalizedQty(dimension: .discrete("份"), baseAmount: amount)
        case "勺", "大勺", "汤匙", "tbsp":
            return NormalizedQty(dimension: .discrete("勺"), baseAmount: amount)
        case "小勺", "茶匙", "tsp":
            return NormalizedQty(dimension: .discrete("小勺"), baseAmount: amount)
        default:
            return NormalizedQty(dimension: .discrete(u.isEmpty ? "份" : unit.trimmingCharacters(in: .whitespacesAndNewlines)), baseAmount: amount)
        }
    }

    private static func formatDimensionAmount(_ dim: QuantityDimension, baseAmount: Double) -> String {
        switch dim {
        case .mass:
            if baseAmount >= 1000 {
                return "\(formatNumber(baseAmount / 1000))kg"
            }
            return "\(formatNumber(baseAmount))g"
        case .volume:
            if baseAmount >= 1000 {
                return "\(formatNumber(baseAmount / 1000))L"
            }
            return "\(formatNumber(baseAmount))ml"
        case .discrete(let unit):
            return "\(formatNumber(baseAmount))\(unit)"
        case .unquantified:
            return "适量"
        }
    }

    private static func suggestedRestock(for qty: NormalizedQty?) -> (amount: Double?, unit: MeasurementUnit?) {
        guard let qty, qty.baseAmount > 0 else { return (nil, nil) }
        switch qty.dimension {
        case .mass:
            if qty.baseAmount >= 1000 {
                return (round1(qty.baseAmount / 1000), .kilogram)
            }
            return (round1(qty.baseAmount), .gram)
        case .volume:
            if qty.baseAmount >= 1000 {
                return (round1(qty.baseAmount / 1000), .liter)
            }
            return (round1(qty.baseAmount), .milliliter)
        case .discrete(let u):
            return (round1(qty.baseAmount), MeasurementUnit.parseFlexible(u))
        case .unquantified:
            return (nil, nil)
        }
    }

    private static func round1(_ value: Double) -> Double {
        (value * 10).rounded() / 10
    }

    private static func formatNumber(_ value: Double) -> String {
        let r = round1(value)
        if r.truncatingRemainder(dividingBy: 1) == 0 {
            return String(Int(r))
        }
        return String(format: "%.1f", r)
    }
}
