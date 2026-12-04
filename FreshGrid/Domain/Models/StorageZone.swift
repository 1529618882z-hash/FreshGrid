import Foundation
import SwiftData

@Model
final class StorageZone {
    var id: UUID = UUID()
    var name: String = ""
    var zoneTypeRaw: String = StorageZoneType.chilled.rawValue
    var temperatureLabel: String = "4-8°C"
    var sortOrder: Int = 0
    var columnSpan: Int = 2
    var heightWeight: Double = 1.0
    var iconName: String = "refrigerator"
    var isArchived: Bool = false
    var updatedAt: Date = Date()

    @Relationship(deleteRule: .nullify, inverse: \InventoryItem.zone)
    var items: [InventoryItem]? = nil

    init(
        id: UUID = UUID(),
        name: String,
        zoneType: StorageZoneType,
        temperatureLabel: String? = nil,
        sortOrder: Int = 0,
        columnSpan: Int = 2,
        heightWeight: Double = 1.0,
        iconName: String? = nil,
        isArchived: Bool = false,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.zoneTypeRaw = zoneType.rawValue
        self.temperatureLabel = temperatureLabel ?? zoneType.defaultTemperatureLabel
        self.sortOrder = sortOrder
        self.columnSpan = max(1, min(2, columnSpan))
        self.heightWeight = heightWeight
        self.iconName = iconName ?? zoneType.defaultIconName
        self.isArchived = isArchived
        self.updatedAt = updatedAt
    }

    var zoneType: StorageZoneType {
        get { StorageZoneType(rawValue: zoneTypeRaw) ?? .chilled }
        set { zoneTypeRaw = newValue.rawValue }
    }

    var activeItems: [InventoryItem] {
        (items ?? [])
            .filter { $0.status == .active }
            .sorted { lhs, rhs in
                let lDate = lhs.expiryAt ?? .distantFuture
                let rDate = rhs.expiryAt ?? .distantFuture
                if lDate != rDate { return lDate < rDate }
                return lhs.addedAt > rhs.addedAt
            }
    }
}
