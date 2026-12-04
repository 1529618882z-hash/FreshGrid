import Foundation
import SwiftData

@Model
final class Recipe {
    var id: UUID = UUID()
    var title: String = ""
    var summary: String = ""
    var sourceRaw: String = RecipeSource.seed.rawValue
    var baseServings: Int = 1
    var prepMinutes: Int = 15
    var flavorTagsJSON: String = "[]"
    var goalTagsJSON: String = "[]"
    var includesInstantFood: Bool = false
    var requiredCookwareCodesJSON: String = "[]"
    var ingredientsJSON: String = "[]"
    var stepsJSON: String = "[]"
    var qualityStandardsJSON: String = ""
    var perServingKcal: Double = 0
    var perServingProteinG: Double = 0
    var perServingCarbsG: Double = 0
    var perServingFatG: Double = 0
    var coverFileName: String? = nil
    var isFavorite: Bool = false
    var cookedCount: Int = 0
    var folderName: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(
        id: UUID = UUID(),
        title: String,
        summary: String,
        source: RecipeSource = .seed,
        baseServings: Int = 1,
        prepMinutes: Int = 15,
        flavorTags: [String] = [],
        goalTags: [String] = [],
        includesInstantFood: Bool = false,
        requiredCookwareCodes: [String] = [],
        ingredients: [RecipeIngredient] = [],
        steps: [RecipeStep] = [],
        qualityStandards: RecipeQualityStandards? = nil,
        perServingNutrition: NutritionSnapshot = .zero,
        coverFileName: String? = nil,
        isFavorite: Bool = false,
        cookedCount: Int = 0,
        folderName: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.sourceRaw = source.rawValue
        self.baseServings = max(1, baseServings)
        self.prepMinutes = max(1, prepMinutes)
        self.flavorTagsJSON = JSONStringCodec.encode(flavorTags)
        self.goalTagsJSON = JSONStringCodec.encode(goalTags)
        self.includesInstantFood = includesInstantFood
        self.requiredCookwareCodesJSON = JSONStringCodec.encode(requiredCookwareCodes)
        self.ingredientsJSON = JSONStringCodec.encode(ingredients)
        self.stepsJSON = JSONStringCodec.encode(steps)
        if let qualityStandards, !qualityStandards.isEmpty {
            self.qualityStandardsJSON = JSONStringCodec.encode(qualityStandards, fallback: "")
        } else {
            self.qualityStandardsJSON = ""
        }
        self.perServingKcal = max(0, perServingNutrition.kcal)
        self.perServingProteinG = max(0, perServingNutrition.proteinG)
        self.perServingCarbsG = max(0, perServingNutrition.carbsG)
        self.perServingFatG = max(0, perServingNutrition.fatG)
        self.coverFileName = coverFileName
        self.isFavorite = isFavorite
        self.cookedCount = cookedCount
        self.folderName = folderName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var source: RecipeSource {
        get { RecipeSource(rawValue: sourceRaw) ?? .seed }
        set { sourceRaw = newValue.rawValue }
    }

    var flavorTags: [String] {
        get { JSONStringCodec.decode([String].self, from: flavorTagsJSON, fallback: []) }
        set { flavorTagsJSON = JSONStringCodec.encode(newValue) }
    }

    var goalTags: [String] {
        get { JSONStringCodec.decode([String].self, from: goalTagsJSON, fallback: []) }
        set { goalTagsJSON = JSONStringCodec.encode(newValue) }
    }

    var requiredCookwareCodes: [String] {
        get { JSONStringCodec.decode([String].self, from: requiredCookwareCodesJSON, fallback: []) }
        set { requiredCookwareCodesJSON = JSONStringCodec.encode(newValue) }
    }

    var ingredients: [RecipeIngredient] {
        get { JSONStringCodec.decode([RecipeIngredient].self, from: ingredientsJSON, fallback: []) }
        set { ingredientsJSON = JSONStringCodec.encode(newValue) }
    }

    var steps: [RecipeStep] {
        get { JSONStringCodec.decode([RecipeStep].self, from: stepsJSON, fallback: []) }
        set { stepsJSON = JSONStringCodec.encode(newValue) }
    }

    var qualityStandards: RecipeQualityStandards? {
        get {
            guard !qualityStandardsJSON.isEmpty,
                  let data = qualityStandardsJSON.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode(RecipeQualityStandards.self, from: data),
                  !decoded.isEmpty else {
                return nil
            }
            return decoded
        }
        set {
            if let value = newValue, !value.isEmpty {
                qualityStandardsJSON = JSONStringCodec.encode(value, fallback: "")
            } else {
                qualityStandardsJSON = ""
            }
        }
    }

    var perServingNutrition: NutritionSnapshot {
        NutritionSnapshot(
            kcal: perServingKcal,
            proteinG: perServingProteinG,
            carbsG: perServingCarbsG,
            fatG: perServingFatG
        )
    }

    func makeSnapshot(matchReason: String? = nil) -> RecipeSnapshot {
        RecipeSnapshot(
            id: id,
            title: title,
            summary: summary,
            source: source,
            baseServings: baseServings,
            prepMinutes: prepMinutes,
            flavorTags: flavorTags,
            goalTags: goalTags,
            includesInstantFood: includesInstantFood,
            requiredCookwareCodes: requiredCookwareCodes,
            ingredients: ingredients,
            steps: steps,
            qualityStandards: qualityStandards,
            perServingNutrition: perServingNutrition,
            isFavorite: isFavorite,
            cookedCount: cookedCount,
            matchReason: matchReason,
            folderName: folderName
        )
    }
}
