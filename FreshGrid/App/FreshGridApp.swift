import SwiftData
import SwiftUI

@main
struct FreshGridApp: App {
    @Environment(\.scenePhase) private var scenePhase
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
                    container.cloudSyncEngine.handleAppBecameActive()
                }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        container.cloudSyncEngine.handleAppBecameActive()
                    case .background:
                        container.cloudSyncEngine.handleAppEnteredBackground()
                    default:
                        break
                    }
                }
        }
    }
}
