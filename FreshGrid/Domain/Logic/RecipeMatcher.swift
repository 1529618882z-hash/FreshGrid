import Foundation

struct InventoryMatchHit: Hashable, Sendable {
    var item: InventoryItemSnapshot
    var isFlexible: Bool
}

enum RecipeMatcher {
    /// Prep, grade, freshness, and cooking-role modifiers stripped before flexible core comparison.
    private static let strippablePrefixes: [String] = [
        "去皮去骨", "去骨去皮", "特级初榨", "去虾线", "可生食", "零添加", "炒制用", "腌制用",
        "烹饪用", "凉拌用", "煎制用", "炖煮用", "带皮", "带骨", "去皮", "去骨", "剔骨", "无骨",
        "无刺", "去籽", "去蒂", "去核", "去壳", "去根", "去筋", "洗净", "沥干", "新鲜", "冷鲜",
        "冰鲜", "冷冻", "速冻", "解冻", "原切", "精品", "农家", "有机", "散养", "薄盐", "低钠",
        "低脂", "脱脂", "全脂", "无糖", "特级", "即食", "整颗", "整个", "手撕", "鲜嫩", "切块",
        "切片", "切丁", "切丝", "切碎", "广式", "川味", "日式", "韩式", "泰式", "五常", "东北",
        "熟", "生", "鲜", "嫩", "老", "纯", "大", "小"
    ]

    /// Cut suffixes trimmed when the remaining base name still has at least 2 characters.
    private static let cutSuffixes: [String] = [
        "绞肉", "肉馅", "肉末", "肉丁", "肉丝", "肉片", "肉块",
        "丁", "丝", "片", "块", "末", "蓉", "泥", "段", "圈", "条", "碎", "粒", "瓣", "头", "馅", "柳", "卷"
    ]

    /// Strict synonym canonicalization (treated as exact matches, e.g. 西红柿 == 番茄).
    private static let exactAliases: [String: String] = [
        "西红柿": "番茄",
        "马铃薯": "土豆",
        "洋芋": "土豆",
        "西蓝花": "西兰花",
        "绿菜花": "西兰花",
        "花椰菜": "菜花",
        "小葱": "葱",
        "香葱": "葱",
        "葱花": "葱",
        "葱段": "葱",
        "大蒜": "蒜",
        "蒜瓣": "蒜",
        "蒜头": "蒜",
        "蒜末": "蒜",
        "蒜片": "蒜",
        "独头蒜": "蒜",
        "生姜": "姜",
        "姜片": "姜",
        "姜丝": "姜",
        "姜末": "姜",
        "老姜": "姜",
        "嫩姜": "姜",
        "食盐": "盐",
        "海盐": "盐",
        "白砂糖": "白糖",
        "细砂糖": "白糖",
        "绵白糖": "白糖",
        "生粉": "淀粉",
        "玉米淀粉": "淀粉",
        "炒制用油": "食用油",
        "腌制用油": "食用油",
        "底油": "食用油",
        "炒菜油": "食用油",
        "色拉油": "食用油",
        "植物油": "食用油",
        "辣白菜": "泡菜",
        "韩式泡菜": "泡菜",
        "卷心菜": "包菜",
        "圆白菜": "包菜",
        "小米辣": "小米辣",
        "小米椒": "小米辣",
        "朝天椒": "小米辣",
        "小苏打": "小苏打",
        "老干妈": "老干妈"
    ]

    private static let protectedTerms: Set<String> = Set(flexibleGroups.flatMap { $0 })

    /// Flexible culinary equivalence groups (treated as `.substitute` when literal cores differ).
    private static let flexibleGroups: [[String]] = [
        ["鸡腿肉", "鸡腿", "琵琶腿", "鸡全腿", "鸡上腿", "鸡排"],
        ["鸡胸肉", "鸡胸", "鸡脯肉", "鸡小胸", "即食鸡胸"],
        ["鸡翅中", "鸡翅", "鸡翅根"],
        ["牛里脊", "牛柳", "菲力", "瘦牛肉", "牛腱", "牛肉", "牛排", "牛肉末", "肥牛"],
        ["猪里脊", "猪柳", "猪瘦肉", "瘦肉", "猪肉", "猪梅花", "梅花肉", "猪肉馅", "猪肉末", "肉末", "肉馅", "前腿肉", "后腿肉"],
        ["羊肉", "羊肉卷", "羊腿肉", "羊排", "肥羊"],
        ["食用油", "花生油", "菜籽油", "玉米油", "大豆油", "葵花籽油", "橄榄油", "调和油", "牛油果油", "油"],
        ["生抽", "酱油", "味极鲜", "一品鲜", "蒸鱼豉油"],
        ["老抽", "红烧酱油", "草菇老抽"],
        ["陈醋", "香醋", "米醋", "白醋", "食醋"],
        ["料酒", "花雕酒", "黄酒", "味淋", "米酒"],
        ["白糖", "冰糖", "红糖", "代糖", "糖"],
        ["淀粉", "土豆淀粉", "红薯淀粉", "太白粉"],
        ["打抛叶", "金不换", "罗勒", "九层塔", "圣罗勒"],
        ["美人椒", "红椒", "红尖椒", "线椒", "二荆条", "小米辣", "小米椒", "青椒", "尖椒", "螺丝椒", "彩椒", "辣椒"],
        ["番茄", "圣女果", "小番茄", "千禧果"],
        ["青菜", "小白菜", "上海青", "油菜", "鸡毛菜", "菜心"],
        ["生菜", "油麦菜", "罗马生菜", "球生菜", "奶油生菜"],
        ["娃娃菜", "大白菜", "白菜"],
        ["米饭", "熟米饭", "隔夜饭", "即食米饭", "大米", "丝苗米", "珍珠米", "香米", "糙米"],
        ["巴沙鱼", "龙利鱼", "鳕鱼", "鲈鱼", "黑鱼", "鱼"],
        ["虾仁", "基围虾", "白虾", "大虾", "青虾", "黑虎虾", "虾"],
        ["嫩豆腐", "内酯豆腐", "绢豆腐", "老豆腐", "北豆腐", "豆腐"],
        ["香菇", "口蘑", "杏鲍菇", "平菇", "蟹味菇", "白玉菇", "海鲜菇"],
        ["牛奶", "纯牛奶", "鲜牛奶", "鲜奶", "脱脂牛奶", "低脂牛奶"],
        ["酸奶", "希腊酸奶", "无糖酸奶", "发酵乳"],
        ["鸡蛋", "土鸡蛋", "草鸡蛋", "鸭蛋"],
        ["芝士", "芝士片", "马苏里拉", "奶酪", "切达"],
        ["火腿", "火腿肠", "午餐肉", "培根", "烤肠"],
        ["吐司", "全麦吐司", "白吐司", "面包", "贝果"],
        ["挂面", "荞麦面", "全麦面", "拉面", "鲜面条", "乌冬面"],
        ["蚝油", "鲍鱼汁"],
        ["鱼露", "虾油"],
        ["香油", "芝麻油"],
        ["黑胡椒", "白胡椒", "胡椒粉", "胡椒"]
    ]

    /// Precomputed normalized inventory entry to avoid repeated string normalization across recipe lists.
    struct PreparedInventoryItem: Sendable {
        let item: InventoryItemSnapshot
        let rawNormalized: String
        let core: String
        let groupMask: UInt64
    }

    struct PreparedInventory: Sendable {
        let entries: [PreparedInventoryItem]

        static let empty = PreparedInventory(entries: [])
    }

    static func prepareInventory(_ availableItems: [InventoryItemSnapshot]) -> PreparedInventory {
        let entries: [PreparedInventoryItem] = availableItems.compactMap { item in
            let raw = normalizeLiteral(item.name)
            let core = canonicalCore(item.name)
            guard !core.isEmpty else { return nil }
            return PreparedInventoryItem(
                item: item,
                rawNormalized: raw,
                core: core,
                groupMask: flexibleGroupMask(for: core)
            )
        }
        return PreparedInventory(entries: entries)
    }

    private static func stripParentheticals(_ input: String) -> String {
        guard input.contains("(") || input.contains("（") || input.contains("【") || input.contains("[") else {
            return input
        }
        var out = String()
        out.reserveCapacity(input.count)
        var parenDepth = 0
        var bracketDepth = 0
        for ch in input {
            if ch == "(" || ch == "（" {
                parenDepth += 1
            } else if (ch == ")" || ch == "）") && parenDepth > 0 {
                parenDepth -= 1
            } else if ch == "【" || ch == "[" {
                bracketDepth += 1
            } else if (ch == "】" || ch == "]") && bracketDepth > 0 {
                bracketDepth -= 1
            } else if parenDepth == 0 && bracketDepth == 0 {
                out.append(ch)
            }
        }
        return out
    }

    private static func normalizeLiteral(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
    }

    private static func flexibleGroupMask(for core: String) -> UInt64 {
        var mask: UInt64 = 0
        let limit = min(flexibleGroups.count, 64)
        for idx in 0..<limit {
            let group = flexibleGroups[idx]
            if group.contains(where: { token in token == core || (token.count >= 2 && core.contains(token)) }) {
                mask |= (UInt64(1) << UInt64(idx))
            }
        }
        return mask
    }

    static func expandAlternatives(_ raw: String) -> [String] {
        let cleaned = stripParentheticals(raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = cleaned
            .replacingOccurrences(of: "或者", with: "或")
            .components(separatedBy: CharacterSet(charactersIn: "或/|"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.isEmpty ? [cleaned] : parts
    }

    static func canonicalCore(_ raw: String) -> String {
        var value = normalizeLiteral(stripParentheticals(raw))

        if let direct = exactAliases[value] {
            return direct
        }

        // Iteratively strip prep/freshness/cooking-role prefixes while preserving known culinary terms
        var changed = true
        while changed && !protectedTerms.contains(value) {
            changed = false
            for prefix in strippablePrefixes {
                if value.hasPrefix(prefix), value.count - prefix.count >= 2 {
                    value = String(value.dropFirst(prefix.count))
                    changed = true
                    break
                }
            }
        }

        if let aliased = exactAliases[value] {
            return aliased
        }

        // Trim single cooking-cut suffix if not already a known culinary term
        if !protectedTerms.contains(value) {
            for suffix in cutSuffixes {
                if value.hasSuffix(suffix) {
                    let stem = String(value.dropLast(suffix.count))
                    if suffix.hasPrefix("肉") && stem.count >= 1 {
                        value = stem + "肉"
                        break
                    }
                    if stem.count >= 2 {
                        value = stem
                        break
                    }
                }
            }
        }

        if let aliased = exactAliases[value] {
            return aliased
        }
        return value
    }

    static func match(
        recipes: [RecipeSnapshot],
        inventory: [InventoryItemSnapshot],
        ownedCookwareCodes: Set<String>,
        filter: RecommendationFilter,
        randomSeed: UInt64? = nil
    ) -> [RecipeMatchResult] {
        let availableItems = inventory.filter(\.isAvailableForCooking)
        let prepared = prepareInventory(availableItems)

        var candidates: [RecipeMatchResult] = []
        candidates.reserveCapacity(recipes.count)
        for recipe in recipes {
            let missingCookware = recipe.requiredCookwareCodes.filter { !ownedCookwareCodes.contains($0) }
            if filter.restrictToOwnedCookware && !ownedCookwareCodes.isEmpty && !missingCookware.isEmpty {
                continue
            }
            if let pinned = filter.pinnedCookwareCode, !pinned.isEmpty {
                if !recipe.requiredCookwareCodes.contains(pinned) {
                    continue
                }
            }
            if filter.maxPrepMinutes != .unlimited && recipe.prepMinutes > filter.maxPrepMinutes.rawValue {
                continue
            }
            if filter.flavor != .any && !recipe.flavorTags.contains(filter.flavor.rawValue) {
                continue
            }
            if let goal = filter.goal, !recipe.goalTags.contains(goal.title) {
                continue
            }
            switch filter.mealStyle {
            case .any:
                break
            case .cooking:
                if recipe.includesInstantFood { continue }
            case .instantCombo:
                if !recipe.includesInstantFood { continue }
            case .riceCooker:
                if !recipe.requiredCookwareCodes.contains("rice_cooker") { continue }
            case .noCook:
                if !recipe.requiredCookwareCodes.contains("no_cook") && !recipe.requiredCookwareCodes.contains("microwave") {
                    continue
                }
            }
            if let maxKcal = filter.maxKcalPerServing, recipe.perServingNutrition.kcal > maxKcal + 80 {
                continue
            }

            candidates.append(evaluate(recipe: recipe, prepared: prepared, missingCookware: missingCookware))
        }

        if filter.strategy == .randomNoInventory {
            if let seed = randomSeed {
                var generator = SplitMix64(state: seed)
                return candidates.shuffled(using: &generator)
            }
            return candidates.shuffled()
        }

        return candidates.sorted { lhs, rhs in
            if filter.strategy == .expiringFirst {
                if lhs.expiringMatchedNames.count != rhs.expiringMatchedNames.count {
                    return lhs.expiringMatchedNames.count > rhs.expiringMatchedNames.count
                }
            }
            if abs(lhs.score - rhs.score) > 0.001 {
                return lhs.score > rhs.score
            }
            return lhs.recipe.prepMinutes < rhs.recipe.prepMinutes
        }
    }

    static func evaluate(
        recipe: RecipeSnapshot,
        availableItems: [InventoryItemSnapshot],
        missingCookware: [String] = []
    ) -> RecipeMatchResult {
        evaluate(recipe: recipe, prepared: prepareInventory(availableItems), missingCookware: missingCookware)
    }

    static func evaluate(
        recipe: RecipeSnapshot,
        prepared: PreparedInventory,
        missingCookware: [String] = []
    ) -> RecipeMatchResult {
        let requiredMains = recipe.ingredients.filter { !$0.isPantrySeasoning && !$0.isOptional }
        var matched: [String] = []
        var expiringMatched: [String] = []
        var missing: [String] = []
        var weightedMatched = 0.0
        var urgencyBoost = 0.0

        for ingredient in requiredMains {
            if let hit = bestMatch(for: ingredient.name, in: prepared) {
                matched.append(ingredient.name)
                weightedMatched += hit.isFlexible ? 0.9 : 1.0
                if hit.item.urgency == .urgent {
                    expiringMatched.append(hit.item.name)
                    urgencyBoost += 0.6
                } else if hit.item.urgency == .soon {
                    expiringMatched.append(hit.item.name)
                    urgencyBoost += 0.35
                }
            } else {
                missing.append(ingredient.name)
            }
        }

        let ratio: Double = requiredMains.isEmpty ? 1.0 : Double(matched.count) / Double(requiredMains.count)
        let weightedRatio: Double = requiredMains.isEmpty ? 1.0 : weightedMatched / Double(requiredMains.count)
        let score = 0.7 * weightedRatio + 0.3 * min(1.0, urgencyBoost)

        let reason: String
        if let custom = recipe.matchReason, !custom.isEmpty {
            reason = custom
        } else if !expiringMatched.isEmpty {
            let unique = Array(Set(expiringMatched)).prefix(2).joined(separator: "、")
            reason = "优先消耗临期 \(unique)，主料匹配 \(Int((ratio * 100).rounded()))%"
        } else if !matched.isEmpty {
            reason = "主料命中 \(matched.count)/\(requiredMains.count) 项，耗时 \(recipe.prepMinutes) 分钟"
        } else {
            reason = "耗时 \(recipe.prepMinutes) 分钟"
        }

        return RecipeMatchResult(
            recipe: recipe,
            score: score,
            mainMatchRatio: ratio,
            matchedNames: matched,
            expiringMatchedNames: Array(Set(expiringMatched)),
            missingNames: missing,
            missingCookwareCodes: missingCookware,
            reasonText: reason
        )
    }

    static func ingredientMatchState(
        ingredient: RecipeIngredient,
        inventory: [InventoryItemSnapshot]
    ) -> IngredientStockMatchState {
        let available = inventory.filter(\.isAvailableForCooking)
        guard let hit = bestMatch(for: ingredient.name, in: available) else {
            return .missing
        }
        let item = hit.item
        if hit.isFlexible {
            return .substitute(itemName: item.name, daysLeft: item.daysRemaining)
        }
        if let days = item.daysRemaining, days <= 3 {
            return .expiringSoon(itemName: item.name, daysLeft: days)
        }
        if item.measureMode == .fuzzyLevel && item.fuzzyLevel == .low {
            return .lowStock(itemName: item.name)
        }
        if item.measureMode == .percentage && item.remainingPercent <= 20 {
            return .lowStock(itemName: item.name)
        }
        return .abundant(itemName: item.name)
    }

    static func buildDeductionCandidates(
        recipe: RecipeSnapshot,
        servings: Int,
        inventory: [InventoryItemSnapshot]
    ) -> [DeductionCandidate] {
        let available = inventory.filter(\.isAvailableForCooking)
        let scale = Double(max(1, servings)) / Double(max(1, recipe.baseServings))
        var seenItemIds = Set<UUID>()
        var results: [DeductionCandidate] = []

        for ingredient in recipe.ingredients {
            guard let hit = bestMatch(for: ingredient.name, in: available),
                  !seenItemIds.contains(hit.item.id) else {
                continue
            }
            let item = hit.item
            seenItemIds.insert(item.id)

            let scaledAmount = ingredient.amount * scale
            let suggestedQty: Double
            if item.measureMode == .exact {
                let converted = convertAmount(
                    amount: scaledAmount,
                    from: MeasurementUnit.parseFlexible(ingredient.unit),
                    to: item.unit
                )
                suggestedQty = min(item.quantity, max(0, (converted * 10).rounded() / 10))
            } else {
                suggestedQty = 0
            }

            let targetFuzzy: FuzzyRemainingLevel = ingredient.isPantrySeasoning
                ? item.fuzzyLevel
                : item.fuzzyLevel.steppedDown

            let targetPercent = ingredient.isPantrySeasoning
                ? max(0, item.remainingPercent - 5)
                : max(0, item.remainingPercent - 20)

            results.append(
                DeductionCandidate(
                    itemId: item.id,
                    itemName: item.name,
                    ingredientName: ingredient.name,
                    isFlexibleMatch: hit.isFlexible,
                    measureMode: item.measureMode,
                    currentQuantity: item.quantity,
                    unit: item.unit,
                    suggestedDeduction: suggestedQty,
                    currentFuzzyLevel: item.fuzzyLevel,
                    targetFuzzyLevel: targetFuzzy,
                    currentPercent: item.remainingPercent,
                    targetPercent: targetPercent,
                    isSelected: !ingredient.isPantrySeasoning || item.measureMode == .exact
                )
            )
        }
        return results
    }

    static func bestMatchingInventoryItem(
        for ingredientName: String,
        in items: [InventoryItemSnapshot]
    ) -> InventoryItemSnapshot? {
        bestMatch(for: ingredientName, in: items)?.item
    }

    /// Multi-tier flexible culinary matcher:
    /// Tier 0: Exact literal or strict alias match (e.g. 西红柿 == 番茄, 去皮鸡腿肉 == 鸡腿肉 when exact core equal)
    /// Tier 1: Core containment after stripping prep & cut modifiers (e.g. 去皮去骨鸡腿肉 -> 鸡腿肉 matches 鸡腿)
    /// Tier 2: Equivalence substitution group (e.g. 炒制用油 -> 花生油, 打抛叶或金不换 -> 罗勒)
    static func bestMatch(
        for ingredientName: String,
        in items: [InventoryItemSnapshot]
    ) -> InventoryMatchHit? {
        guard !items.isEmpty else { return nil }
        return bestMatch(for: ingredientName, in: prepareInventory(items))
    }

    static func bestMatch(
        for ingredientName: String,
        in prepared: PreparedInventory
    ) -> InventoryMatchHit? {
        guard !prepared.entries.isEmpty else { return nil }
        let alternatives = expandAlternatives(ingredientName)
        guard !alternatives.isEmpty else { return nil }

        let preparedAlts: [(raw: String, core: String, mask: UInt64)] = alternatives.compactMap { alt in
            let core = canonicalCore(alt)
            guard !core.isEmpty else { return nil }
            return (normalizeLiteral(alt), core, flexibleGroupMask(for: core))
        }
        guard !preparedAlts.isEmpty else { return nil }

        let hasMultipleAlts = alternatives.count > 1
        var best: (item: InventoryItemSnapshot, tier: Int, isFlexible: Bool)? = nil

        for entry in prepared.entries {
            var bestTierForItem: Int? = nil
            var flexible = false

            for alt in preparedAlts {
                if entry.rawNormalized == alt.raw || entry.core == alt.core {
                    let needsLabel = (entry.rawNormalized != alt.raw)
                        && (exactAliases[alt.raw] != entry.core)
                        && (exactAliases[entry.rawNormalized] != alt.core)
                        && hasMultipleAlts
                    bestTierForItem = 0
                    flexible = needsLabel
                    break
                }

                // Substring containment on canonical cores (avoid 1-char accidental hits like "肉" / "菜" / "油")
                let minLen = min(entry.core.count, alt.core.count)
                if minLen >= 2 && (entry.core.contains(alt.core) || alt.core.contains(entry.core)) {
                    if bestTierForItem == nil || 1 < bestTierForItem! {
                        bestTierForItem = 1
                        flexible = true
                    }
                    continue
                }

                // O(1) bitmask equivalence group match
                if (alt.mask & entry.groupMask) != 0 {
                    if bestTierForItem == nil || 2 < bestTierForItem! {
                        bestTierForItem = 2
                        flexible = true
                    }
                }
            }

            guard let tier = bestTierForItem else { continue }
            if let current = best {
                let isBetter: Bool
                if tier != current.tier {
                    isBetter = tier < current.tier
                } else if entry.item.urgency != current.item.urgency {
                    isBetter = entry.item.urgency < current.item.urgency
                } else {
                    isBetter = (entry.item.expiryAt ?? .distantFuture) < (current.item.expiryAt ?? .distantFuture)
                }
                if isBetter {
                    best = (entry.item, tier, flexible)
                }
            } else {
                best = (entry.item, tier, flexible)
            }
        }

        return best.map { InventoryMatchHit(item: $0.item, isFlexible: $0.isFlexible) }
    }

    static func convertAmount(
        amount: Double,
        from source: MeasurementUnit,
        to target: MeasurementUnit
    ) -> Double {
        if source == target { return amount }
        switch (source, target) {
        case (.gram, .kilogram): return amount / 1000.0
        case (.kilogram, .gram): return amount * 1000.0
        case (.milliliter, .liter): return amount / 1000.0
        case (.liter, .milliliter): return amount * 1000.0
        default: return amount
        }
    }
}

private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return z ^ (z >> 31)
    }
}
