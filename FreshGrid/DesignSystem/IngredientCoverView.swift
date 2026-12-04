import SwiftUI
import UIKit

struct IngredientCoverView: View {
    @Environment(\.colorScheme) private var colorScheme

    var image: UIImage?
    var coverFileName: String?
    var coverStyle: CoverStyle
    var bowlTemplate: BowlTemplate
    var itemKind: InventoryItemKind
    var foodGroup: FoodCategoryGroup? = nil
    var size: CGFloat = 56
    var overlayBadgeText: String? = nil

    private var placeholderSymbol: String {
        foodGroup?.iconName ?? itemKind.defaultIconName
    }

    private var resolvedImage: UIImage? {
        if let image { return image }
        return MediaFileStore.shared.loadUIImage(named: coverFileName)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            contentLayer
                .frame(width: size, height: size)
                .clipShape(Circle())

            if let overlayBadgeText, !overlayBadgeText.isEmpty, size >= 72 {
                Text(overlayBadgeText)
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.28), in: Capsule())
                    .glassEffect(.clear, in: .capsule)
                    .padding(.bottom, 4)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var contentLayer: some View {
        switch coverStyle {
        case .symbol:
            symbolPlaceholder
        case .circlePhoto, .aiDish:
            if let uiImage = resolvedImage {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .overlay(Circle().strokeBorder(Color.appBorderSubtle, lineWidth: 0.8))
            } else {
                symbolPlaceholder
            }
        case .cutoutCircle:
            if let uiImage = resolvedImage {
                ZStack {
                    Circle()
                        .fill(colorScheme == .dark ? Color(white: 0.20) : Color(white: 0.96))
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                        .padding(size * 0.08)
                }
                .overlay(Circle().strokeBorder(Color.appBorderSubtle, lineWidth: 0.8))
            } else {
                symbolPlaceholder
            }
        case .cutoutBowl:
            ZStack {
                BowlRimBackground(template: bowlTemplate, colorScheme: colorScheme, size: size)
                if let uiImage = resolvedImage {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                        .padding(size * 0.17)
                        .shadow(color: Color.black.opacity(colorScheme == .dark ? 0.35 : 0.14), radius: size * 0.04, y: size * 0.02)
                } else {
                    Image(systemName: placeholderSymbol)
                        .font(.system(size: size * 0.32, weight: .medium))
                        .foregroundStyle(Color.appAccent)
                }
            }
        }
    }

    private var symbolPlaceholder: some View {
        ZStack {
            Circle()
                .fill(Color.appAccentSoft)
            Image(systemName: placeholderSymbol)
                .font(.system(size: size * 0.38, weight: .medium))
                .foregroundStyle(Color.appAccent)
        }
    }
}

private struct BowlRimBackground: View {
    let template: BowlTemplate
    let colorScheme: ColorScheme
    let size: CGFloat

    var body: some View {
        let rimWidth = max(4, size * 0.11)
        ZStack {
            Circle()
                .fill(innerFill)

            // Subtle inner depth shadow to mimic top-down ceramic / tray well
            Circle()
                .strokeBorder(
                    RadialGradient(
                        colors: [
                            Color.black.opacity(colorScheme == .dark ? 0.42 : 0.16),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: size * 0.26,
                        endRadius: size * 0.46
                    ),
                    lineWidth: rimWidth * 1.4
                )
                .padding(rimWidth * 0.65)

            Circle()
                .strokeBorder(rimStroke, lineWidth: rimWidth)

            Circle()
                .strokeBorder(rimHighlight, lineWidth: max(0.8, size * 0.014))
                .padding(rimWidth * 0.92)
        }
    }

    private var innerFill: Color {
        switch (template, colorScheme) {
        case (.ceramicWhite, .light): return Color(red: 0.96, green: 0.96, blue: 0.94)
        case (.ceramicWhite, .dark): return Color(red: 0.22, green: 0.23, blue: 0.22)
        case (.matteStone, .light): return Color(red: 0.87, green: 0.88, blue: 0.86)
        case (.matteStone, .dark): return Color(red: 0.17, green: 0.18, blue: 0.18)
        case (.warmWood, .light): return Color(red: 0.85, green: 0.77, blue: 0.67)
        case (.warmWood, .dark): return Color(red: 0.31, green: 0.25, blue: 0.20)
        case (.clearGlass, .light): return Color(red: 0.91, green: 0.94, blue: 0.95)
        case (.clearGlass, .dark): return Color(red: 0.16, green: 0.20, blue: 0.22)
        @unknown default: return Color.appSurfaceSecondary
        }
    }

    private var rimStroke: LinearGradient {
        let colors: [Color]
        switch (template, colorScheme) {
        case (.ceramicWhite, .light):
            colors = [Color.white, Color(white: 0.88)]
        case (.ceramicWhite, .dark):
            colors = [Color(white: 0.36), Color(white: 0.26)]
        case (.matteStone, .light):
            colors = [Color(white: 0.82), Color(white: 0.70)]
        case (.matteStone, .dark):
            colors = [Color(white: 0.30), Color(white: 0.21)]
        case (.warmWood, .light):
            colors = [Color(red: 0.74, green: 0.61, blue: 0.48), Color(red: 0.59, green: 0.46, blue: 0.34)]
        case (.warmWood, .dark):
            colors = [Color(red: 0.46, green: 0.36, blue: 0.27), Color(red: 0.32, green: 0.25, blue: 0.18)]
        case (.clearGlass, .light):
            colors = [Color.white.opacity(0.95), Color(red: 0.76, green: 0.85, blue: 0.88)]
        case (.clearGlass, .dark):
            colors = [Color(red: 0.42, green: 0.54, blue: 0.58), Color(red: 0.24, green: 0.32, blue: 0.35)]
        @unknown default:
            colors = [Color.gray.opacity(0.4), Color.gray.opacity(0.2)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var rimHighlight: Color {
        switch (template, colorScheme) {
        case (.clearGlass, _): return Color.white.opacity(0.55)
        case (_, .dark): return Color.white.opacity(0.14)
        default: return Color.black.opacity(0.08)
        }
    }
}
