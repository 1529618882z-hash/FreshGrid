import Foundation

enum RecipeMatcher {
    static func match(
        recipes: [RecipeSnapshot],
        inventory: [InventoryItemSnapshot],
        ownedCookwareCodes: Set<String>,
        filter: RecommendationFilter,
        randomSeed: UInt64? = nil
    ) -> [RecipeMatchResult] {
        let availableItems = inventory.filter(\.isAvailableForCooking)

        var candidates: [RecipeMatchResult] = []
        for recipe in recipes {
            // Hard cookware filter
            let missingCookware = recipe.requiredCookwareCodes.filter { !ownedCookwareCodes.contains($0) }
            if filter.restrictToOwnedCookware && !ownedCookwareCodes.isEmpty && !missingCookware.isEmpty {
                continue
            }
            if let pinned = filter.pinnedCookwareCode, !pinned.isEmpty {
                if !recipe.requiredCookwareCodes.contains(pinned) {
                    continue
                }
            }

            // Prep time limit
            if filter.maxPrepMinutes != .unlimited && recipe.prepMinutes > filter.maxPrepMinutes.rawValue {
                continue
            }

            // Flavor filter
            if filter.flavor != .any && !recipe.flavorTags.contains(filter.flavor.rawValue) {
                continue
            }

            // Diet goal filter
            if let goal = filter.goal, !recipe.goalTags.contains(goal.title) {
                continue
            }

            // Meal style filter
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

            // Optional calorie cap
            if let maxKcal = filter.maxKcalPerServing, recipe.perServingNutrition.kcal > maxKcal + 80 {
                continue
            }

            let evaluation = evaluate(recipe: recipe, availableItems: availableItems, missingCookware: missingCookware)
            candidates.append(evaluation)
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
        let requiredMains = recipe.ingredients.filter { !$0.isPantrySeasoning && !$0.isOptional }
        var matched: [String] = []
        var expiringMatched: [String] = []
        var missing: [String] = []
        var urgencyBoost = 0.0

        for ingredient in requiredMains {
            if let item = bestMatchingInventoryItem(for: ingredient.name, in: availableItems) {
                matched.append(ingredient.name)
                if item.urgency == .urgent {
                    expiringMatched.append(item.name)
                    urgencyBoost += 0.6
                } else if item.urgency == .soon {
                    expiringMatched.append(item.name)
                    urgencyBoost += 0.35
                }
            } else {
                missing.append(ingredient.name)
            }
        }

        let ratio: Double = requiredMains.isEmpty ? 1.0 : Double(matched.count) / Double(requiredMains.count)
        let score = 0.7 * ratio + 0.3 * min(1.0, urgencyBoost)

        let reason: String
        if let custom = recipe.matchReason, !custom.isEmpty {
            reason = custom
        } else if !expiringMatched.isEmpty {
            let unique = Array(Set(expiringMatched)).prefix(2).joined(separator: "、")
            reason = "优先消耗临期 \(unique)，主料匹配 \(Int((ratio * 100).rounded()))%"
        } else if !matched.isEmpty {
            reason = "主料命中 \(matched.count)/\(requiredMains.count) 项，耗时 \(recipe.prepMinutes) 分钟"
        } else {
            reason = "灵感推荐，耗时 \(recipe.prepMinutes) 分钟"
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
        guard let item = bestMatchingInventoryItem(for: ingredient.name, in: available) else {
            return .missing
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
            guard let item = bestMatchingInventoryItem(for: ingredient.name, in: available),
                  !seenItemIds.contains(item.id) else {
                continue
            }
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
        let target = normalizeName(ingredientName)
        guard !target.isEmpty else { return nil }

        let matched = items.filter { item in
            let itemName = normalizeName(item.name)
            return itemName == target || itemName.contains(target) || target.contains(itemName)
        }

        // Prefer expiring soonest first so deduction uses oldest batch
        return matched.sorted { lhs, rhs in
            if lhs.urgency != rhs.urgency {
                return lhs.urgency < rhs.urgency
            }
            return (lhs.expiryAt ?? .distantFuture) < (rhs.expiryAt ?? .distantFuture)
        }.first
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

    private static func normalizeName(_ raw: String) -> String {
        let aliases: [String: String] = [
            "西红柿": "番茄",
            "马铃薯": "土豆",
            "洋芋": "土豆",
            "花椰菜": "西兰花",
            "小葱": "葱",
            "香葱": "葱",
            "大蒜": "蒜",
            "蒜瓣": "蒜",
            "生姜": "姜"
        ]
        var value = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
        for (alias, canonical) in aliases {
            value = value.replacingOccurrences(of: alias, with: canonical)
        }
        return value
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
