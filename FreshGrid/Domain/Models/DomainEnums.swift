import Foundation

enum AppTab: String, CaseIterable, Hashable, Sendable, Identifiable {
    case fridge
    case recommend
    case plan
    case kitchen
    case search

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fridge: return "冰箱"
        case .recommend: return "菜谱"
        case .plan: return "计划"
        case .kitchen: return "厨房"
        case .search: return "搜索"
        }
    }
}

enum LaunchTabOption: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case fridge
    case recommend

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fridge: return "冰箱"
        case .recommend: return "菜谱"
        }
    }

    var appTab: AppTab {
        switch self {
        case .fridge: return .fridge
        case .recommend: return .recommend
        }
    }
}

enum StorageZoneType: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case chilled
    case softFreeze
    case frozen
    case pantry

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chilled: return "冷藏区"
        case .softFreeze: return "半冷藏区"
        case .frozen: return "急冻区"
        case .pantry: return "常温橱柜"
        }
    }

    var defaultTemperatureLabel: String {
        switch self {
        case .chilled: return "4-8°C"
        case .softFreeze: return "0-4°C"
        case .frozen: return "-18°C"
        case .pantry: return "常温"
        }
    }

    var defaultIconName: String {
        switch self {
        case .chilled: return "refrigerator"
        case .softFreeze: return "thermometer.low"
        case .frozen: return "snowflake"
        case .pantry: return "cabinet"
        }
    }
}

enum InventoryItemKind: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case fresh
    case condiment
    case instantMeal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fresh: return "生鲜食材"
        case .condiment: return "酱料调味"
        case .instantMeal: return "速食简餐"
        }
    }

    var defaultIconName: String {
        switch self {
        case .fresh: return "carrot"
        case .condiment: return "waterbottle"
        case .instantMeal: return "takeoutbag.and.cup.and.straw"
        }
    }

    var defaultMeasureMode: MeasureMode {
        switch self {
        case .fresh, .instantMeal: return .exact
        case .condiment: return .fuzzyLevel
        }
    }

    var defaultUnit: MeasurementUnit {
        switch self {
        case .fresh: return .gram
        case .condiment: return .milliliter
        case .instantMeal: return .pack
        }
    }
}

enum MeasureMode: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case exact
    case fuzzyLevel
    case percentage

    var id: String { rawValue }

    var title: String {
        switch self {
        case .exact: return "精确计量"
        case .fuzzyLevel: return "四档余量"
        case .percentage: return "百分比"
        }
    }
}

enum MeasurementUnit: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case gram = "g"
    case kilogram = "kg"
    case milliliter = "ml"
    case liter = "l"
    case piece = "piece"
    case pack = "pack"
    case bottle = "bottle"
    case serving = "serving"

    var id: String { rawValue }

    var displaySymbol: String {
        switch self {
        case .gram: return "g"
        case .kilogram: return "kg"
        case .milliliter: return "ml"
        case .liter: return "L"
        case .piece: return "个"
        case .pack: return "袋"
        case .bottle: return "瓶"
        case .serving: return "份"
        }
    }

    var stepAmount: Double {
        switch self {
        case .gram, .milliliter: return 50
        case .kilogram, .liter: return 0.5
        case .piece, .pack, .bottle, .serving: return 1
        }
    }

    static func parseFlexible(_ raw: String) -> MeasurementUnit {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch normalized {
        case "g", "克", "gram", "grams": return .gram
        case "kg", "千克", "公斤", "kilogram": return .kilogram
        case "ml", "毫升", "milliliter": return .milliliter
        case "l", "升", "liter": return .liter
        case "piece", "个", "颗", "根", "枚", "只", "片", "块", "把": return .piece
        case "pack", "袋", "包", "盒", "桶", "罐": return .pack
        case "bottle", "瓶": return .bottle
        case "serving", "份", "碗", "盘": return .serving
        default: return .gram
        }
    }
}

enum FuzzyRemainingLevel: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case full
    case half
    case low
    case empty

    var id: String { rawValue }

    var title: String {
        switch self {
        case .full: return "充足"
        case .half: return "余半"
        case .low: return "见底"
        case .empty: return "用尽"
        }
    }

    var approximatePercent: Int {
        switch self {
        case .full: return 90
        case .half: return 50
        case .low: return 15
        case .empty: return 0
        }
    }

    var fillRatio: Double {
        switch self {
        case .full: return 1.0
        case .half: return 0.55
        case .low: return 0.22
        case .empty: return 0.0
        }
    }

    var steppedDown: FuzzyRemainingLevel {
        switch self {
        case .full: return .half
        case .half: return .low
        case .low: return .empty
        case .empty: return .empty
        }
    }
}

enum ExpirySource: String, CaseIterable, Codable, Hashable, Sendable {
    case ruleTable
    case aiEstimate
    case packageLabel
    case manual

    var title: String {
        switch self {
        case .ruleTable: return "本地规则"
        case .aiEstimate: return "AI 估算"
        case .packageLabel: return "包装标注"
        case .manual: return "手动设定"
        }
    }
}

enum ExpiryUrgency: String, CaseIterable, Hashable, Sendable, Comparable {
    case expired
    case urgent
    case soon
    case fresh
    case unknown

    private var sortRank: Int {
        switch self {
        case .expired: return 0
        case .urgent: return 1
        case .soon: return 2
        case .fresh: return 3
        case .unknown: return 4
        }
    }

    static func < (lhs: ExpiryUrgency, rhs: ExpiryUrgency) -> Bool {
        lhs.sortRank < rhs.sortRank
    }

    var title: String {
        switch self {
        case .expired: return "已过期"
        case .urgent: return "紧急消耗"
        case .soon: return "即将过期"
        case .fresh: return "状态良好"
        case .unknown: return "未设日期"
        }
    }
}

enum NutritionBasis: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case per100g
    case per100ml
    case perServing
    case perPiece

    var id: String { rawValue }

    var title: String {
        switch self {
        case .per100g: return "每 100g"
        case .per100ml: return "每 100ml"
        case .perServing: return "每份"
        case .perPiece: return "每个/袋"
        }
    }
}

enum CoverStyle: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case symbol
    case circlePhoto
    case cutoutCircle
    case cutoutBowl
    case aiDish

    var id: String { rawValue }

    var title: String {
        switch self {
        case .symbol: return "分类图标"
        case .circlePhoto: return "原图圆形"
        case .cutoutCircle: return "抠图圆形"
        case .cutoutBowl: return "碗缘抠图"
        case .aiDish: return "AI 菜式图"
        }
    }

    static var phase1Cases: [CoverStyle] {
        [.symbol, .circlePhoto, .cutoutCircle, .cutoutBowl]
    }
}

enum BowlTemplate: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case ceramicWhite = "ceramic_white"
    case matteStone = "matte_stone"
    case warmWood = "warm_wood"
    case clearGlass = "clear_glass"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ceramicWhite: return "素白陶瓷碗"
        case .matteStone: return "浅灰磨砂盘"
        case .warmWood: return "原木托盘"
        case .clearGlass: return "透明玻璃碗"
        }
    }
}

enum InventoryStatus: String, CaseIterable, Codable, Hashable, Sendable {
    case active
    case consumed
    case discarded
}

enum BarcodeSource: String, CaseIterable, Codable, Hashable, Sendable {
    case localHistory
    case mxnzp
    case customAPI
    case openFoodFacts
    case upcItemDB
    case offlineNutritionOCR
    case aiNutritionOCR
    case manual

    var title: String {
        switch self {
        case .localHistory: return "本地历史"
        case .mxnzp: return "MXNZP 国内码库"
        case .customAPI: return "自定义条码源"
        case .openFoodFacts: return "Open Food Facts"
        case .upcItemDB: return "UPCitemdb"
        case .offlineNutritionOCR: return "离线营养表识别"
        case .aiNutritionOCR: return "AI 营养表识别"
        case .manual: return "手动建档"
        }
    }
}

enum FoodCategoryGroup: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case meat
    case poultry
    case seafood
    case vegetable
    case mushroom
    case fruit
    case eggDairy
    case tofu
    case grain
    case condiment
    case oil
    case pickle
    case instantMeal
    case frozenFood
    case dryNut
    case beverage
    case leftover
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .meat: return "肉类"
        case .poultry: return "禽肉"
        case .seafood: return "鱼虾海鲜"
        case .vegetable: return "蔬菜类"
        case .mushroom: return "菌菇类"
        case .fruit: return "水果类"
        case .eggDairy: return "蛋奶类"
        case .tofu: return "豆制品"
        case .grain: return "米面杂粮"
        case .condiment: return "酱料调味"
        case .oil: return "食用油"
        case .pickle: return "泡菜咸菜"
        case .instantMeal: return "速食简餐"
        case .frozenFood: return "速冻半成品"
        case .dryNut: return "干货坚果"
        case .beverage: return "饮品茶咖"
        case .leftover: return "熟食剩菜"
        case .other: return "其他"
        }
    }

    var iconName: String {
        switch self {
        case .meat: return "fork.knife"
        case .poultry: return "bird"
        case .seafood: return "fish"
        case .vegetable: return "leaf"
        case .mushroom: return "leaf.circle"
        case .fruit: return "basket"
        case .eggDairy: return "cup.and.saucer"
        case .tofu: return "square.grid.2x2"
        case .grain: return "tray.full"
        case .condiment: return "waterbottle"
        case .oil: return "drop.fill"
        case .pickle: return "flame"
        case .instantMeal: return "takeoutbag.and.cup.and.straw"
        case .frozenFood: return "snowflake"
        case .dryNut: return "shippingbox"
        case .beverage: return "mug"
        case .leftover: return "clock"
        case .other: return "carrot"
        }
    }

    var itemKind: InventoryItemKind {
        switch self {
        case .condiment, .oil, .pickle:
            return .condiment
        case .instantMeal, .frozenFood, .beverage:
            return .instantMeal
        default:
            return .fresh
        }
    }

    var suggestedZoneType: StorageZoneType {
        switch self {
        case .meat, .poultry, .seafood:
            return .softFreeze
        case .frozenFood:
            return .frozen
        case .grain, .condiment, .oil, .instantMeal, .dryNut:
            return .pantry
        default:
            return .chilled
        }
    }

    static func defaultGroup(for kind: InventoryItemKind) -> FoodCategoryGroup {
        switch kind {
        case .fresh: return .vegetable
        case .condiment: return .condiment
        case .instantMeal: return .instantMeal
        }
    }
}

enum CookwareCategory: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case electric
    case stovetop
    case bake
    case prep
    case noCook

    var id: String { rawValue }

    var title: String {
        switch self {
        case .electric: return "厨房小家电"
        case .stovetop: return "明火锅具"
        case .bake: return "烘烤设备"
        case .prep: return "备菜电器"
        case .noCook: return "免开火"
        }
    }
}

enum RecipeSource: String, CaseIterable, Codable, Hashable, Sendable {
    case seed
    case aiGenerated
    case importedText
    case importedImage
    case importedVideo
    case manual

    var title: String {
        switch self {
        case .seed: return "内置精选"
        case .aiGenerated: return "AI 推荐"
        case .importedText: return "文案导入"
        case .importedImage: return "截图导入"
        case .importedVideo: return "视频导入"
        case .manual: return "手动创建"
        }
    }
}

enum FlavorPreference: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case any = "不限"
    case light = "清淡"
    case savory = "咸鲜"
    case sourSpicy = "酸辣"
    case rich = "重口"

    var id: String { rawValue }
}

enum DietGoal: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case fatLoss
    case balanced
    case indulgent

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fatLoss: return "减脂"
        case .balanced: return "均衡"
        case .indulgent: return "放纵"
        }
    }
}

enum InventoryMatchStrategy: String, CaseIterable, Hashable, Sendable, Identifiable {
    case expiringFirst
    case highMatch
    case randomNoInventory

    var id: String { rawValue }

    var title: String {
        switch self {
        case .expiringFirst: return "优先消耗临期"
        case .highMatch: return "库内高匹配"
        case .randomNoInventory: return "免库存随机灵感"
        }
    }

    var subtitle: String {
        switch self {
        case .expiringFirst: return "优先消化三天内临期食材"
        case .highMatch: return "尽量凑齐现有库存少补买"
        case .randomNoInventory: return "忽略库存直接推荐灵感"
        }
    }
}

enum MealStyleFilter: String, CaseIterable, Hashable, Sendable, Identifiable {
    case any = "不限"
    case cooking = "正餐烹饪"
    case instantCombo = "速食混搭"
    case riceCooker = "电饭煲一锅出"
    case noCook = "免开火快手"

    var id: String { rawValue }
}

enum PrepTimeLimit: Int, CaseIterable, Hashable, Sendable, Identifiable {
    case ten = 10
    case twenty = 20
    case forty = 40
    case unlimited = 999

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .ten: return "10 分钟内"
        case .twenty: return "20 分钟内"
        case .forty: return "40 分钟内"
        case .unlimited: return "不限时长"
        }
    }
}

enum MealSlot: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case breakfast
    case lunch
    case dinner
    case snack

    var id: String { rawValue }

    var title: String {
        switch self {
        case .breakfast: return "早餐"
        case .lunch: return "午餐"
        case .dinner: return "晚餐"
        case .snack: return "加餐"
        }
    }

    var iconName: String {
        switch self {
        case .breakfast: return "sunrise"
        case .lunch: return "sun.max"
        case .dinner: return "sunset"
        case .snack: return "cup.and.saucer"
        }
    }

    var defaultWeight: Double {
        switch self {
        case .breakfast: return 0.25
        case .lunch: return 0.40
        case .dinner: return 0.35
        case .snack: return 0.10
        }
    }

    var typicalMinuteOfDay: Int {
        switch self {
        case .breakfast: return 8 * 60
        case .lunch: return 12 * 60 + 30
        case .dinner: return 18 * 60 + 30
        case .snack: return 15 * 60 + 30
        }
    }

    static var mainMeals: [MealSlot] {
        [.breakfast, .lunch, .dinner]
    }
}

enum FastingMode: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case none
    case sixteenEight = "16:8"
    case eighteenSix = "18:6"
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "无断食"
        case .sixteenEight: return "16-8 断食"
        case .eighteenSix: return "18-6 断食"
        case .custom: return "自定义窗口"
        }
    }

    var eatingWindowMinutes: Int? {
        switch self {
        case .none, .custom: return nil
        case .sixteenEight: return 8 * 60
        case .eighteenSix: return 6 * 60
        }
    }
}

enum InventoryActivityAction: String, CaseIterable, Codable, Hashable, Sendable {
    case added
    case deducted
    case consumedAll
    case discardedExpired
    case adjusted
}
