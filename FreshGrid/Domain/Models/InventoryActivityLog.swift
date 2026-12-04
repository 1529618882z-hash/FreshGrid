import Foundation
import SwiftData

@Model
final class InventoryActivityLog {
    var id: UUID = UUID()
    var itemId: UUID? = nil
    var itemNameSnapshot: String = ""
    var actionRaw: String = InventoryActivityAction.added.rawValue
    var deltaQuantity: Double? = nil
    var unitRaw: String? = nil
    var priceSnapshot: Double? = nil
    var createdAt: Date = Date()

    init(
        id: UUID = UUID(),
        itemId: UUID? = nil,
        itemNameSnapshot: String,
        action: InventoryActivityAction,
        deltaQuantity: Double? = nil,
        unit: MeasurementUnit? = nil,
        priceSnapshot: Double? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.itemId = itemId
        self.itemNameSnapshot = itemNameSnapshot
        self.actionRaw = action.rawValue
        self.deltaQuantity = deltaQuantity
        self.unitRaw = unit?.rawValue
        self.priceSnapshot = priceSnapshot
        self.createdAt = createdAt
    }

    var action: InventoryActivityAction {
        get { InventoryActivityAction(rawValue: actionRaw) ?? .adjusted }
        set { actionRaw = newValue.rawValue }
    }
}
