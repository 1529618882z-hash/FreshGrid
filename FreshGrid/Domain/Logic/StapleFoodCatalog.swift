import Foundation

enum StapleFoodCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case rice
    case tuber
    case noodle
    case bread

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rice: "米饭粥类"
        case .tuber: "薯类玉米"
        case .noodle: "面食粉类"
        case .bread: "面包燕麦"
        }
    }
}

struct StapleFoodPreset: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let name: String
    let subtitle: String
    let category: StapleFoodCategory
    let kcalPer100g: Double
    let proteinPer100g: Double
    let carbsPer100g: Double
    let fatPer100g: Double
    let defaultGrams: Double
    let quickGrams: [Double]

    func nutrition(forGrams grams: Double) -> NutritionSnapshot {
        StapleFoodCatalog.nutrition(for: self, grams: grams)
    }

    func formattedTitle(forGrams grams: Double) -> String {
        StapleFoodCatalog.formattedMealTitle(name: name, grams: grams)
    }
}

enum StapleFoodCatalog {
    static let presets: [StapleFoodPreset] = [
        StapleFoodPreset(
            id: "cooked_white_rice",
            name: "熟白米饭",
            subtitle: "熟重 · 1小碗约150g",
            category: .rice,
            kcalPer100g: 116,
            proteinPer100g: 2.6,
            carbsPer100g: 25.9,
            fatPer100g: 0.3,
            defaultGrams: 150,
            quickGrams: [100, 150, 200, 250, 300]
        ),
        StapleFoodPreset(
            id: "cooked_mixed_rice",
            name: "杂粮糙米饭",
            subtitle: "熟重 · 1小碗约150g",
            category: .rice,
            kcalPer100g: 111,
            proteinPer100g: 2.7,
            carbsPer100g: 23.0,
            fatPer100g: 0.9,
            defaultGrams: 150,
            quickGrams: [100, 150, 200, 250]
        ),
        StapleFoodPreset(
            id: "raw_white_rice",
            name: "生大米",
            subtitle: "生重 · 煮熟约2.3倍重",
            category: .rice,
            kcalPer100g: 346,
            proteinPer100g: 7.4,
            carbsPer100g: 77.0,
            fatPer100g: 0.8,
            defaultGrams: 75,
            quickGrams: [50, 75, 100, 125, 150]
        ),
        StapleFoodPreset(
            id: "rice_porridge",
            name: "白米粥",
            subtitle: "熟重 · 1碗约250g",
            category: .rice,
            kcalPer100g: 46,
            proteinPer100g: 1.1,
            carbsPer100g: 10.0,
            fatPer100g: 0.2,
            defaultGrams: 250,
            quickGrams: [150, 200, 250, 300, 400]
        ),
        StapleFoodPreset(
            id: "steamed_sweet_potato",
            name: "蒸红薯",
            subtitle: "熟重 · 1中等个约150g",
            category: .tuber,
            kcalPer100g: 86,
            proteinPer100g: 1.6,
            carbsPer100g: 20.1,
            fatPer100g: 0.1,
            defaultGrams: 150,
            quickGrams: [100, 150, 200, 250]
        ),
        StapleFoodPreset(
            id: "steamed_purple_potato",
            name: "蒸紫薯",
            subtitle: "熟重 · 1中等个约120g",
            category: .tuber,
            kcalPer100g: 90,
            proteinPer100g: 1.8,
            carbsPer100g: 21.0,
            fatPer100g: 0.2,
            defaultGrams: 120,
            quickGrams: [100, 120, 150, 200]
        ),
        StapleFoodPreset(
            id: "boiled_sweet_corn",
            name: "煮甜玉米",
            subtitle: "可食粒 · 1根约150g",
            category: .tuber,
            kcalPer100g: 86,
            proteinPer100g: 3.3,
            carbsPer100g: 19.0,
            fatPer100g: 1.2,
            defaultGrams: 150,
            quickGrams: [100, 150, 200, 250]
        ),
        StapleFoodPreset(
            id: "boiled_waxy_corn",
            name: "煮糯玉米",
            subtitle: "可食粒 · 1根约150g",
            category: .tuber,
            kcalPer100g: 142,
            proteinPer100g: 4.2,
            carbsPer100g: 30.5,
            fatPer100g: 1.5,
            defaultGrams: 150,
            quickGrams: [100, 150, 200, 250]
        ),
        StapleFoodPreset(
            id: "steamed_potato",
            name: "蒸土豆",
            subtitle: "熟重 · 1中等个约150g",
            category: .tuber,
            kcalPer100g: 77,
            proteinPer100g: 2.0,
            carbsPer100g: 17.5,
            fatPer100g: 0.1,
            defaultGrams: 150,
            quickGrams: [100, 150, 200, 250]
        ),
        StapleFoodPreset(
            id: "beibei_pumpkin",
            name: "蒸贝贝南瓜",
            subtitle: "可食部 · 半个约150g",
            category: .tuber,
            kcalPer100g: 80,
            proteinPer100g: 2.2,
            carbsPer100g: 18.0,
            fatPer100g: 0.3,
            defaultGrams: 150,
            quickGrams: [100, 150, 200, 250]
        ),
        StapleFoodPreset(
            id: "cooked_noodle",
            name: "煮面条",
            subtitle: "熟重 · 1碗约200g",
            category: .noodle,
            kcalPer100g: 110,
            proteinPer100g: 3.5,
            carbsPer100g: 23.0,
            fatPer100g: 0.4,
            defaultGrams: 200,
            quickGrams: [120, 150, 200, 250, 300]
        ),
        StapleFoodPreset(
            id: "cooked_soba",
            name: "煮荞麦面",
            subtitle: "熟重 · 1碗约200g",
            category: .noodle,
            kcalPer100g: 99,
            proteinPer100g: 5.1,
            carbsPer100g: 21.4,
            fatPer100g: 0.1,
            defaultGrams: 200,
            quickGrams: [120, 150, 200, 250, 300]
        ),
        StapleFoodPreset(
            id: "whole_wheat_toast",
            name: "全麦吐司",
            subtitle: "1片约35g",
            category: .bread,
            kcalPer100g: 248,
            proteinPer100g: 9.8,
            carbsPer100g: 44.5,
            fatPer100g: 3.2,
            defaultGrams: 70,
            quickGrams: [35, 70, 105, 140]
        ),
        StapleFoodPreset(
            id: "mantou",
            name: "白馒头",
            subtitle: "1个约100g",
            category: .bread,
            kcalPer100g: 223,
            proteinPer100g: 7.0,
            carbsPer100g: 47.0,
            fatPer100g: 1.1,
            defaultGrams: 100,
            quickGrams: [50, 80, 100, 150]
        ),
        StapleFoodPreset(
            id: "bagel",
            name: "贝果",
            subtitle: "1个约90g",
            category: .bread,
            kcalPer100g: 258,
            proteinPer100g: 9.6,
            carbsPer100g: 50.5,
            fatPer100g: 1.8,
            defaultGrams: 90,
            quickGrams: [45, 90, 120, 150]
        ),
        StapleFoodPreset(
            id: "dry_oats",
            name: "燕麦片",
            subtitle: "干重 · 1餐约40g",
            category: .bread,
            kcalPer100g: 378,
            proteinPer100g: 13.5,
            carbsPer100g: 66.0,
            fatPer100g: 6.8,
            defaultGrams: 40,
            quickGrams: [30, 40, 50, 60, 80]
        )
    ]

    static var defaultPreset: StapleFoodPreset {
        presets[0]
    }

    static func preset(id: String) -> StapleFoodPreset? {
        presets.first(where: { $0.id == id })
    }

    static func nutrition(for preset: StapleFoodPreset, grams: Double) -> NutritionSnapshot {
        let safeGrams = grams.isFinite ? max(0, grams) : 0
        let factor = safeGrams / 100.0
        return NutritionSnapshot(
            kcal: round1(preset.kcalPer100g * factor),
            proteinG: round1(preset.proteinPer100g * factor),
            carbsG: round1(preset.carbsPer100g * factor),
            fatG: round1(preset.fatPer100g * factor)
        )
    }

    static func suggestedGrams(for preset: StapleFoodPreset, targetKcal: Double) -> Double? {
        guard targetKcal.isFinite, targetKcal >= 40, preset.kcalPer100g > 0 else {
            return nil
        }
        let raw = (targetKcal / preset.kcalPer100g) * 100.0
        let clamped = min(400.0, max(25.0, raw))
        return (clamped / 5.0).rounded() * 5.0
    }

    static func formattedGrams(_ grams: Double) -> String {
        let safe = grams.isFinite ? max(0, grams) : 0
        let rounded = round1(safe)
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return "\(Int(rounded))g"
        }
        return String(format: "%.1fg", rounded)
    }

    static func formattedMealTitle(name: String, grams: Double) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = trimmed.isEmpty ? "主食" : trimmed
        return "\(title) \(formattedGrams(grams))"
    }

    private static func round1(_ value: Double) -> Double {
        ((max(0, value) * 10.0) + 1e-9).rounded() / 10.0
    }
}
