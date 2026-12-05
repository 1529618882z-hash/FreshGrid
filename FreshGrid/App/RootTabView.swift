import SwiftUI

struct RootTabView: View {
    @Environment(AppContainer.self) private var container

    var body: some View {
        @Bindable var bindableContainer = container
        let activeTheme = container.themeColor
        TabView(selection: $bindableContainer.selectedTab) {
            Tab("冰箱", systemImage: "refrigerator", value: AppTab.fridge) {
                FridgeView()
            }
            Tab("菜谱", systemImage: "book.closed", value: AppTab.recommend) {
                RecommendView()
            }
            Tab("计划", systemImage: "calendar", value: AppTab.plan) {
                PlanView()
            }
            Tab("厨房", systemImage: "frying.pan", value: AppTab.kitchen) {
                KitchenView()
            }
            Tab(value: AppTab.search, role: .search) {
                GlobalSearchView()
            }
        }
        .tint(activeTheme.accentColor)
        .id(activeTheme.rawValue)
        .tabBarMinimizeBehavior(.onScrollDown)
    }
}
