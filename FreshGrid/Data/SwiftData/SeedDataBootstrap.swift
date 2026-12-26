import Foundation
import SwiftData

enum SeedResourceLoader {
    static func loadShelfLifeRules(bundle: Bundle = .main) -> [ShelfLifeRule] {
        guard let url = locate(resource: "ShelfLifeRules", ext: "json", bundle: bundle),
              let data = try? Data(contentsOf: url),
              let rules = try? JSONDecoder().decode([ShelfLifeRule].self, from: data) else {
            return []
        }
        return rules
    }

    static func loadSeedRecipes(bundle: Bundle = .main) -> [SeedRecipeDTO] {
        guard let url = locate(resource: "SeedRecipes", ext: "json", bundle: bundle),
              let data = try? Data(contentsOf: url),
              let recipes = try? JSONDecoder().decode([SeedRecipeDTO].self, from: data) else {
            return []
        }
        return recipes
    }

    private static func locate(resource: String, ext: String, bundle: Bundle) -> URL? {
        if let nested = bundle.url(forResource: resource, withExtension: ext, subdirectory: "Seed") {
            return nested
        }
        return bundle.url(forResource: resource, withExtension: ext)
    }
}

@MainActor
enum SeedDataBootstrap {
    struct BuiltInCookwareSpec {
        let code: String
        let name: String
        let category: CookwareCategory
        let icon: String
        let defaultOwned: Bool
    }

    static let defaultCookwareSpecs: [BuiltInCookwareSpec] = [
        .init(code: "rice_cooker", name: "电饭煲", category: .electric, icon: "cooktop", defaultOwned: true),
        .init(code: "steamer", name: "电蒸锅", category: .electric, icon: "humidifier.and.droplets", defaultOwned: true),
        .init(code: "wok", name: "炒锅", category: .stovetop, icon: "frying.pan", defaultOwned: true),
        .init(code: "nonstick_pan", name: "平底不粘锅", category: .stovetop, icon: "frying.pan.fill", defaultOwned: true),
        .init(code: "soup_pot", name: "汤锅/奶锅", category: .stovetop, icon: "mug", defaultOwned: true),
        .init(code: "air_fryer", name: "空气炸锅", category: .bake, icon: "wind", defaultOwned: false),
        .init(code: "microwave", name: "微波炉", category: .electric, icon: "microwave", defaultOwned: true),
        .init(code: "oven", name: "烤箱", category: .bake, icon: "oven", defaultOwned: false),
        .init(code: "induction", name: "电磁炉", category: .stovetop, icon: "flame", defaultOwned: false),
        .init(code: "blender", name: "破壁机", category: .prep, icon: "blender", defaultOwned: false),
        .init(code: "health_pot", name: "养生壶", category: .electric, icon: "waterbottle", defaultOwned: false),
        .init(code: "no_cook", name: "免开火工具", category: .noCook, icon: "fork.knife", defaultOwned: true)
    ]

    static func cookwareDisplayName(for code: String) -> String {
        defaultCookwareSpecs.first(where: { $0.code == code })?.name ?? code
    }

    static func cookwareIconName(for code: String) -> String {
        defaultCookwareSpecs.first(where: { $0.code == code })?.icon ?? "frying.pan"
    }

    static func ensureInitialData(in context: ModelContext, bundle: Bundle = .main, includeSampleRecipes: Bool = false) {
        ensureDefaultZones(in: context)
        ensureDefaultCookware(in: context)
        // Production libraries belong to the user. A missing recipe can be a synced deletion.
        if includeSampleRecipes {
            ensureSeedRecipes(in: context, bundle: bundle)
        }
        ensureDefaultSettings(in: context)
        try? context.save()
    }

    private static func ensureDefaultZones(in context: ModelContext) {
        let existingCount = (try? context.fetchCount(FetchDescriptor<StorageZone>())) ?? 0
        guard existingCount == 0 else { return }

        let defaults: [StorageZone] = [
            StorageZone(name: "冷藏区", zoneType: .chilled, temperatureLabel: "4-8°C", sortOrder: 0, columnSpan: 2, heightWeight: 1.4, iconName: "refrigerator"),
            StorageZone(name: "半冷藏区", zoneType: .softFreeze, temperatureLabel: "0-4°C", sortOrder: 1, columnSpan: 1, heightWeight: 1.0, iconName: "thermometer.low"),
            StorageZone(name: "急冻区", zoneType: .frozen, temperatureLabel: "-18°C", sortOrder: 2, columnSpan: 1, heightWeight: 1.0, iconName: "snowflake"),
            StorageZone(name: "常温橱柜", zoneType: .pantry, temperatureLabel: "常温", sortOrder: 3, columnSpan: 2, heightWeight: 1.0, iconName: "cabinet")
        ]
        defaults.forEach { context.insert($0) }
    }

    private static func ensureDefaultCookware(in context: ModelContext) {
        let existing = (try? context.fetch(FetchDescriptor<CookwareItem>())) ?? []
        let existingCodes = Set(existing.map(\.code))
        for (index, spec) in defaultCookwareSpecs.enumerated() where !existingCodes.contains(spec.code) {
            context.insert(
                CookwareItem(
                    code: spec.code,
                    name: spec.name,
                    category: spec.category,
                    iconName: spec.icon,
                    isOwned: spec.defaultOwned,
                    isBuiltIn: true,
                    sortOrder: index
                )
            )
        }
    }

    private static func ensureSeedRecipes(in context: ModelContext, bundle: Bundle) {
        let seedRaw = RecipeSource.seed.rawValue
        let existing = (try? context.fetch(FetchDescriptor<Recipe>(predicate: #Predicate { $0.sourceRaw == seedRaw }))) ?? []
        let existingTitles = Set(existing.map(\.title))
        let dtos = SeedResourceLoader.loadSeedRecipes(bundle: bundle)
        for dto in dtos where !existingTitles.contains(dto.title) {
            let recipe = Recipe(
                title: dto.title,
                summary: dto.summary,
                source: .seed,
                baseServings: dto.baseServings,
                prepMinutes: dto.prepMinutes,
                flavorTags: dto.flavorTags,
                goalTags: dto.goalTags,
                includesInstantFood: dto.includesInstantFood,
                requiredCookwareCodes: dto.requiredCookwareCodes,
                ingredients: dto.ingredients,
                steps: dto.steps,
                perServingNutrition: NutritionSnapshot(
                    kcal: dto.perServingKcal,
                    proteinG: dto.perServingProteinG,
                    carbsG: dto.perServingCarbsG,
                    fatG: dto.perServingFatG
                )
            )
            context.insert(recipe)
        }
    }

    private static func ensureDefaultSettings(in context: ModelContext) {
        let existingCount = (try? context.fetchCount(FetchDescriptor<UserProfileSettings>())) ?? 0
        guard existingCount == 0 else { return }
        context.insert(UserProfileSettings())
    }
}
