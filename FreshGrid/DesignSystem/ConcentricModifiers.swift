import SwiftUI

struct ContentCardModifier: ViewModifier {
    var cornerRadius: CGFloat
    var padding: CGFloat
    var fill: Color

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .background(fill, in: shape)
            .overlay(
                shape.strokeBorder(Color.appBorderSubtle, lineWidth: 1)
            )
            .containerShape(shape)
    }
}

struct ConcentricTileModifier: ViewModifier {
    var minimumRadius: CGFloat
    var fill: Color
    var showBorder: Bool

    func body(content: Content) -> some View {
        // Use a uniform continuous squircle matching outerRadius - containerPadding
        // so interior grid columns keep identical R-corners on all four sides.
        let shape = RoundedRectangle(cornerRadius: minimumRadius, style: .continuous)
        content
            .background(fill, in: shape)
            .overlay {
                if showBorder {
                    shape.strokeBorder(Color.appBorderSubtle, lineWidth: 1)
                }
            }
            .containerShape(shape)
    }
}

extension View {
    func appContentCard(
        cornerRadius: CGFloat = AppRadius.secondaryCard,
        padding: CGFloat = AppRadius.secondaryCardPadding,
        fill: Color = .appSurface
    ) -> some View {
        modifier(ContentCardModifier(cornerRadius: cornerRadius, padding: padding, fill: fill))
    }

    func appConcentricTile(
        minimumRadius: CGFloat = AppRadius.zoneTileMinimum,
        fill: Color = .appSurfaceSecondary,
        showBorder: Bool = false
    ) -> some View {
        modifier(ConcentricTileModifier(minimumRadius: minimumRadius, fill: fill, showBorder: showBorder))
    }
}
