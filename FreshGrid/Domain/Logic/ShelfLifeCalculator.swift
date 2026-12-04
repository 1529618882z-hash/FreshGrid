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

        // Prefer longer keyword match so "鸡胸肉" matches before "肉"
        var bestRule: ShelfLifeRule?
        var bestLength = 0
        for rule in rules {
            if normalized.contains(rule.displayName.lowercased()),
               rule.displayName.count > bestLength {
                bestRule = rule
                bestLength = rule.displayName.count
            }
            for keyword in rule.keywords {
                let lowered = keyword.lowercased()
                if !lowered.isEmpty, normalized.contains(lowered), lowered.count > bestLength {
                    bestRule = rule
                    bestLength = lowered.count
                }
            }
        }
        return bestRule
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
