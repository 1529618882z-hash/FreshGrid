import os
import SwiftUI
import UIKit

enum AppThemeColor: String, CaseIterable, Codable, Hashable, Sendable, Identifiable {
    case sage
    case celadonBlue
    case terracotta
    case oatCamel
    case mistPlum
    case roseClay
    case graphite

    private static let storageKey = "freshgrid.ui.themeColor"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sage: return "鼠尾草绿"
        case .celadonBlue: return "雾岚青蓝"
        case .terracotta: return "暖陶赤褐"
        case .oatCamel: return "燕麦焦糖"
        case .mistPlum: return "烟紫藤灰"
        case .roseClay: return "豆沙蔷薇"
        case .graphite: return "静谧石墨"
        }
    }

    var lightHex: UInt32 {
        switch self {
        case .sage: return 0x5F7A61
        case .celadonBlue: return 0x4E6E81
        case .terracotta: return 0xA6634B
        case .oatCamel: return 0x8C6F4C
        case .mistPlum: return 0x6F5F7D
        case .roseClay: return 0x9C6268
        case .graphite: return 0x3E4340
        }
    }

    var darkHex: UInt32 {
        switch self {
        case .sage: return 0x84A586
        case .celadonBlue: return 0x7CA0B5
        case .terracotta: return 0xC8846B
        case .oatCamel: return 0xB89972
        case .mistPlum: return 0x9786A8
        case .roseClay: return 0xBE848A
        case .graphite: return 0x6A736E
        }
    }

    var accentColor: Color {
        Color(uiColor: UIColor { traits in
            self.uiColor(for: traits, alpha: 1.0)
        })
    }

    var softColor: Color {
        Color(uiColor: UIColor { traits in
            let alpha: CGFloat = traits.userInterfaceStyle == .dark ? 0.20 : 0.14
            return self.uiColor(for: traits, alpha: alpha)
        })
    }

    func uiColor(for traits: UITraitCollection, alpha: CGFloat = 1.0) -> UIColor {
        let hex = traits.userInterfaceStyle == .dark ? darkHex : lightHex
        return UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255.0,
            green: CGFloat((hex >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hex & 0xFF) / 255.0,
            alpha: alpha
        )
    }

    static func loadPersisted() -> AppThemeColor {
        guard let raw = UserDefaults.standard.string(forKey: storageKey),
              let parsed = AppThemeColor(rawValue: raw) else {
            return .sage
        }
        return parsed
    }

    static func savePersisted(_ theme: AppThemeColor) {
        UserDefaults.standard.set(theme.rawValue, forKey: storageKey)
        ActiveThemeRegistry.set(theme)
    }
}

enum ActiveThemeRegistry {
    private static let lock = OSAllocatedUnfairLock<AppThemeColor>(initialState: AppThemeColor.loadPersisted())

    static func current() -> AppThemeColor {
        lock.withLock { $0 }
    }

    static func set(_ theme: AppThemeColor) {
        lock.withLock { $0 = theme }
    }
}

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

    static var appAccent: Color {
        ActiveThemeRegistry.current().accentColor
    }

    static var appAccentSoft: Color {
        ActiveThemeRegistry.current().softColor
    }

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
