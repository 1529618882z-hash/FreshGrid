import Foundation

enum ShelfLifeCalculator {
    static func daysRemaining(
        expiryAt: Date?,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> Int? {
        guard let expiryAt else { return nil }
        let startRef = calendar.startOfDay(for: referenceDate)
        let startExpiry = calendar.startOfDay(for: expiryAt)
        return calendar.dateComponents([.day], from: startRef, to: startExpiry).day
    }

    static func urgency(
        expiryAt: Date?,
        referenceDate: Date = Date(),
        calendar: Calendar = .current
    ) -> ExpiryUrgency {
        guard let days = daysRemaining(expiryAt: expiryAt, referenceDate: referenceDate, calendar: calendar) else {
            return .unknown
        }
        if days < 0 { return .expired }
        if days <= 1 { return .urgent }
        if days <= 3 { return .soon }
        return .fresh
    }

    static func matchRule(
        name: String,
        categoryTag: String? = nil,
        rules: [ShelfLifeRule]
    ) -> ShelfLifeRule? {
        if let tag = categoryTag?.trimmingCharacters(in: .whitespacesAndNewlines),
           !tag.isEmpty,
           tag != "other",
           let exact = rules.first(where: { $0.categoryTag.caseInsensitiveCompare(tag) == .orderedSame }) {
            return exact
        }

        let normalized = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return nil }

        // Exact match wins immediately
        for rule in rules {
            if rule.displayName.lowercased() == normalized {
                return rule
            }
            if rule.keywords.contains(where: { $0.lowercased() == normalized }) {
                return rule
            }
        }

        // Prefer longest keyword contained in user input so "鸡胸肉" matches before "鸡肉"/"肉"
        var bestRule: ShelfLifeRule?
        var bestScore = 0
        for rule in rules {
            let disp = rule.displayName.lowercased()
            if normalized.contains(disp), disp.count * 10 > bestScore {
                bestRule = rule
                bestScore = disp.count * 10
            }
            for keyword in rule.keywords {
                let lowered = keyword.lowercased()
                guard !lowered.isEmpty else { continue }
                if normalized.contains(lowered) {
                    let score = lowered.count * 10 + 1
                    if score > bestScore {
                        bestRule = rule
                        bestScore = score
                    }
                }
            }
        }
        return bestRule
    }

    static func searchSuggestions(
        query: String,
        rules: [ShelfLifeRule],
        limit: Int = 8
    ) -> [ShelfLifeRule] {
        let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty else { return [] }

        var scored: [(rule: ShelfLifeRule, score: Int)] = []
        for rule in rules {
            let disp = rule.displayName.lowercased()
            var score = 0
            if disp == normalized {
                score = 100
            } else if disp.hasPrefix(normalized) {
                score = 80
            } else if disp.contains(normalized) {
                score = 60
            } else if normalized.contains(disp) {
                score = 50 + disp.count
            }

            for kw in rule.keywords {
                let lowered = kw.lowercased()
                if lowered == normalized {
                    score = max(score, 95)
                } else if lowered.hasPrefix(normalized) {
                    score = max(score, 75)
                } else if lowered.contains(normalized) {
                    score = max(score, 55)
                } else if normalized.contains(lowered) {
                    score = max(score, 45 + lowered.count)
                }
            }
            if score > 0 {
                scored.append((rule, score))
            }
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.score != rhs.score { return lhs.score > rhs.score }
                return lhs.rule.displayName.count < rhs.rule.displayName.count
            }
            .prefix(limit)
            .map(\.rule)
    }

    static func suggestedDays(
        name: String,
        categoryTag: String? = nil,
        itemKind: InventoryItemKind,
        zoneType: StorageZoneType,
        isOpened: Bool,
        rules: [ShelfLifeRule]
    ) -> (days: Int, matchedRule: ShelfLifeRule?) {
        if let rule = matchRule(name: name, categoryTag: categoryTag, rules: rules),
           let days = rule.days(for: zoneType, isOpened: isOpened) {
            return (days, rule)
        }
        let fallback = fallbackDays(itemKind: itemKind, zoneType: zoneType, isOpened: isOpened)
        return (fallback, nil)
    }

    static func suggestedExpiryDate(
        from baseDate: Date = Date(),
        days: Int,
        calendar: Calendar = .current
    ) -> Date {
        let start = calendar.startOfDay(for: baseDate)
        return calendar.date(byAdding: .day, value: max(0, days), to: start) ?? baseDate
    }

    static func fallbackDays(
        itemKind: InventoryItemKind,
        zoneType: StorageZoneType,
        isOpened: Bool
    ) -> Int {
        switch (itemKind, zoneType, isOpened) {
        case (.fresh, .chilled, false): return 5
        case (.fresh, .chilled, true): return 2
        case (.fresh, .softFreeze, false): return 7
        case (.fresh, .softFreeze, true): return 3
        case (.fresh, .frozen, false): return 90
        case (.fresh, .frozen, true): return 45
        case (.fresh, .pantry, false): return 4
        case (.fresh, .pantry, true): return 2

        case (.condiment, .chilled, false): return 180
        case (.condiment, .chilled, true): return 90
        case (.condiment, .softFreeze, false): return 180
        case (.condiment, .softFreeze, true): return 90
        case (.condiment, .frozen, _): return 180
        case (.condiment, .pantry, false): return 365
        case (.condiment, .pantry, true): return 90

        case (.instantMeal, .chilled, false): return 14
        case (.instantMeal, .chilled, true): return 2
        case (.instantMeal, .softFreeze, false): return 21
        case (.instantMeal, .softFreeze, true): return 3
        case (.instantMeal, .frozen, false): return 180
        case (.instantMeal, .frozen, true): return 60
        case (.instantMeal, .pantry, false): return 180
        case (.instantMeal, .pantry, true): return 3
        }
    }
}
