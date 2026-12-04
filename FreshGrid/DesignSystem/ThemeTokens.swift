import SwiftUI
import UIKit

enum AppRadius {
    static let zoneCard: CGFloat = 28
    static let zoneCardPadding: CGFloat = 14
    static let zoneTileMinimum: CGFloat = 14

    static let secondaryCard: CGFloat = 22
    static let secondaryCardPadding: CGFloat = 12
    static let secondaryInnerMinimum: CGFloat = 10

    static let compactCard: CGFloat = 16
    static let compactPadding: CGFloat = 8
    static let compactInnerMinimum: CGFloat = 8
}

enum AppSpacing {
    static let screenHorizontal: CGFloat = 16
    static let sectionGap: CGFloat = 14
    static let zoneGridGap: CGFloat = 12
    static let tileGridGap: CGFloat = 10
    static let minTapTarget: CGFloat = 44
}

extension Color {
    static let appCanvas = adaptiveColor(light: 0xF5F6F4, dark: 0x0E100E)
    static let appSurface = adaptiveColor(light: 0xFFFFFF, dark: 0x181B18)
    static let appSurfaceSecondary = adaptiveColor(light: 0xECEFEA, dark: 0x232723)
    static let appBorderSubtle = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(white: 1.0, alpha: 0.09)
            : UIColor(white: 0.0, alpha: 0.06)
    })

    static let appAccent = adaptiveColor(light: 0x5F7A61, dark: 0x84A586)
    static let appAccentSoft = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 132 / 255, green: 165 / 255, blue: 134 / 255, alpha: 0.20)
            : UIColor(red: 95 / 255, green: 122 / 255, blue: 97 / 255, alpha: 0.14)
    })

    static let statusFresh = adaptiveColor(light: 0x4F8A5B, dark: 0x74B481)
    static let statusSoon = adaptiveColor(light: 0xC88A1E, dark: 0xE4AD45)
    static let statusUrgent = adaptiveColor(light: 0xC94A3F, dark: 0xE66E63)

    static let zoneChilledTint = adaptiveColor(light: 0x4E7FA3, dark: 0x77A9CE)
    static let zoneSoftFreezeTint = adaptiveColor(light: 0x3B8B8C, dark: 0x64B5B6)
    static let zoneFrozenTint = adaptiveColor(light: 0x5C6FA8, dark: 0x889BD3)
    static let zonePantryTint = adaptiveColor(light: 0x9E7B56, dark: 0xC5A27B)

    static func forZoneType(_ type: StorageZoneType) -> Color {
        switch type {
        case .chilled: return .zoneChilledTint
        case .softFreeze: return .zoneSoftFreezeTint
        case .frozen: return .zoneFrozenTint
        case .pantry: return .zonePantryTint
        }
    }

    static func forUrgency(_ urgency: ExpiryUrgency) -> Color {
        switch urgency {
        case .expired, .urgent: return .statusUrgent
        case .soon: return .statusSoon
        case .fresh: return .statusFresh
        case .unknown: return .secondary
        }
    }

    private static func adaptiveColor(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            return UIColor(red: r, green: g, blue: b, alpha: 1.0)
        })
    }
}
