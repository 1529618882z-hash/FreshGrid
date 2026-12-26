import Foundation
import SwiftData

@MainActor
enum AppModelContainerFactory {
    static let schema = Schema([
        StorageZone.self,
        InventoryItem.self,
        BarcodeCatalogEntry.self,
        CookwareItem.self,
        Recipe.self,
        MealPlanEntry.self,
        UserProfileSettings.self,
        InventoryActivityLog.self
    ])

    static let shared: ModelContainer = makeContainer(inMemory: false)

    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        if inMemory {
            let config = ModelConfiguration(
                schema: schema,
                isStoredInMemoryOnly: true,
                cloudKitDatabase: .none
            )
            do {
                let container = try ModelContainer(for: schema, configurations: [config])
                SeedDataBootstrap.ensureInitialData(in: container.mainContext, includeSampleRecipes: true)
                return container
            } catch {
                fatalError("内存 SwiftData 容器初始化失败: \(error.localizedDescription)")
            }
        }

        // Prefer single Apple ID automatic private CloudKit sync; fallback to local store if entitlement/simulator unavailable
        let cloudConfig = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .automatic
        )
        if let container = try? ModelContainer(for: schema, configurations: [cloudConfig]) {
            SeedDataBootstrap.ensureInitialData(in: container.mainContext)
            return container
        }

        let localConfig = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,
            cloudKitDatabase: .none
        )
        do {
            let container = try ModelContainer(for: schema, configurations: [localConfig])
            SeedDataBootstrap.ensureInitialData(in: container.mainContext)
            return container
        } catch {
            fatalError("本地 SwiftData 容器初始化失败: \(error.localizedDescription)")
        }
    }
}
