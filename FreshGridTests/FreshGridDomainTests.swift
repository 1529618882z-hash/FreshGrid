import Foundation
import Testing
@testable import FreshGrid

struct FreshGridDomainTests {

    // MARK: - ShelfLifeCalculator

    @Test func urgencyClassificationBoundaries() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let today = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 10))!

        let yesterday = calendar.date(byAdding: .day, value: -1, to: today)!
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let inThreeDays = calendar.date(byAdding: .day, value: 3, to: today)!
        let inFiveDays = calendar.date(byAdding: .day, value: 5, to: today)!

        #expect(ShelfLifeCalculator.urgency(expiryAt: nil, referenceDate: today, calendar: calendar) == .unknown)
        #expect(ShelfLifeCalculator.urgency(expiryAt: yesterday, referenceDate: today, calendar: calendar) == .expired)
        #expect(ShelfLifeCalculator.urgency(expiryAt: today, referenceDate: today, calendar: calendar) == .urgent)
        #expect(ShelfLifeCalculator.urgency(expiryAt: tomorrow, referenceDate: today, calendar: calendar) == .urgent)
        #expect(ShelfLifeCalculator.urgency(expiryAt: inThreeDays, referenceDate: today, calendar: calendar) == .soon)
        #expect(ShelfLifeCalculator.urgency(expiryAt: inFiveDays, referenceDate: today, calendar: calendar) == .fresh)
    }

    @Test func shelfLifeRuleMatchesZoneAndOpenedState() {
        let rules = [
            ShelfLifeRule(
                categoryTag: "chickenBreast",
                displayName: "鸡胸肉禽肉",
                keywords: ["鸡胸肉", "鸡腿"],
                defaultKind: "fresh",
                chilledUnopened: 2,
                chilledOpened: 1,
                softFreezeUnopened: 5,
                softFreezeOpened: 3,
                frozenUnopened: 180,
                frozenOpened: 90,
                pantryUnopened: 1,
                pantryOpened: 1,
                defaultKcalPer100g: 118,
                defaultProteinPer100g: 23.5,
                defaultCarbsPer100g: 0.5,
                defaultFatPer100g: 2.1
            )
        ]

        let chilled = ShelfLifeCalculator.suggestedDays(
            name: "冷鲜鸡胸肉",
            itemKind: .fresh,
            zoneType: .chilled,
            isOpened: false,
            rules: rules
        )
        let softFreezeOpened = ShelfLifeCalculator.suggestedDays(
            name: "冷鲜鸡胸肉",
            itemKind: .fresh,
            zoneType: .softFreeze,
            isOpened: true,
            rules: rules
        )
        let frozen = ShelfLifeCalculator.suggestedDays(
            name: "冷鲜鸡胸肉",
            itemKind: .fresh,
            zoneType: .frozen,
            isOpened: false,
            rules: rules
        )

        #expect(chilled.days == 2)
        #expect(softFreezeOpened.days == 3)
        #expect(frozen.days == 180)
    }

    // MARK: - NutritionBudgetCalculator

    @Test func skippingBreakfastRedistributesAcrossLunchAndDinner() {
        let target = NutritionSnapshot(kcal: 1500, proteinG: 120, carbsG: 150, fatG: 45)
        let inputs: [NutritionBudgetCalculator.SlotInput] = [
            .init(slot: .breakfast, isSkipped: true, isCompleted: false, loggedNutrition: .zero),
            .init(slot: .lunch, isSkipped: false, isCompleted: false, loggedNutrition: .zero),
            .init(slot: .dinner, isSkipped: false, isCompleted: false, loggedNutrition: .zero),
            .init(slot: .snack, isSkipped: true, isCompleted: false, loggedNutrition: .zero)
        ]

        let budgets = NutritionBudgetCalculator.allocateBudgets(dailyTarget: target, slots: inputs)
        let breakfast = budgets.first(where: { $0.slot == .breakfast })!
        let lunch = budgets.first(where: { $0.slot == .lunch })!
        let dinner = budgets.first(where: { $0.slot == .dinner })!

        #expect(breakfast.allocatedBudget.kcal == 0)
        // Lunch weight 0.40 / 0.75 = 800, dinner weight 0.35 / 0.75 = 700
        #expect(abs(lunch.allocatedBudget.kcal - 800) < 0.01)
        #expect(abs(dinner.allocatedBudget.kcal - 700) < 0.01)
        #expect(abs((lunch.allocatedBudget.proteinG + dinner.allocatedBudget.proteinG) - 120) < 0.01)
    }

    @Test func skippingAllMealsDoesNotProduceNaN() {
        let target = NutritionSnapshot(kcal: 1600, proteinG: 100, carbsG: 160, fatG: 55)
        let inputs = MealSlot.allCases.map {
            NutritionBudgetCalculator.SlotInput(slot: $0, isSkipped: true, isCompleted: false, loggedNutrition: .zero)
        }

        let budgets = NutritionBudgetCalculator.allocateBudgets(dailyTarget: target, slots: inputs)
        for budget in budgets {
            #expect(!budget.allocatedBudget.kcal.isNaN)
            #expect(budget.allocatedBudget.kcal == 0)
        }
    }

    @Test func fasting168WindowStatusAndOvernightWrap() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let noonThirty = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 12, minute: 30))!
        let morningNine = calendar.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 9, minute: 0))!

        // 12:00 (720) - 20:00 (1200)
        let inside = NutritionBudgetCalculator.fastingStatus(mode: .sixteenEight, startMinute: 720, endMinute: 1200, at: noonThirty, calendar: calendar)
        #expect(inside.isEatingWindow == true)
        #expect(inside.minutesUntilTransition == 450)

        let outside = NutritionBudgetCalculator.fastingStatus(mode: .sixteenEight, startMinute: 720, endMinute: 1200, at: morningNine, calendar: calendar)
        #expect(outside.isEatingWindow == false)
        #expect(outside.minutesUntilTransition == 180)

        let suggested = NutritionBudgetCalculator.suggestedSkippedSlots(mode: .sixteenEight, startMinute: 720, endMinute: 1200)
        #expect(suggested.contains(.breakfast))
        #expect(!suggested.contains(.lunch))
        #expect(!suggested.contains(.dinner))
    }

    // MARK: - RecipeMatcher

    @Test func cookwareHardFilterAndExpiringPriority() {
        let expiringTomato = makeSnapshot(name: "西红柿", daysLeft: 1, urgency: .urgent)
        let freshEgg = makeSnapshot(name: "鸡蛋", daysLeft: 12, urgency: .fresh)
        let freshBeef = makeSnapshot(name: "牛肉", daysLeft: 5, urgency: .fresh)

        let tomatoEgg = makeRecipe(
            title: "番茄炒蛋",
            cookware: ["wok"],
            ingredients: ["番茄", "鸡蛋"]
        )
        let airFryerBeef = makeRecipe(
            title: "空气炸锅烤牛肉",
            cookware: ["air_fryer"],
            ingredients: ["牛肉"]
        )
        let panBeef = makeRecipe(
            title: "煎牛肉",
            cookware: ["wok"],
            ingredients: ["牛肉"]
        )

        var filter = RecommendationFilter()
        filter.strategy = .expiringFirst
        filter.restrictToOwnedCookware = true

        let results = RecipeMatcher.match(
            recipes: [airFryerBeef, panBeef, tomatoEgg],
            inventory: [expiringTomato, freshEgg, freshBeef],
            ownedCookwareCodes: ["wok"],
            filter: filter
        )

        #expect(results.count == 2)
        #expect(results.first?.recipe.title == "番茄炒蛋")
        #expect(results.first?.expiringMatchedNames.contains("西红柿") == true)
    }

    @Test func unitConversionAndDeductionCandidates() {
        #expect(abs(RecipeMatcher.convertAmount(amount: 500, from: .gram, to: .kilogram) - 0.5) < 0.0001)
        #expect(abs(RecipeMatcher.convertAmount(amount: 0.25, from: .liter, to: .milliliter) - 250) < 0.0001)

        let chicken = InventoryItemSnapshot(
            id: UUID(),
            name: "鸡胸肉",
            brand: nil,
            itemKind: .fresh,
            categoryTag: "chickenBreast",
            zoneName: "半冷藏区",
            zoneType: .softFreeze,
            measureMode: .exact,
            quantity: 0.5,
            unit: .kilogram,
            fuzzyLevel: .full,
            remainingPercent: 100,
            isOpened: false,
            expiryAt: nil,
            daysRemaining: 3,
            urgency: .soon,
            nutrition: .zero,
            nutritionBasis: .per100g
        )
        let soySauce = InventoryItemSnapshot(
            id: UUID(),
            name: "生抽",
            brand: nil,
            itemKind: .condiment,
            categoryTag: "soySauce",
            zoneName: "常温橱柜",
            zoneType: .pantry,
            measureMode: .fuzzyLevel,
            quantity: 1,
            unit: .bottle,
            fuzzyLevel: .full,
            remainingPercent: 90,
            isOpened: true,
            expiryAt: nil,
            daysRemaining: 90,
            urgency: .fresh,
            nutrition: .zero,
            nutritionBasis: .per100ml
        )

        let recipe = RecipeSnapshot(
            id: UUID(),
            title: "嫩煎鸡胸",
            summary: "",
            source: .seed,
            baseServings: 1,
            prepMinutes: 12,
            flavorTags: ["咸鲜"],
            goalTags: ["减脂"],
            includesInstantFood: false,
            requiredCookwareCodes: ["nonstick_pan"],
            ingredients: [
                RecipeIngredient(name: "鸡胸肉", amount: 150, unit: "g", isOptional: false, isPantrySeasoning: false),
                RecipeIngredient(name: "生抽", amount: 15, unit: "ml", isOptional: false, isPantrySeasoning: true)
            ],
            steps: [],
            perServingNutrition: NutritionSnapshot(kcal: 250, proteinG: 35, carbsG: 2, fatG: 8),
            isFavorite: false,
            cookedCount: 0,
            matchReason: nil
        )

        let candidates = RecipeMatcher.buildDeductionCandidates(recipe: recipe, servings: 2, inventory: [chicken, soySauce])
        let chickenCand = candidates.first(where: { $0.itemName == "鸡胸肉" })!
        let sauceCand = candidates.first(where: { $0.itemName == "生抽" })!

        #expect(abs(chickenCand.suggestedDeduction - 0.3) < 0.001)
        #expect(chickenCand.isSelected == true)
        #expect(sauceCand.targetFuzzyLevel == .full)
        #expect(sauceCand.isSelected == false)
    }

    // MARK: - JSONPayloadCleaner

    @Test func stripsMarkdownCodeFence() {
        let raw = """
        好的，以下是识别结果：
        ```json
        {"days": 7}
        ```
        请查收。
        """
        #expect(JSONPayloadCleaner.extractJSONString(from: raw) == "{\"days\": 7}")
    }

    // MARK: - In-Memory SwiftData Repository Transaction

    @Test @MainActor func repositoryDeductionAndExhaustionTransition() throws {
        let modelContainer = AppModelContainerFactory.makeContainer(inMemory: true)
        let repo = SwiftDataInventoryRepository(context: modelContainer.mainContext)
        let zones = try repo.fetchZones()
        #expect(zones.count == 4)

        let item = InventoryItem(
            name: "鸡蛋",
            itemKind: .fresh,
            zone: zones.first,
            measureMode: .exact,
            quantity: 2,
            unit: .piece
        )
        try repo.addItem(item)
        #expect((try repo.fetchActiveItems()).count == 1)

        let candidate = DeductionCandidate(
            itemId: item.id,
            itemName: "鸡蛋",
            ingredientName: "鸡蛋",
            measureMode: .exact,
            currentQuantity: 2,
            unit: .piece,
            suggestedDeduction: 2,
            currentFuzzyLevel: .full,
            targetFuzzyLevel: .empty,
            currentPercent: 100,
            targetPercent: 0,
            isSelected: true
        )
        try repo.applyDeductions([candidate])

        #expect((try repo.fetchActiveItems()).isEmpty)
        let refreshed = try repo.fetchItem(id: item.id)
        #expect(refreshed?.status == .consumed)
        #expect(refreshed?.quantity == 0)
    }

    @Test func localRecipeTextParserExtractsStructureAndTimers() {
        let rules = [
            ShelfLifeRule(
                categoryTag: "tomato",
                displayName: "番茄",
                keywords: ["番茄", "西红柿"],
                defaultKind: "fresh",
                foodGroup: "vegetable",
                chilledUnopened: 7,
                chilledOpened: 3,
                softFreezeUnopened: 8,
                softFreezeOpened: 4,
                frozenUnopened: 90,
                frozenOpened: 45,
                pantryUnopened: 4,
                pantryOpened: 2,
                defaultKcalPer100g: 18,
                defaultProteinPer100g: 0.9,
                defaultCarbsPer100g: 3.9,
                defaultFatPer100g: 0.2,
                defaultUnitHint: "g",
                gramsPerPiece: 180
            ),
            ShelfLifeRule(
                categoryTag: "beefTenderloin",
                displayName: "牛里脊",
                keywords: ["牛里脊"],
                defaultKind: "fresh",
                foodGroup: "meat",
                chilledUnopened: 3,
                chilledOpened: 2,
                softFreezeUnopened: 6,
                softFreezeOpened: 3,
                frozenUnopened: 180,
                frozenOpened: 90,
                pantryUnopened: 1,
                pantryOpened: 1,
                defaultKcalPer100g: 107,
                defaultProteinPer100g: 21.5,
                defaultCarbsPer100g: 0.2,
                defaultFatPer100g: 2.3,
                defaultUnitHint: "g",
                gramsPerPiece: nil
            )
        ]

        let raw = """
        电饭煲番茄牛肉
        2人份，耗时约25分钟
        食材：
        牛里脊 200g
        番茄 2个
        盐适量
        步骤：
        1. 牛里脊切片腌制10分钟。
        2. 放入电饭煲焖15分钟出锅。
        """

        let parsed = LocalRecipeTextParser.parse(rawText: raw, rules: rules)
        #expect(parsed.title == "电饭煲番茄牛肉")
        #expect(parsed.baseServings == 2)
        #expect(parsed.prepMinutes == 25)
        #expect(parsed.requiredCookwareCodes.contains("rice_cooker"))
        #expect(parsed.ingredients.count == 3)
        #expect(parsed.steps.count == 2)
        #expect(parsed.steps[0].timerSeconds == 600)
        #expect(parsed.steps[1].timerSeconds == 900)
        #expect(parsed.perServingNutrition.kcal > 100)
        #expect(parsed.perServingNutrition.proteinG >= 20)
    }

    @Test func offlineNutritionOCRConvertsKJToKcal() {
        let sample = """
        营养成分表
        项目 每100ml NRV%
        能量 180千焦 2%
        蛋白质 3.4克 6%
        脂肪 3.3g 6%
        碳水化合物 4.9g 2%
        """
        let result = OfflineNutritionOCRService.parseNutritionText(sample)
        #expect(result.basis == .per100ml)
        #expect(result.matchedFieldCount == 4)
        #expect(abs(result.nutrition.kcal - 43) <= 1)
        #expect(abs(result.nutrition.proteinG - 3.4) < 0.01)
        #expect(abs(result.nutrition.fatG - 3.3) < 0.01)
        #expect(abs(result.nutrition.carbsG - 4.9) < 0.01)
    }

    @Test func foodSuggestionsPrioritizeExactOverGeneric() {
        let generic = ShelfLifeRule(
            categoryTag: "beefGeneric", displayName: "牛肉", keywords: ["牛肉"],
            defaultKind: "fresh", foodGroup: "meat",
            chilledUnopened: 3, chilledOpened: 2, softFreezeUnopened: 6, softFreezeOpened: 3,
            frozenUnopened: 180, frozenOpened: 90, pantryUnopened: 1, pantryOpened: 1,
            defaultKcalPer100g: 125, defaultProteinPer100g: 20, defaultCarbsPer100g: 0.5, defaultFatPer100g: 4
        )
        let brisket = ShelfLifeRule(
            categoryTag: "beefBrisket", displayName: "牛腩", keywords: ["牛腩"],
            defaultKind: "fresh", foodGroup: "meat",
            chilledUnopened: 3, chilledOpened: 2, softFreezeUnopened: 6, softFreezeOpened: 3,
            frozenUnopened: 180, frozenOpened: 90, pantryUnopened: 1, pantryOpened: 1,
            defaultKcalPer100g: 198, defaultProteinPer100g: 17.8, defaultCarbsPer100g: 0.4, defaultFatPer100g: 13.9
        )
        let matched = ShelfLifeCalculator.matchRule(name: "新鲜牛腩块", rules: [generic, brisket])
        #expect(matched?.categoryTag == "beefBrisket")

        let suggestions = ShelfLifeCalculator.searchSuggestions(query: "牛", rules: [generic, brisket])
        #expect(suggestions.count == 2)
    }

    @Test @MainActor func recipeRepositoryUpsertAndDelete() throws {
        let modelContainer = AppModelContainerFactory.makeContainer(inMemory: true)
        let repo = SwiftDataRecipeRepository(context: modelContainer.mainContext)
        let snapshot = makeRecipe(title: "自建测试菜", cookware: ["wok"], ingredients: ["番茄"])

        _ = try repo.upsertRecipe(snapshot)
        #expect((try repo.fetchRecipe(id: snapshot.id))?.title == "自建测试菜")

        var edited = snapshot
        edited.title = "修改后菜名"
        _ = try repo.upsertRecipe(edited)
        #expect((try repo.fetchRecipe(id: snapshot.id))?.title == "修改后菜名")

        try repo.deleteRecipe(id: snapshot.id)
        #expect((try repo.fetchRecipe(id: snapshot.id)) == nil)
    }

    // MARK: - Helpers

    private func makeSnapshot(name: String, daysLeft: Int, urgency: ExpiryUrgency) -> InventoryItemSnapshot {
        InventoryItemSnapshot(
            id: UUID(),
            name: name,
            brand: nil,
            itemKind: .fresh,
            categoryTag: "other",
            zoneName: "冷藏区",
            zoneType: .chilled,
            measureMode: .exact,
            quantity: 200,
            unit: .gram,
            fuzzyLevel: .full,
            remainingPercent: 100,
            isOpened: false,
            expiryAt: Calendar.current.date(byAdding: .day, value: daysLeft, to: Date()),
            daysRemaining: daysLeft,
            urgency: urgency,
            nutrition: .zero,
            nutritionBasis: .per100g
        )
    }

    private func makeRecipe(title: String, cookware: [String], ingredients: [String]) -> RecipeSnapshot {
        RecipeSnapshot(
            id: UUID(),
            title: title,
            summary: "",
            source: .seed,
            baseServings: 1,
            prepMinutes: 10,
            flavorTags: ["咸鲜"],
            goalTags: ["均衡"],
            includesInstantFood: false,
            requiredCookwareCodes: cookware,
            ingredients: ingredients.map { RecipeIngredient(name: $0, amount: 100, unit: "g") },
            steps: [],
            perServingNutrition: NutritionSnapshot(kcal: 300, proteinG: 20, carbsG: 15, fatG: 10),
            isFavorite: false,
            cookedCount: 0,
            matchReason: nil
        )
    }
}
