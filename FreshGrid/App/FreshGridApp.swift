import SwiftData
import SwiftUI

@main
struct FreshGridApp: App {
    @State private var container = AppContainer.shared

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(container)
                .modelContainer(container.modelContainer)
                .task {
                    container.syncExpiryNotifications()
                    container.syncFastingNotifications()
                    container.syncConsumableNotifications()
                }
        }
    }
}
