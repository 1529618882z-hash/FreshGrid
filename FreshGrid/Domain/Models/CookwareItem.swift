import Foundation
import SwiftData

@Model
final class CookwareItem {
    var id: UUID = UUID()
    var code: String = ""
    var name: String = ""
    var categoryRaw: String = CookwareCategory.electric.rawValue
    var iconName: String = "frying.pan"
    var isOwned: Bool = false
    var isBuiltIn: Bool = false
    var sortOrder: Int = 0
    var updatedAt: Date = Date()

    init(
        id: UUID = UUID(),
        code: String = "",
        name: String,
        category: CookwareCategory,
        iconName: String,
        isOwned: Bool = false,
        isBuiltIn: Bool = false,
        sortOrder: Int = 0,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.code = code
        self.name = name
        self.categoryRaw = category.rawValue
        self.iconName = iconName
        self.isOwned = isOwned
        self.isBuiltIn = isBuiltIn
        self.sortOrder = sortOrder
        self.updatedAt = updatedAt
    }

    var category: CookwareCategory {
        get { CookwareCategory(rawValue: categoryRaw) ?? .electric }
        set { categoryRaw = newValue.rawValue }
    }
}
