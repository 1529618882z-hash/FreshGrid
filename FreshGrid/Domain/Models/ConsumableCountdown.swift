import Foundation

enum ConsumableCategory: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case waterFilter
    case kitchenSupply
    case appliance
    case cleaning
    case home
    case other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .waterFilter: return "净水滤芯"
        case .kitchenSupply: return "厨房日耗"
        case .appliance: return "厨电维护"
        case .cleaning: return "清洁用品"
        case .home: return "家居个护"
        case .other: return "其他"
        }
    }

    var defaultIcon: String {
        switch self {
        case .waterFilter: return "drop.fill"
        case .kitchenSupply: return "shippingbox.fill"
        case .appliance: return "fan.fill"
        case .cleaning: return "sparkles"
        case .home: return "house.fill"
        case .other: return "hourglass"
        }
    }
}

struct ConsumablePreset: Identifiable, Hashable, Sendable {
    let name: String
    let category: ConsumableCategory
    let iconName: String
    let cycleDays: Int
    let remindLeadDays: Int
    let noteHint: String

    var id: String { name }

    static let defaults: [ConsumablePreset] = [
        .init(name: "净水器 PPC 滤芯", category: .waterFilter, iconName: "drop.fill", cycleDays: 180, remindLeadDays: 14, noteHint: "前置复合滤芯"),
        .init(name: "净水器 RO 滤芯", category: .waterFilter, iconName: "drop.halffull", cycleDays: 365, remindLeadDays: 30, noteHint: "反渗透主滤芯"),
        .init(name: "冰箱除味盒", category: .appliance, iconName: "refrigerator", cycleDays: 60, remindLeadDays: 7, noteHint: "活性炭/除味盒"),
        .init(name: "百洁布海绵", category: .cleaning, iconName: "sparkles", cycleDays: 14, remindLeadDays: 2, noteHint: "厨房洗碗海绵"),
        .init(name: "抽油烟机滤网", category: .appliance, iconName: "fan.fill", cycleDays: 30, remindLeadDays: 3, noteHint: "吸油棉/防油网"),
        .init(name: "洗碗机软水盐", category: .appliance, iconName: "washer.fill", cycleDays: 45, remindLeadDays: 5, noteHint: "软水盐或亮碟剂"),
        .init(name: "厨房抹布", category: .cleaning, iconName: "leaf.fill", cycleDays: 30, remindLeadDays: 3, noteHint: "定期更换抑菌"),
        .init(name: "咖啡机除垢", category: .appliance, iconName: "cup.and.saucer.fill", cycleDays: 90, remindLeadDays: 7, noteHint: "除垢片/水路清洗"),
        .init(name: "空气净化器滤芯", category: .home, iconName: "wind", cycleDays: 180, remindLeadDays: 14, noteHint: "HEPA 复合滤网"),
        .init(name: "电动牙刷头", category: .home, iconName: "mouth.fill", cycleDays: 90, remindLeadDays: 7, noteHint: "每季度更换")
    ]
}

struct ConsumableCountdown: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var name: String
    var category: ConsumableCategory
    var iconName: String
    var cycleDays: Int
    var lastReplacedAt: Date
    var remindLeadDays: Int
    var reminderEnabled: Bool
    var replacedCount: Int
    var historyDates: [Date]
    var notes: String
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        category: ConsumableCategory = .kitchenSupply,
        iconName: String? = nil,
        cycleDays: Int = 30,
        lastReplacedAt: Date = Date(),
        remindLeadDays: Int = 3,
        reminderEnabled: Bool = true,
        replacedCount: Int = 0,
        historyDates: [Date] = [],
        notes: String = "",
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.category = category
        self.iconName = iconName ?? category.defaultIcon
        self.cycleDays = max(1, min(3650, cycleDays))
        self.lastReplacedAt = lastReplacedAt
        self.remindLeadDays = max(0, min(90, remindLeadDays))
        self.reminderEnabled = reminderEnabled
        self.replacedCount = max(0, replacedCount)
        self.historyDates = Array(historyDates.prefix(12))
        self.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        self.updatedAt = updatedAt
    }

    func dueDate(calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: lastReplacedAt)
        return calendar.date(byAdding: .day, value: max(1, cycleDays), to: start) ?? start
    }

    func daysRemaining(referenceDate: Date = Date(), calendar: Calendar = .current) -> Int {
        let today = calendar.startOfDay(for: referenceDate)
        let due = dueDate(calendar: calendar)
        return calendar.dateComponents([.day], from: today, to: due).day ?? 0
    }

    func remainingRatio(referenceDate: Date = Date(), calendar: Calendar = .current) -> Double {
        let total = Double(max(1, cycleDays))
        let left = Double(daysRemaining(referenceDate: referenceDate, calendar: calendar))
        return min(1.0, max(0.0, left / total))
    }

    func urgency(referenceDate: Date = Date(), calendar: Calendar = .current) -> ExpiryUrgency {
        let left = daysRemaining(referenceDate: referenceDate, calendar: calendar)
        if left < 0 { return .expired }
        if left <= 1 { return .urgent }
        let soonThreshold = max(3, remindLeadDays)
        if left <= soonThreshold { return .soon }
        return .fresh
    }

    func isAttentionNeeded(referenceDate: Date = Date(), calendar: Calendar = .current) -> Bool {
        let u = urgency(referenceDate: referenceDate, calendar: calendar)
        return u == .expired || u == .urgent || u == .soon
    }

    func badgeText(referenceDate: Date = Date(), calendar: Calendar = .current) -> String {
        let left = daysRemaining(referenceDate: referenceDate, calendar: calendar)
        if left < 0 { return "超期 \(-left) 天" }
        if left == 0 { return "今日更换" }
        return "剩 \(left) 天"
    }

    mutating func markReplaced(at date: Date = Date()) {
        historyDates.insert(lastReplacedAt, at: 0)
        if historyDates.count > 12 {
            historyDates = Array(historyDates.prefix(12))
        }
        lastReplacedAt = date
        replacedCount += 1
        updatedAt = Date()
    }

    @discardableResult
    mutating func undoLastReplace() -> Bool {
        guard let previous = historyDates.first else { return false }
        historyDates.removeFirst()
        lastReplacedAt = previous
        replacedCount = max(0, replacedCount - 1)
        updatedAt = Date()
        return true
    }
}

struct ConsumableCountdownStore: Sendable {
    private let fileURLOverride: URL?

    init(fileURL: URL? = nil) {
        self.fileURLOverride = fileURL
    }

    private func storageURL() -> URL? {
        if let fileURLOverride { return fileURLOverride }
        guard let base = try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ) else { return nil }
        let dir = base.appendingPathComponent("FreshGrid", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("consumables.json")
    }

    func loadAll() -> [ConsumableCountdown] {
        guard let url = storageURL(),
              let data = try? Data(contentsOf: url) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([ConsumableCountdown].self, from: data)) ?? []
    }

    func saveAll(_ items: [ConsumableCountdown]) {
        guard let url = storageURL() else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(items) else { return }
        try? data.write(to: url, options: [.atomic])
    }
}
