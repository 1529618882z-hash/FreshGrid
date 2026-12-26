import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import FreshGrid

struct FreshGridDomainTests {

    @Test @MainActor func clearedRecipesStayDeletedAcrossProductionBootstrap() throws {
        let container = AppModelContainerFactory.makeContainer(inMemory: true)
        let context = container.mainContext
        let samples = try context.fetch(FetchDescriptor<Recipe>())
        #expect(samples.count == 24)
        let first = try #require(samples.first)
        let manual = Recipe(title: first.title, summary: "", source: .manual)
        let cutoff = SyncTimestamp.toMs(first.createdAt)
        #expect(RecipeLibrary.isClearedSeed(first, through: cutoff))
        #expect(!RecipeLibrary.isClearedSeed(first, through: cutoff - 1))
        #expect(!RecipeLibrary.isClearedSeed(manual, through: cutoff))
        for recipe in samples { context.delete(recipe) }
        context.insert(manual)
        try context.save()
        SeedDataBootstrap.ensureInitialData(in: context)
        let remaining = try context.fetch(FetchDescriptor<Recipe>())
        #expect(remaining.map(\.id) == [manual.id])
    }

    @Test @MainActor func popularityAccountsForMealsWithoutInventoryExactlyOnce() throws {
        let container = AppModelContainerFactory.makeContainer(inMemory: true)
        let context = container.mainContext
        let id = UUID()
        let meal = MealPlanEntry(dateKey: "2026-01-01", slot: .lunch, recipeId: id, servings: 2, isCompleted: true)
        context.insert(meal)
        context.insert(MealPlanEntry(dateKey: "2026-01-02", slot: .lunch, recipeId: id))
        context.insert(MealPlanEntry(dateKey: "2026-01-03", slot: .lunch, recipeId: id, isCompleted: true, inventoryDeducted: true))
        context.insert(MealPlanEntry(dateKey: "2026-01-04", slot: .lunch, isSkipped: true, recipeId: id, isCompleted: true))
        try context.save()
        let counts = try RecipeLibrary.additionalCounts(in: context)
        #expect(counts[id] == 1)
        meal.isCompleted = false
        try context.save()
        let afterUndo = try RecipeLibrary.additionalCounts(in: context)
        #expect(afterUndo[id] == nil)
    }

    @Test @MainActor func recipePosterExpandsForLongLists() throws {
        let recipe = Recipe(title: "香菜咖喱碎牛肉", summary: "", ingredients: [
            RecipeIngredient(name: "牛肉", amount: 180, unit: "g"),
            RecipeIngredient(name: "生抽", amount: 5, unit: "g", isPantrySeasoning: true)
        ])
        var snapshot = recipe.makeSnapshot()
        let normal = try #require(ImageRenderer(content: RecipePoster(recipe: snapshot, servings: 2)).uiImage)
        #expect(normal.size.width == 360)
        snapshot.ingredients += (1...20).map { RecipeIngredient(name: "配料\($0)", amount: 2, unit: "g") }
        let longer = try #require(ImageRenderer(content: RecipePoster(recipe: snapshot, servings: 2)).uiImage)
        #expect(longer.size.height > normal.size.height + 400)
    }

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

    @Test func padKraPaoSOPDoesNotSplitApproxWeightOrEmitHeader() {
        let raw = """
        2026年9月25日 20:47
        打抛饭 SOP
        m
        份量：1份

        食材：
        猪肉馅200g
        熟米饭150—180g
        食用油8g
        小米辣4根，约12g
        美人椒3根，约45g
        蒜瓣5瓣，约20g
        打抛叶或金不换15g

        酱汁：
        蚝油20g
        生抽10g
        鱼露5g
        老抽5g
        白砂糖5g

        步骤：
        1. 小米辣、美人椒和蒜瓣切碎，混合成蒜辣碎。
        2. 所有酱汁材料混合均匀。
        3. 炒锅烧热，加入8g食用油，中大火加热1分钟。
        """

        let parsed = LocalRecipeTextParser.parse(rawText: raw, rules: [])
        #expect(parsed.title == "打抛饭 SOP")
        #expect(parsed.baseServings == 1)
        #expect(parsed.ingredients.count == 12)
        #expect(!parsed.ingredients.contains(where: { $0.name == "约" || $0.name.contains("酱汁") }))

        let chili = parsed.ingredients.first(where: { $0.name == "小米辣" })!
        #expect(chili.amount == 12)
        #expect(chili.unit == "g")
        #expect(chili.note == "4根")
        #expect(chili.group == "主料")

        let rice = parsed.ingredients.first(where: { $0.name == "熟米饭" })!
        #expect(rice.amount == 165)
        #expect(rice.unit == "g")
        #expect(rice.note == "150-180g")

        let fishSauce = parsed.ingredients.first(where: { $0.name == "鱼露" })!
        #expect(fishSauce.group == "酱汁")
        #expect(fishSauce.isPantrySeasoning == true)
        #expect(parsed.steps.count == 3)
        #expect(parsed.steps[2].timerSeconds == 60)
    }

    @Test func fullStandardSOPTemplatePreservesGroupsPhasesQualityAndNutrition() {
        let raw = """
        黑椒蒜香鸡腿肉 SOP

        份量：1份

        主料：
        去皮去骨鸡腿肉 180g
        炒制用油 8g

        腌料：
        生抽 10g
        黑胡椒 2g

        炒制调料：
        蚝油 10g

        预处理：
        1. 鸡腿肉切2cm块。
        2. 腌制10分钟。

        炒制：
        1. 平底锅预热，下8g油煎4分钟。
        2. 加蚝油翻炒1分钟出锅。

        成品标准：
        - 色泽：金黄微焦
        - 口感：外脆内嫩
        - 味道：咸鲜蒜香
        - 状态：无多余明水

        热量及营养：
        总热量：约385kcal
        蛋白质：约39g
        脂肪：约18g
        碳水化合物：约16g
        """

        let parsed = LocalRecipeTextParser.parse(rawText: raw, rules: [])
        #expect(parsed.ingredients.first(where: { $0.name == "去皮去骨鸡腿肉" })?.group == "主料")
        #expect(parsed.ingredients.first(where: { $0.name == "生抽" })?.group == "腌料")
        #expect(parsed.ingredients.first(where: { $0.name == "蚝油" })?.group == "炒制调料")
        #expect(parsed.steps.count == 4)
        #expect(parsed.steps[0].phase == "预处理")
        #expect(parsed.steps[2].phase == "炒制")
        #expect(parsed.qualityStandards?.color == "金黄微焦")
        #expect(parsed.qualityStandards?.texture == "外脆内嫩")
        #expect(parsed.qualityStandards?.taste == "咸鲜蒜香")
        #expect(parsed.qualityStandards?.state == "无多余明水")
        #expect(parsed.perServingNutrition.kcal == 385)
        #expect(parsed.perServingNutrition.proteinG == 39)
        #expect(parsed.perServingNutrition.fatG == 18)
        #expect(parsed.perServingNutrition.carbsG == 16)

        let exported = LocalRecipeTextParser.formatAsSOP(parsed, servings: 2)
        #expect(exported.contains("份量：2份"))
        #expect(exported.contains("360g"))
        #expect(exported.contains("成品标准："))
        #expect(exported.contains("约770kcal"))
    }

    @Test func flexibleIngredientMatcherHandlesPrepPrefixesAlternativesAndSubstitutes() {
        let drumstick = makeSnapshot(name: "鸡腿", daysLeft: 4, urgency: .fresh)
        let peanutOil = makeSnapshot(name: "花生油", daysLeft: 90, urgency: .fresh)
        let basil = makeSnapshot(name: "罗勒", daysLeft: 2, urgency: .soon)
        let pork = makeSnapshot(name: "猪里脊", daysLeft: 3, urgency: .soon)

        let chickenHit = RecipeMatcher.bestMatch(for: "去皮去骨鸡腿肉", in: [drumstick, peanutOil])
        #expect(chickenHit?.item.name == "鸡腿")
        #expect(chickenHit?.isFlexible == true)

        let oilHit = RecipeMatcher.bestMatch(for: "炒制用油", in: [drumstick, peanutOil])
        #expect(oilHit?.item.name == "花生油")
        #expect(oilHit?.isFlexible == true)

        let basilHit = RecipeMatcher.bestMatch(for: "打抛叶或金不换", in: [basil])
        #expect(basilHit?.item.name == "罗勒")
        #expect(basilHit?.isFlexible == true)

        let porkHit = RecipeMatcher.bestMatch(for: "猪肉馅", in: [pork])
        #expect(porkHit?.item.name == "猪里脊")
        #expect(porkHit?.isFlexible == true)

        // Exact match takes priority over flexible substitute
        let exactMince = makeSnapshot(name: "猪肉馅", daysLeft: 5, urgency: .fresh)
        let preferredHit = RecipeMatcher.bestMatch(for: "猪肉馅", in: [pork, exactMince])
        #expect(preferredHit?.item.name == "猪肉馅")
        #expect(preferredHit?.isFlexible == false)
    }

    @Test func offlineParserInfersStepPhasesAndMatchesLatiaozi() throws {
        let raw = """
        过油肉拌面 SOP
        份量：1份
        食材：
        牛肉 200g
        干拉条子面 85g
        步骤：
        1. 牛肉逆着纹理切成2—3mm厚的薄片。
        2. 牛肉加小苏打和生抽抓匀腌制10分钟。
        3. 所有炒面料汁混合均匀。
        4. 水烧开后放入干拉条子面，按包装时间煮熟过凉。
        5. 炒锅烧热倒油，把拉条子倒入大火翻炒2分钟。
        6. 大火收汁装盘出锅。
        """

        let latiaoziRule = ShelfLifeRule(
            categoryTag: "latiaozi",
            displayName: "干拉条子面",
            keywords: ["干拉条子面", "拉条子"],
            defaultKind: "fresh",
            foodGroup: "grain",
            chilledUnopened: 180,
            chilledOpened: 90,
            softFreezeUnopened: 180,
            softFreezeOpened: 90,
            frozenUnopened: 365,
            frozenOpened: 180,
            pantryUnopened: 365,
            pantryOpened: 120,
            defaultKcalPer100g: 345,
            defaultProteinPer100g: 11.2,
            defaultCarbsPer100g: 72.0,
            defaultFatPer100g: 1.3,
            defaultUnitHint: "g"
        )

        let parsed = LocalRecipeTextParser.parse(rawText: raw, rules: [latiaoziRule])
        #expect(parsed.steps.count == 6)
        #expect(parsed.steps[0].phase == "备菜切配")
        #expect(parsed.steps[1].phase == "腌制上浆")
        #expect(parsed.steps[2].phase == "调制料汁")
        #expect(parsed.steps[3].phase == "焯水煮面")
        #expect(parsed.steps[4].phase == "炒制")
        #expect(parsed.steps[5].phase == "收汁出锅")

        let noodle = parsed.ingredients.first(where: { $0.name == "干拉条子面" })!
        #expect(noodle.estimatedKcal == 293)

        // Lenient decoding when AI omits or nulls partial qualityStandards fields
        let partialJSON = Data(#"{"color":"油亮","texture":null}"#.utf8)
        let decoded = try JSONDecoder().decode(RecipeQualityStandards.self, from: partialJSON)
        #expect(decoded.color == "油亮")
        #expect(decoded.texture == "")
        #expect(decoded.taste == "")
        #expect(decoded.state == "")
    }

    @Test func jsonPayloadCleanerStripsThinkTrailingCommaAndSalvagesTruncatedRecipes() throws {
        let noisy = """
        <think>先考虑一下 {临期食材} 的搭配方案</think>
        ```json
        {"recipes":[{"title":"番茄滑蛋","kcal":280,}],}
        ```
        """
        let cleaned = JSONPayloadCleaner.extractJSONString(from: noisy)
        #expect(cleaned == #"{"recipes":[{"title":"番茄滑蛋","kcal":280}]}"#)

        let truncated = """
        ```json
        {"recipes":[{"title":"第一道菜","prepMinutes":10},{"title":"第二道菜","prepMinutes":15},{"title":"被截断的第三道","prepMinutes":
        """
        let salvaged = JSONPayloadCleaner.salvageCompleteObjects(inArrayNamed: "recipes", from: truncated)
        #expect(salvaged.count == 2)
        #expect(salvaged[0].contains("第一道菜"))
        #expect(salvaged[1].contains("第二道菜"))

        // Flexible decoding for string numbers & float timer values emitted by LLMs
        let ingJSON = Data(#"{"name":"干拉条子面","amount":"85g","unit":"g","isPantrySeasoning":"false","estimatedKcal":"293"}"#.utf8)
        let ing = try JSONDecoder().decode(RecipeIngredient.self, from: ingJSON)
        #expect(ing.amount == 85)
        #expect(ing.estimatedKcal == 293)
        #expect(ing.isPantrySeasoning == false)

        let stepJSON = Data(#"{"index":"2","phase":"炒制","instruction":"大火翻炒","timerSeconds":90.0}"#.utf8)
        let step = try JSONDecoder().decode(RecipeStep.self, from: stepJSON)
        #expect(step.index == 2)
        #expect(step.timerSeconds == 90)
    }

    @Test @MainActor func recipeRepositoryFolderAssignRenameAndClearPreservesRecipes() throws {
        let modelContainer = AppModelContainerFactory.makeContainer(inMemory: true)
        let repo = SwiftDataRecipeRepository(context: modelContainer.mainContext)
        let r1 = makeRecipe(title: "打抛饭", cookware: ["wok"], ingredients: ["猪肉馅"])
        let r2 = makeRecipe(title: "拌面", cookware: ["wok"], ingredients: ["牛肉"])

        _ = try repo.upsertRecipe(r1)
        _ = try repo.upsertRecipe(r2)

        try repo.updateFolder(recipeId: r1.id, folderName: "盖浇饭")
        try repo.updateFolder(recipeId: r2.id, folderName: "盖浇饭")
        #expect((try repo.fetchRecipe(id: r1.id))?.folderName == "盖浇饭")

        try repo.renameFolder(from: "盖浇饭", to: "工作日快手")
        #expect((try repo.fetchRecipe(id: r1.id))?.folderName == "工作日快手")
        #expect((try repo.fetchRecipe(id: r2.id))?.folderName == "工作日快手")

        try repo.clearFolder(named: "工作日快手")
        let kept1 = try repo.fetchRecipe(id: r1.id)
        let kept2 = try repo.fetchRecipe(id: r2.id)
        #expect(kept1 != nil && kept1?.folderName == "")
        #expect(kept2 != nil && kept2?.folderName == "")
    }

    @Test func consumableCountdownCycleUrgencyReplaceUndoAndPersistence() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let start = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 9))!
        let day12 = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10))!
        let day15 = cal.date(from: DateComponents(year: 2026, month: 12, day: 15, hour: 10))!
        let day18 = cal.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 10))!

        var item = ConsumableCountdown(
            name: "百洁布海绵",
            category: .cleaning,
            cycleDays: 14,
            lastReplacedAt: start,
            remindLeadDays: 3
        )
        // Due date is 2026-12-15
        #expect(item.daysRemaining(referenceDate: day12, calendar: cal) == 3)
        #expect(item.urgency(referenceDate: day12, calendar: cal) == .soon)
        #expect(item.daysRemaining(referenceDate: day15, calendar: cal) == 0)
        #expect(item.urgency(referenceDate: day15, calendar: cal) == .urgent)
        #expect(item.daysRemaining(referenceDate: day18, calendar: cal) == -3)
        #expect(item.urgency(referenceDate: day18, calendar: cal) == .expired)
        #expect(item.badgeText(referenceDate: day18, calendar: cal) == "超期 3 天")

        item.markReplaced(at: day18)
        #expect(item.replacedCount == 1)
        #expect(item.daysRemaining(referenceDate: day18, calendar: cal) == 14)
        #expect(item.urgency(referenceDate: day18, calendar: cal) == .fresh)

        let undone = item.undoLastReplace()
        #expect(undone == true)
        #expect(item.replacedCount == 0)
        #expect(item.daysRemaining(referenceDate: day18, calendar: cal) == -3)

        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("freshgrid-consumables-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpURL) }
        let store = ConsumableCountdownStore(fileURL: tmpURL)
        store.saveAll([item])
        let reloaded = store.loadAll()
        #expect(reloaded.count == 1)
        #expect(reloaded.first?.name == "百洁布海绵")
        #expect(reloaded.first?.cycleDays == 14)
    }

    @Test func appThemeColorPersistsAndUpdatesRegistry() {
        let original = AppThemeColor.loadPersisted()
        defer { AppThemeColor.savePersisted(original) }

        #expect(AppThemeColor.allCases.count == 7)
        AppThemeColor.savePersisted(.celadonBlue)
        #expect(AppThemeColor.loadPersisted() == .celadonBlue)
        #expect(ActiveThemeRegistry.current() == .celadonBlue)

        AppThemeColor.savePersisted(.terracotta)
        #expect(AppThemeColor.loadPersisted() == .terracotta)
        #expect(ActiveThemeRegistry.current() == .terracotta)
    }

    @Test func recipeGapAnalyzerMergesQuantitiesCalculatesDeficitAndHandlesUnitMismatch() {
        let beefStock = InventoryItemSnapshot(
            id: UUID(), name: "牛里脊", brand: nil, itemKind: .fresh, categoryTag: "beefTenderloin",
            zoneName: "冷藏区", zoneType: .chilled, measureMode: .exact, quantity: 230, unit: .gram,
            fuzzyLevel: .full, remainingPercent: 100, isOpened: false, expiryAt: nil,
            daysRemaining: 2, urgency: .soon, nutrition: .zero, nutritionBasis: .per100g
        )
        let pepperStock = InventoryItemSnapshot(
            id: UUID(), name: "青椒", brand: nil, itemKind: .fresh, categoryTag: "greenPepper",
            zoneName: "冷藏区", zoneType: .chilled, measureMode: .exact, quantity: 190, unit: .gram,
            fuzzyLevel: .full, remainingPercent: 100, isOpened: false, expiryAt: nil,
            daysRemaining: 7, urgency: .fresh, nutrition: .zero, nutritionBasis: .per100g
        )
        let chiliPackStock = InventoryItemSnapshot(
            id: UUID(), name: "小米椒", brand: nil, itemKind: .fresh, categoryTag: "chili",
            zoneName: "冷藏区", zoneType: .chilled, measureMode: .exact, quantity: 3, unit: .pack,
            fuzzyLevel: .full, remainingPercent: 100, isOpened: false, expiryAt: nil,
            daysRemaining: 7, urgency: .fresh, nutrition: .zero, nutritionBasis: .per100g
        )
        let chickenBatchA = makeSnapshot(name: "鸡胸肉", daysLeft: 2, urgency: .soon) // 200g
        let chickenBatchB = makeSnapshot(name: "鸡胸肉", daysLeft: 5, urgency: .fresh) // 200g
        let basilStock = makeSnapshot(name: "罗勒", daysLeft: 4, urgency: .fresh) // 200g

        let dishA = RecipeSnapshot(
            id: UUID(), title: "过油肉拌面", summary: "", source: .importedText,
            baseServings: 1, prepMinutes: 20, flavorTags: ["咸鲜"], goalTags: ["均衡"],
            includesInstantFood: false, requiredCookwareCodes: ["wok"],
            ingredients: [
                RecipeIngredient(name: "牛里脊", amount: 200, unit: "g"),
                RecipeIngredient(name: "青椒", amount: 75, unit: "g"),
                RecipeIngredient(name: "干拉条子面", amount: 85, unit: "g"),
                RecipeIngredient(name: "鱼露", amount: 5, unit: "g", isPantrySeasoning: true)
            ],
            steps: [], perServingNutrition: .zero, isFavorite: false, cookedCount: 0, matchReason: nil
        )
        let dishB = RecipeSnapshot(
            id: UUID(), title: "青椒牛柳配鸡胸", summary: "", source: .importedText,
            baseServings: 1, prepMinutes: 15, flavorTags: ["咸鲜"], goalTags: ["减脂"],
            includesInstantFood: false, requiredCookwareCodes: ["wok"],
            ingredients: [
                RecipeIngredient(name: "牛里脊", amount: 150, unit: "g"),
                RecipeIngredient(name: "青椒", amount: 100, unit: "g"),
                RecipeIngredient(name: "小米辣", amount: 12, unit: "g"),
                RecipeIngredient(name: "鸡胸肉", amount: 350, unit: "g"),
                RecipeIngredient(name: "打抛叶或金不换", amount: 15, unit: "g")
            ],
            steps: [], perServingNutrition: .zero, isFavorite: false, cookedCount: 0, matchReason: nil
        )

        let report = RecipeGapAnalyzer.analyze(
            selections: [
                RecipeSelectionItem(recipe: dishA, servings: 1),
                RecipeSelectionItem(recipe: dishB, servings: 1)
            ],
            inventory: [beefStock, pepperStock, chiliPackStock, chickenBatchA, chickenBatchB, basilStock]
        )

        let beef = report.entries.first(where: { $0.displayName == "牛里脊" })!
        #expect(beef.status == .insufficient)
        #expect(beef.requiredText == "350g")
        #expect(beef.missingText == "还差 120g")
        #expect(beef.suggestedRestockAmount == 120)
        #expect(beef.suggestedRestockUnit == .gram)
        #expect(beef.usages.count == 2)

        let noodle = report.entries.first(where: { $0.displayName == "干拉条子面" })!
        #expect(noodle.status == .missing)
        #expect(noodle.suggestedRestockAmount == 85)

        let pepper = report.entries.first(where: { $0.displayName == "青椒" })!
        #expect(pepper.status == .sufficient)
        #expect(pepper.requiredText == "175g")

        let chicken = report.entries.first(where: { $0.displayName == "鸡胸肉" })!
        #expect(chicken.status == .sufficient) // 200g + 200g = 400g >= 350g

        let chili = report.entries.first(where: { $0.displayName == "小米辣" })!
        #expect(chili.status == .verifyAmount) // 12g vs 3袋

        let basil = report.entries.first(where: { $0.displayName.contains("打抛叶") })!
        #expect(basil.status == .substitute)
        #expect(basil.isFlexibleMatch == true)

        #expect(report.missingMainCount == 2) // 牛里脊不足 + 干拉条子面缺货
        #expect(report.missingSeasoningCount == 1) // 鱼露

        let shopping = RecipeGapAnalyzer.formatShoppingList(report: report, checkedIds: [noodle.id], includeSeasonings: true)
        #expect(!shopping.contains("干拉条子面"))
        #expect(shopping.contains("牛里脊"))
        #expect(shopping.contains("还差 120g"))
        #expect(shopping.contains("鱼露"))

        // Verify merchant bracket prefix stripping (e.g. 【安心菜】香葱 -> 葱)
        #expect(RecipeMatcher.canonicalCore("【安心菜】香葱") == "葱")
        #expect(RecipeMatcher.canonicalCore("小米辣") == "小米辣")
        #expect(RecipeMatcher.canonicalCore("小米椒") == "小米辣")
    }

    @Test func beefPrefersWholeTenderloinOverMincedAndSupportsUpperBlade() {
        let mincedBeef = makeSnapshot(name: "谷饲黄牛肉馅", daysLeft: 1, urgency: .urgent)
        let stewBeef = makeSnapshot(name: "牛腩", daysLeft: 2, urgency: .soon)
        let tenderloin = makeSnapshot(name: "牛里脊", daysLeft: 5, urgency: .fresh)
        let upperBlade = makeSnapshot(name: "牛上脑", daysLeft: 6, urgency: .fresh)

        let wholeOverMinced = RecipeMatcher.bestMatch(for: "牛肉", in: [mincedBeef, stewBeef, tenderloin])
        #expect(wholeOverMinced?.item.name == "牛里脊")
        #expect(wholeOverMinced?.matchKind == .subtype)
        #expect(wholeOverMinced?.isFlexible == true)

        let stewOverMinced = RecipeMatcher.bestMatch(for: "牛肉", in: [mincedBeef, stewBeef])
        #expect(stewOverMinced?.item.name == "牛腩")
        #expect(stewOverMinced?.matchKind == .substitute)

        let mincedFallback = RecipeMatcher.bestMatch(for: "牛肉", in: [mincedBeef])
        #expect(mincedFallback?.item.name == "谷饲黄牛肉馅")
        #expect(mincedFallback?.matchKind == .substitute)

        let bladeHit = RecipeMatcher.bestMatch(for: "牛肉", in: [upperBlade])
        #expect(bladeHit?.item.name == "牛上脑")
        #expect(bladeHit?.matchKind == .subtype)

        let crossCutHit = RecipeMatcher.bestMatch(for: "牛上脑", in: [tenderloin])
        #expect(crossCutHit?.item.name == "牛里脊")
        #expect(crossCutHit?.matchKind == .substitute)

        let minceQuery = RecipeMatcher.bestMatch(for: "牛肉馅", in: [tenderloin, mincedBeef])
        #expect(minceQuery?.item.name == "谷饲黄牛肉馅")
        #expect(minceQuery?.matchKind == .subtype)
        #expect(RecipeMatcher.bestMatch(for: "猪肉馅", in: [mincedBeef]) == nil)
        #expect(RecipeMatcher.bestMatch(for: "鸡肉", in: [makeSnapshot(name: "鸡腿菇", daysLeft: 5, urgency: .fresh)]) == nil)

        let state = RecipeMatcher.ingredientMatchState(
            ingredient: RecipeIngredient(name: "牛肉", amount: 200, unit: "g"),
            inventory: [mincedBeef, tenderloin]
        )
        #expect(state == .subtypeMatch(itemName: "牛里脊", daysLeft: 5))
    }

    @Test func processedFoodsAndCondimentsDoNotFalseMatchRawIngredients() {
        #expect(RecipeMatcher.bestMatch(for: "番茄", in: [
            makeSnapshot(name: "番茄酱", daysLeft: 30, urgency: .fresh),
            makeSnapshot(name: "番茄底料", daysLeft: 30, urgency: .fresh)
        ]) == nil)

        #expect(RecipeMatcher.bestMatch(for: "牛肉", in: [
            makeSnapshot(name: "牛肉丸", daysLeft: 30, urgency: .fresh),
            makeSnapshot(name: "牛肉干", daysLeft: 30, urgency: .fresh),
            makeSnapshot(name: "卤牛肉", daysLeft: 5, urgency: .fresh),
            makeSnapshot(name: "牛油果", daysLeft: 5, urgency: .fresh),
            makeSnapshot(name: "牛油", daysLeft: 30, urgency: .fresh)
        ]) == nil)

        #expect(RecipeMatcher.bestMatch(for: "鸡蛋", in: [
            makeSnapshot(name: "鸡蛋面", daysLeft: 90, urgency: .fresh),
            makeSnapshot(name: "蛋挞", daysLeft: 3, urgency: .soon),
            makeSnapshot(name: "蛋糕", daysLeft: 3, urgency: .soon),
            makeSnapshot(name: "皮蛋", daysLeft: 30, urgency: .fresh),
            makeSnapshot(name: "咸鸭蛋", daysLeft: 30, urgency: .fresh)
        ]) == nil)

        #expect(RecipeMatcher.bestMatch(for: "牛奶", in: [
            makeSnapshot(name: "牛奶吐司", daysLeft: 3, urgency: .soon),
            makeSnapshot(name: "高钙奶粉", daysLeft: 180, urgency: .fresh)
        ]) == nil)

        #expect(RecipeMatcher.bestMatch(for: "青椒", in: [
            makeSnapshot(name: "辣椒油", daysLeft: 90, urgency: .fresh),
            makeSnapshot(name: "辣椒面", daysLeft: 90, urgency: .fresh),
            makeSnapshot(name: "剁椒", daysLeft: 90, urgency: .fresh),
            makeSnapshot(name: "小米椒", daysLeft: 7, urgency: .fresh)
        ]) == nil)

        #expect(RecipeMatcher.bestMatch(for: "大蒜", in: [
            makeSnapshot(name: "蒜蓉酱", daysLeft: 60, urgency: .fresh)
        ]) == nil)

        #expect(RecipeMatcher.bestMatch(for: "鸡肉", in: [
            makeSnapshot(name: "鸡精", daysLeft: 180, urgency: .fresh),
            makeSnapshot(name: "鸡爪", daysLeft: 4, urgency: .fresh)
        ]) == nil)

        #expect(RecipeMatcher.bestMatch(for: "鱼", in: [
            makeSnapshot(name: "鱼露", daysLeft: 180, urgency: .fresh),
            makeSnapshot(name: "鱼丸", daysLeft: 30, urgency: .fresh),
            makeSnapshot(name: "鱿鱼", daysLeft: 4, urgency: .fresh),
            makeSnapshot(name: "鲍鱼", daysLeft: 4, urgency: .fresh)
        ]) == nil)

        #expect(RecipeMatcher.bestMatch(for: "虾仁", in: [
            makeSnapshot(name: "虾油", daysLeft: 180, urgency: .fresh),
            makeSnapshot(name: "虾滑", daysLeft: 30, urgency: .fresh),
            makeSnapshot(name: "虾皮", daysLeft: 90, urgency: .fresh)
        ]) == nil)

        #expect(RecipeMatcher.bestMatch(for: "炒制用油", in: [
            makeSnapshot(name: "蚝油", daysLeft: 90, urgency: .fresh),
            makeSnapshot(name: "香油", daysLeft: 90, urgency: .fresh),
            makeSnapshot(name: "辣椒油", daysLeft: 90, urgency: .fresh)
        ]) == nil)

        let avocadoOilHit = RecipeMatcher.bestMatch(for: "炒制用油", in: [
            makeSnapshot(name: "牛油果油", daysLeft: 90, urgency: .fresh)
        ])
        #expect(avocadoOilHit?.item.name == "牛油果油")
        #expect(avocadoOilHit?.matchKind == .subtype)

        #expect(RecipeMatcher.bestMatch(for: "生抽", in: [
            makeSnapshot(name: "红烧酱油", daysLeft: 90, urgency: .fresh),
            makeSnapshot(name: "老抽", daysLeft: 90, urgency: .fresh)
        ]) == nil)

        #expect(RecipeMatcher.bestMatch(for: "花生", in: [
            makeSnapshot(name: "花生油", daysLeft: 90, urgency: .fresh),
            makeSnapshot(name: "花生酱", daysLeft: 90, urgency: .fresh)
        ]) == nil)

        #expect(RecipeMatcher.bestMatch(for: "黑胡椒", in: [
            makeSnapshot(name: "黑椒酱", daysLeft: 60, urgency: .fresh),
            makeSnapshot(name: "黑椒汁", daysLeft: 60, urgency: .fresh)
        ]) == nil)

        let a2Milk = makeSnapshot(name: "A2β-酪蛋白鲜牛奶", daysLeft: 7, urgency: .fresh)
        let a2Hit = RecipeMatcher.bestMatch(for: "牛奶", in: [a2Milk])
        #expect(a2Hit?.item.name == "A2β-酪蛋白鲜牛奶")
        #expect(a2Hit?.matchKind == .subtype)

        let taggedMilk = InventoryItemSnapshot(
            id: UUID(), name: "特仑苏", brand: nil, itemKind: .fresh, categoryTag: "wholeMilk",
            zoneName: "冷藏区", zoneType: .chilled, measureMode: .exact, quantity: 2, unit: .bottle,
            fuzzyLevel: .full, remainingPercent: 100, isOpened: false, expiryAt: nil,
            daysRemaining: 10, urgency: .fresh, nutrition: .zero, nutritionBasis: .per100ml
        )
        let taggedHit = RecipeMatcher.bestMatch(for: "牛奶", in: [taggedMilk])
        #expect(taggedHit?.item.name == "特仑苏")
        #expect(taggedHit?.matchKind == .substitute)

        #expect(RecipeMatcher.matchesSearchQuery("牛肉", itemName: "牛里脊") == true)
        #expect(RecipeMatcher.matchesSearchQuery("牛肉", itemName: "牛上脑") == true)
        #expect(RecipeMatcher.matchesSearchQuery("牛肉", itemName: "牛油果") == false)
    }

    @Test func gapAnalyzerTreatsSubtypeAsSufficientAndTracksSharedStockAcrossCuts() {
        let tenderloin = InventoryItemSnapshot(
            id: UUID(), name: "牛里脊", brand: nil, itemKind: .fresh, categoryTag: "beefTenderloin",
            zoneName: "冷藏区", zoneType: .chilled, measureMode: .exact, quantity: 230, unit: .gram,
            fuzzyLevel: .full, remainingPercent: 100, isOpened: false, expiryAt: nil,
            daysRemaining: 3, urgency: .soon, nutrition: .zero, nutritionBasis: .per100g
        )
        let mincedBeef = InventoryItemSnapshot(
            id: UUID(), name: "谷饲黄牛肉馅", brand: nil, itemKind: .fresh, categoryTag: "beefMince",
            zoneName: "冷藏区", zoneType: .chilled, measureMode: .exact, quantity: 180, unit: .gram,
            fuzzyLevel: .full, remainingPercent: 100, isOpened: false, expiryAt: nil,
            daysRemaining: 2, urgency: .soon, nutrition: .zero, nutritionBasis: .per100g
        )
        let upperBlade = InventoryItemSnapshot(
            id: UUID(), name: "牛上脑", brand: nil, itemKind: .fresh, categoryTag: "beefGeneric",
            zoneName: "冷藏区", zoneType: .chilled, measureMode: .exact, quantity: 150, unit: .gram,
            fuzzyLevel: .full, remainingPercent: 100, isOpened: false, expiryAt: nil,
            daysRemaining: 5, urgency: .fresh, nutrition: .zero, nutritionBasis: .per100g
        )

        let noodleDish = RecipeSnapshot(
            id: UUID(), title: "过油肉拌面", summary: "", source: .importedText,
            baseServings: 1, prepMinutes: 20, flavorTags: ["咸鲜"], goalTags: ["均衡"],
            includesInstantFood: false, requiredCookwareCodes: ["wok"],
            ingredients: [RecipeIngredient(name: "牛肉", amount: 200, unit: "g")],
            steps: [], perServingNutrition: .zero, isFavorite: false, cookedCount: 0, matchReason: nil
        )
        let filletDish = RecipeSnapshot(
            id: UUID(), title: "黑椒牛里脊", summary: "", source: .importedText,
            baseServings: 1, prepMinutes: 15, flavorTags: ["咸鲜"], goalTags: ["增肌"],
            includesInstantFood: false, requiredCookwareCodes: ["wok"],
            ingredients: [RecipeIngredient(name: "牛里脊", amount: 150, unit: "g")],
            steps: [], perServingNutrition: .zero, isFavorite: false, cookedCount: 0, matchReason: nil
        )

        // Single generic beef dish should match 牛里脊 (230g >= 200g) as sufficient and exclude 牛肉馅
        let singleReport = RecipeGapAnalyzer.analyze(
            selections: [RecipeSelectionItem(recipe: noodleDish, servings: 1)],
            inventory: [mincedBeef, tenderloin]
        )
        let singleBeef = singleReport.entries.first(where: { $0.displayName == "牛肉" })!
        #expect(singleBeef.status == .sufficient)
        #expect(singleBeef.matchedItemNames == ["牛里脊"])
        #expect(singleBeef.stockSummaryText?.contains("牛里脊") == true)
        #expect(singleReport.missingMainCount == 0)
        #expect(singleReport.attentionMainCount == 0)

        // Two dishes contending for the same 230g 牛里脊 (150g + 200g = 350g -> short 120g)
        let contendedReport = RecipeGapAnalyzer.analyze(
            selections: [
                RecipeSelectionItem(recipe: noodleDish, servings: 1),
                RecipeSelectionItem(recipe: filletDish, servings: 1)
            ],
            inventory: [tenderloin]
        )
        let exactCut = contendedReport.entries.first(where: { $0.displayName == "牛里脊" })!
        let genericCut = contendedReport.entries.first(where: { $0.displayName == "牛肉" })!
        #expect(exactCut.status == .sufficient)
        #expect(genericCut.status == .insufficient)
        #expect(genericCut.missingText == "还差 120g")
        #expect(genericCut.suggestedRestockAmount == 120)
        #expect(genericCut.stockSummaryText?.contains("已供他菜 150g") == true)

        // Adding 牛上脑 150g lets generic 牛肉 sum remaining 80g 牛里脊 + 150g 牛上脑 = 230g >= 200g
        let combinedReport = RecipeGapAnalyzer.analyze(
            selections: [
                RecipeSelectionItem(recipe: noodleDish, servings: 1),
                RecipeSelectionItem(recipe: filletDish, servings: 1)
            ],
            inventory: [tenderloin, upperBlade, mincedBeef]
        )
        #expect(combinedReport.missingMainCount == 0)
        let combinedGeneric = combinedReport.entries.first(where: { $0.displayName == "牛肉" })!
        #expect(combinedGeneric.status == .sufficient)
        #expect(combinedGeneric.matchedItemNames.contains("牛里脊"))
        #expect(combinedGeneric.matchedItemNames.contains("牛上脑"))
        #expect(!combinedGeneric.matchedItemNames.contains("谷饲黄牛肉馅"))
    }

    @Test func customIngredientAliasOverridesMatchingSymmetricallyAndPersists() {
        let storageKey = "freshgrid.test.aliases.\(UUID().uuidString)"
        let store = IngredientAliasStore(storageKey: storageKey)
        let added = store.add(recipeTerm: "秘制嫩肉", inventoryTerm: "山姆一号切块")
        #expect(added.count == 1)
        let ruleId = added[0].id
        defer {
            UserDefaults.standard.removeObject(forKey: storageKey)
            let cleaned = ActiveIngredientAliasRegistry.current().filter { $0.id != ruleId }
            ActiveIngredientAliasRegistry.set(cleaned)
        }

        let reloaded = store.loadAll()
        #expect(reloaded.count == 1)
        #expect(reloaded[0].recipeTerm == "秘制嫩肉")
        #expect(reloaded[0].inventoryTerm == "山姆一号切块")

        var active = ActiveIngredientAliasRegistry.current()
        active.append(added[0])
        ActiveIngredientAliasRegistry.set(active)

        let samItem = makeSnapshot(name: "山姆一号切块", daysLeft: 4, urgency: .fresh)
        let forward = RecipeMatcher.bestMatch(for: "秘制嫩肉", in: [samItem])
        #expect(forward?.item.name == "山姆一号切块")
        #expect(forward?.matchKind == .exact)
        #expect(forward?.isFlexible == false)

        let reverseItem = makeSnapshot(name: "秘制嫩肉", daysLeft: 4, urgency: .fresh)
        let reverse = RecipeMatcher.bestMatch(for: "山姆一号切块", in: [reverseItem])
        #expect(reverse?.item.name == "秘制嫩肉")
        #expect(reverse?.matchKind == .exact)
    }

    @Test func convertAmountIfCompatibleBlocksUnitMismatchAndSplitsFIFOBatches() {
        #expect(RecipeMatcher.convertAmountIfCompatible(amount: 12, from: .gram, to: .pack) == nil)
        #expect(RecipeMatcher.convertFlexibleAmount(amount: 12, rawUnit: "g", to: .pack) == nil)
        #expect(RecipeMatcher.convertFlexibleAmount(amount: 1, rawUnit: "斤", to: .gram) == 500)
        #expect(RecipeMatcher.convertFlexibleAmount(amount: 2, rawUnit: "两", to: .gram) == 100)

        let chiliPacks = InventoryItemSnapshot(
            id: UUID(), name: "小米椒", brand: nil, itemKind: .fresh, categoryTag: "chili",
            zoneName: "冷藏区", zoneType: .chilled, measureMode: .exact, quantity: 3, unit: .pack,
            fuzzyLevel: .full, remainingPercent: 100, isOpened: false, expiryAt: nil,
            daysRemaining: 7, urgency: .fresh, nutrition: .zero, nutritionBasis: .per100g
        )
        let tenderloin = InventoryItemSnapshot(
            id: UUID(), name: "牛里脊", brand: nil, itemKind: .fresh, categoryTag: "beefTenderloin",
            zoneName: "冷藏区", zoneType: .chilled, measureMode: .exact, quantity: 120, unit: .gram,
            fuzzyLevel: .full, remainingPercent: 100, isOpened: false,
            expiryAt: Calendar.current.date(byAdding: .day, value: 1, to: Date()),
            daysRemaining: 1, urgency: .urgent, nutrition: .zero, nutritionBasis: .per100g
        )
        let upperBlade = InventoryItemSnapshot(
            id: UUID(), name: "牛上脑", brand: nil, itemKind: .fresh, categoryTag: "beefGeneric",
            zoneName: "冷藏区", zoneType: .chilled, measureMode: .exact, quantity: 150, unit: .gram,
            fuzzyLevel: .full, remainingPercent: 100, isOpened: false,
            expiryAt: Calendar.current.date(byAdding: .day, value: 5, to: Date()),
            daysRemaining: 5, urgency: .fresh, nutrition: .zero, nutritionBasis: .per100g
        )

        let recipe = RecipeSnapshot(
            id: UUID(), title: "小炒牛肉", summary: "", source: .importedText,
            baseServings: 1, prepMinutes: 15, flavorTags: ["咸鲜"], goalTags: ["增肌"],
            includesInstantFood: false, requiredCookwareCodes: ["wok"],
            ingredients: [
                RecipeIngredient(name: "牛肉", amount: 200, unit: "g"),
                RecipeIngredient(name: "小米辣", amount: 12, unit: "g")
            ],
            steps: [], perServingNutrition: .zero, isFavorite: false, cookedCount: 0, matchReason: nil
        )

        let candidates = RecipeMatcher.buildDeductionCandidates(
            recipe: recipe,
            servings: 1.0,
            inventory: [upperBlade, chiliPacks, tenderloin]
        )
        let tendCand = candidates.first(where: { $0.itemName == "牛里脊" })!
        let bladeCand = candidates.first(where: { $0.itemName == "牛上脑" })!
        let chiliCand = candidates.first(where: { $0.itemName == "小米椒" })!

        #expect(tendCand.suggestedDeduction == 120)
        #expect(bladeCand.suggestedDeduction == 80)
        #expect(tendCand.isSelected == true && bladeCand.isSelected == true)
        #expect(chiliCand.isUnitMismatch == true)
        #expect(chiliCand.suggestedDeduction == 0)
        #expect(chiliCand.isSelected == false)
    }

    @Test func silentDeductionPlanOnlyAutoDeductsExactAndSubtype() {
        let tenderloin = makeSnapshot(name: "牛里脊", daysLeft: 4, urgency: .fresh)
        let greenPepper = InventoryItemSnapshot(
            id: UUID(), name: "青椒", brand: nil, itemKind: .fresh, categoryTag: "greenPepper",
            zoneName: "冷藏区", zoneType: .chilled, measureMode: .exact, quantity: 190, unit: .gram,
            fuzzyLevel: .full, remainingPercent: 100, isOpened: false, expiryAt: nil,
            daysRemaining: 6, urgency: .fresh, nutrition: .zero, nutritionBasis: .per100g
        )
        let basil = makeSnapshot(name: "罗勒", daysLeft: 4, urgency: .fresh)
        let chiliPacks = InventoryItemSnapshot(
            id: UUID(), name: "小米椒", brand: nil, itemKind: .fresh, categoryTag: "chili",
            zoneName: "冷藏区", zoneType: .chilled, measureMode: .exact, quantity: 3, unit: .pack,
            fuzzyLevel: .full, remainingPercent: 100, isOpened: false, expiryAt: nil,
            daysRemaining: 6, urgency: .fresh, nutrition: .zero, nutritionBasis: .per100g
        )
        let soySauce = InventoryItemSnapshot(
            id: UUID(), name: "生抽", brand: nil, itemKind: .condiment, categoryTag: "soySauce",
            zoneName: "常温橱柜", zoneType: .pantry, measureMode: .fuzzyLevel, quantity: 1, unit: .bottle,
            fuzzyLevel: .full, remainingPercent: 100, isOpened: true, expiryAt: nil,
            daysRemaining: 90, urgency: .fresh, nutrition: .zero, nutritionBasis: .per100ml
        )

        let recipe = RecipeSnapshot(
            id: UUID(), title: "过油肉测试", summary: "", source: .importedText,
            baseServings: 1, prepMinutes: 20, flavorTags: ["咸鲜"], goalTags: ["均衡"],
            includesInstantFood: false, requiredCookwareCodes: ["wok"],
            ingredients: [
                RecipeIngredient(name: "牛肉", amount: 100, unit: "g"),
                RecipeIngredient(name: "青椒", amount: 75, unit: "g"),
                RecipeIngredient(name: "红椒", amount: 75, unit: "g"),
                RecipeIngredient(name: "打抛叶", amount: 15, unit: "g"),
                RecipeIngredient(name: "小米辣", amount: 12, unit: "g"),
                RecipeIngredient(name: "生抽", amount: 10, unit: "ml", isPantrySeasoning: true)
            ],
            steps: [], perServingNutrition: .zero, isFavorite: false, cookedCount: 0, matchReason: nil
        )

        let plan = RecipeMatcher.buildSilentDeductionPlan(
            recipe: recipe,
            servings: 1.0,
            inventory: [tenderloin, greenPepper, basil, chiliPacks, soySauce]
        )
        #expect(plan.autoCandidates.count == 2)
        #expect(plan.autoCandidates.first(where: { $0.itemName == "牛里脊" })?.suggestedDeduction == 100)
        #expect(plan.autoCandidates.first(where: { $0.itemName == "青椒" })?.suggestedDeduction == 75)
        #expect(plan.skippedManualCount == 4)
    }

    @Test @MainActor func mealPlanSilentCompleteUncompleteAdjustAndExhaustionRollback() throws {
        let modelContainer = AppModelContainerFactory.makeContainer(inMemory: true)
        let ctx = modelContainer.mainContext
        let invRepo = SwiftDataInventoryRepository(context: ctx)
        let recRepo = SwiftDataRecipeRepository(context: ctx)
        let planRepo = SwiftDataMealPlanRepository(context: ctx)
        let zones = try invRepo.fetchZones()

        let beef = InventoryItem(
            name: "牛里脊",
            itemKind: .fresh,
            zone: zones.first,
            measureMode: .exact,
            quantity: 200,
            unit: .gram
        )
        let chili = InventoryItem(
            name: "小米椒",
            itemKind: .fresh,
            zone: zones.first,
            measureMode: .exact,
            quantity: 3,
            unit: .pack
        )
        try invRepo.addItem(beef)
        try invRepo.addItem(chili)

        let dish = RecipeSnapshot(
            id: UUID(), title: "香菜咖喱碎牛肉", summary: "", source: .importedText,
            baseServings: 1, prepMinutes: 20, flavorTags: ["咸鲜"], goalTags: ["均衡"],
            includesInstantFood: false, requiredCookwareCodes: ["wok"],
            ingredients: [
                RecipeIngredient(name: "牛肉", amount: 200, unit: "g"),
                RecipeIngredient(name: "小米辣", amount: 12, unit: "g")
            ],
            steps: [],
            perServingNutrition: NutritionSnapshot(kcal: 723, proteinG: 45, carbsG: 40, fatG: 42),
            isFavorite: false, cookedCount: 0, matchReason: nil
        )
        _ = try recRepo.upsertRecipe(dish)

        let entry = try planRepo.addOrFillRecipe(
            dateKey: "2026-12-07",
            slot: .lunch,
            targetEntryId: nil,
            recipe: dish,
            servings: 1.0,
            markCompleted: false,
            deducted: false,
            snapshot: []
        )

        // Check off silently: 牛里脊 200g exhausted, 小米椒 3袋 untouched
        let checked = try MealInventoryCoordinator.completeEntrySilently(
            entry: entry,
            deductInventory: true,
            inventoryRepo: invRepo,
            recipeRepo: recRepo,
            mealPlanRepo: planRepo
        )
        #expect(checked.deductedItemsCount == 1)
        #expect(checked.skippedManualCount == 1)
        #expect(entry.isCompleted == true)
        #expect(entry.inventoryDeducted == true)
        #expect(entry.deductionSnapshot.count == 1)
        #expect((try invRepo.fetchItem(id: beef.id))?.status == .consumed)
        #expect((try invRepo.fetchItem(id: beef.id))?.quantity == 0)
        #expect((try invRepo.fetchItem(id: chili.id))?.quantity == 3)
        #expect((try recRepo.fetchRecipe(id: dish.id))?.cookedCount == 1)

        // Uncheck: 牛里脊 revived to 200g active & cookedCount returns to 0
        let unchecked = try MealInventoryCoordinator.uncompleteEntry(
            entry: entry,
            inventoryRepo: invRepo,
            recipeRepo: recRepo,
            mealPlanRepo: planRepo
        )
        #expect(unchecked.restoredItemsCount == 1)
        #expect(entry.isCompleted == false)
        #expect(entry.inventoryDeducted == false)
        #expect(entry.deductionSnapshot.isEmpty)
        #expect((try invRepo.fetchItem(id: beef.id))?.status == .active)
        #expect((try invRepo.fetchItem(id: beef.id))?.quantity == 200)
        #expect((try recRepo.fetchRecipe(id: dish.id))?.cookedCount == 0)

        // Re-check, preview adjustment virtually restores 200g, save 150g without double cookedCount
        _ = try MealInventoryCoordinator.completeEntrySilently(
            entry: entry,
            deductInventory: true,
            inventoryRepo: invRepo,
            recipeRepo: recRepo,
            mealPlanRepo: planRepo
        )
        var previewCandidates = MealInventoryCoordinator.buildAdjustmentCandidates(
            recipe: dish,
            servings: 1.0,
            inventoryRepo: invRepo,
            existingSnapshot: entry.deductionSnapshot
        )
        let beefIdx = previewCandidates.firstIndex(where: { $0.itemId == beef.id })!
        #expect(previewCandidates[beefIdx].currentQuantity == 200)
        #expect(previewCandidates[beefIdx].suggestedDeduction == 200)
        #expect(previewCandidates[beefIdx].isSelected == true)

        previewCandidates[beefIdx].suggestedDeduction = 150
        _ = try MealInventoryCoordinator.completeRecipeFromSheet(
            recipe: dish,
            dateKey: "2026-12-07",
            slot: .lunch,
            targetEntryId: entry.id,
            loggedServings: 1.0,
            logToPlan: true,
            candidates: previewCandidates,
            inventoryRepo: invRepo,
            recipeRepo: recRepo,
            mealPlanRepo: planRepo
        )
        #expect((try invRepo.fetchItem(id: beef.id))?.status == .active)
        #expect((try invRepo.fetchItem(id: beef.id))?.quantity == 50)
        #expect((try recRepo.fetchRecipe(id: dish.id))?.cookedCount == 1)

        // Skipping lunch refunds the 150g back to 200g
        let skipOutcome = try MealInventoryCoordinator.rollbackAndSetSlotSkipped(
            dateKey: "2026-12-07",
            slot: .lunch,
            isSkipped: true,
            inventoryRepo: invRepo,
            recipeRepo: recRepo,
            mealPlanRepo: planRepo
        )
        #expect(skipOutcome?.restoredItemsCount == 1)
        #expect((try invRepo.fetchItem(id: beef.id))?.quantity == 200)
        #expect((try recRepo.fetchRecipe(id: dish.id))?.cookedCount == 0)
    }

    @Test @MainActor func mealPlanSupportsMultipleDishesPerSlotAndLinksPendingEntry() throws {
        let modelContainer = AppModelContainerFactory.makeContainer(inMemory: true)
        let ctx = modelContainer.mainContext
        let invRepo = SwiftDataInventoryRepository(context: ctx)
        let recRepo = SwiftDataRecipeRepository(context: ctx)
        let planRepo = SwiftDataMealPlanRepository(context: ctx)

        let dishA = makeRecipe(title: "香菜咖喱碎牛肉", cookware: ["wok"], ingredients: ["牛肉"])
        let dishB = makeRecipe(title: "蒜蓉西兰花", cookware: ["wok"], ingredients: ["西兰花"])

        let outA = try MealInventoryCoordinator.assignAndOptionallyCompleteRecipe(
            dateKey: "2026-12-07",
            slot: .lunch,
            targetEntryId: nil,
            recipe: dishA,
            servings: 1.0,
            markCompleted: false,
            deductInventory: false,
            inventoryRepo: invRepo,
            recipeRepo: recRepo,
            mealPlanRepo: planRepo
        )
        let outB = try MealInventoryCoordinator.assignAndOptionallyCompleteRecipe(
            dateKey: "2026-12-07",
            slot: .lunch,
            targetEntryId: nil,
            recipe: dishB,
            servings: 1.0,
            markCompleted: true,
            deductInventory: false,
            inventoryRepo: invRepo,
            recipeRepo: recRepo,
            mealPlanRepo: planRepo
        )
        let outCustom = try MealInventoryCoordinator.assignCustomMealWithRollback(
            dateKey: "2026-12-07",
            slot: .lunch,
            targetEntryId: nil,
            title: "无糖豆浆",
            nutrition: NutritionSnapshot(kcal: 110, proteinG: 8, carbsG: 6, fatG: 5),
            markCompleted: true,
            inventoryRepo: invRepo,
            recipeRepo: recRepo,
            mealPlanRepo: planRepo
        )

        let lunchRows = try planRepo.fetchEntries(for: "2026-12-07").filter { $0.slot == .lunch && $0.hasAssignedMeal }
        #expect(lunchRows.count == 3)

        // Pending lookup returns dishA and updates it in place instead of appending a 4th row
        let pending = MealInventoryCoordinator.findMatchingPendingEntry(
            recipeId: dishA.id,
            dateKey: "2026-12-07",
            mealPlanRepo: planRepo
        )
        #expect(pending?.id == outA.entryId)

        _ = try MealInventoryCoordinator.completeRecipeFromSheet(
            recipe: dishA,
            dateKey: "2026-12-07",
            slot: .lunch,
            targetEntryId: pending?.id,
            loggedServings: 1.0,
            logToPlan: true,
            candidates: [],
            inventoryRepo: invRepo,
            recipeRepo: recRepo,
            mealPlanRepo: planRepo
        )
        let afterComplete = try planRepo.fetchEntries(for: "2026-12-07").filter { $0.slot == .lunch && $0.hasAssignedMeal }
        #expect(afterComplete.count == 3)
        let allCompleted = afterComplete.allSatisfy(\.isCompleted)
        #expect(allCompleted)

        // Removing extra rows preserves remaining rows; removing last row leaves 1 clean empty placeholder
        if let eB = try planRepo.fetchEntry(id: outB.entryId!) {
            try planRepo.removeMeal(entry: eB)
        }
        #expect((try planRepo.fetchEntries(for: "2026-12-07").filter { $0.slot == .lunch && $0.hasAssignedMeal }).count == 2)

        if let eA = try planRepo.fetchEntry(id: outA.entryId!) {
            try planRepo.removeMeal(entry: eA)
        }
        if let eC = try planRepo.fetchEntry(id: outCustom.entryId!) {
            try planRepo.removeMeal(entry: eC)
        }
        let finalLunch = try planRepo.fetchEntries(for: "2026-12-07").filter { $0.slot == .lunch }
        #expect(finalLunch.count == 1)
        #expect(finalLunch[0].hasAssignedMeal == false)
    }

    @Test func alwaysAvailableWaterBasicsExcludedFromInventoryCalculations() {
        let excludedNames = [
            "水", "清水", "热水", "温水", "冷水", "凉水", "冰水", "开水", "沸水", "滚水",
            "白开水", "凉白开", "自来水", "饮用水", "纯净水", "冰块", "碎冰",
            "热水（刚烧开）", "清水(没过食材)", "80℃热水", "60度温水", "刚烧开的开水",
            "适量清水", "热水适量", "没过食材的热水", "煮面用水", "焯水用水",
            "热水或温水", "hot water"
        ]
        for name in excludedNames {
            #expect(RecipeMatcher.isAlwaysAvailableBasic(name) == true)
        }

        let trackedNames = [
            "矿泉水", "苏打水", "气泡水", "椰子水", "花椒水", "葱姜水", "水淀粉",
            "盐水", "卤水豆腐", "冰糖", "冰鲜牛肉", "水果黄瓜", "水饺", "水牛奶",
            "清水笋", "开水白菜", "高汤或热水"
        ]
        for name in trackedNames {
            #expect(RecipeMatcher.isAlwaysAvailableBasic(name) == false)
        }

        #expect(RecipeMatcher.hasAlwaysAvailableFallback("高汤或热水") == true)
        #expect(RecipeMatcher.hasAlwaysAvailableFallback("高汤") == false)

        let beef = makeSnapshot(name: "牛肉", daysLeft: 4, urgency: .fresh)
        let broth = makeSnapshot(name: "高汤", daysLeft: 5, urgency: .fresh)
        let purifiedWaterInFridge = InventoryItemSnapshot(
            id: UUID(), name: "纯净水", brand: nil, itemKind: .fresh, categoryTag: "other",
            zoneName: "冷藏区", zoneType: .chilled, measureMode: .exact, quantity: 500, unit: .milliliter,
            fuzzyLevel: .full, remainingPercent: 100, isOpened: false, expiryAt: nil,
            daysRemaining: 30, urgency: .fresh, nutrition: .zero, nutritionBasis: .per100ml
        )

        let soupRecipe = RecipeSnapshot(
            id: UUID(),
            title: "快手牛肉汤面",
            summary: "",
            source: .importedText,
            baseServings: 1,
            prepMinutes: 15,
            flavorTags: ["咸鲜"],
            goalTags: ["均衡"],
            includesInstantFood: false,
            requiredCookwareCodes: ["soup_pot"],
            ingredients: [
                RecipeIngredient(name: "牛肉", amount: 150, unit: "g"),
                RecipeIngredient(name: "热水", amount: 500, unit: "ml", isPantrySeasoning: false),
                RecipeIngredient(name: "冰水（过凉用）", amount: 200, unit: "ml", isPantrySeasoning: true),
                RecipeIngredient(name: "纯净水", amount: 200, unit: "ml", isPantrySeasoning: false),
                RecipeIngredient(name: "80℃温水", amount: 100, unit: "ml", isPantrySeasoning: false),
                RecipeIngredient(name: "高汤或热水", amount: 300, unit: "ml", isPantrySeasoning: false)
            ],
            steps: [],
            perServingNutrition: .zero,
            isFavorite: false,
            cookedCount: 0,
            matchReason: nil
        )

        // Evaluation ignores 热水/冰水/纯净水/80℃温水 and treats fallback 高汤或热水 as non-missing when 高汤 is absent
        let evalWithoutBroth = RecipeMatcher.evaluate(recipe: soupRecipe, availableItems: [beef])
        #expect(evalWithoutBroth.mainMatchRatio == 1.0)
        #expect(evalWithoutBroth.missingNames.isEmpty)
        #expect(evalWithoutBroth.matchedNames == ["牛肉"])

        // When 高汤 is in stock, 高汤或热水 still matches 高汤
        let evalWithBroth = RecipeMatcher.evaluate(recipe: soupRecipe, availableItems: [beef, broth])
        #expect(evalWithBroth.mainMatchRatio == 1.0)
        #expect(evalWithBroth.missingNames.isEmpty)
        #expect(evalWithBroth.matchedNames.contains("高汤或热水"))

        // Ingredient detail badges show alwaysAvailable instead of missing
        let hotWaterState = RecipeMatcher.ingredientMatchState(
            ingredient: RecipeIngredient(name: "热水", amount: 500, unit: "ml"),
            inventory: []
        )
        #expect(hotWaterState == .alwaysAvailable)
        #expect(hotWaterState.label == "免计库存")

        let fallbackMissingState = RecipeMatcher.ingredientMatchState(
            ingredient: RecipeIngredient(name: "高汤或热水", amount: 300, unit: "ml"),
            inventory: []
        )
        #expect(fallbackMissingState == .alwaysAvailable)

        let fallbackMatchedState = RecipeMatcher.ingredientMatchState(
            ingredient: RecipeIngredient(name: "高汤或热水", amount: 300, unit: "ml"),
            inventory: [broth]
        )
        #expect(fallbackMatchedState == .abundant(itemName: "高汤"))

        let mineralWaterState = RecipeMatcher.ingredientMatchState(
            ingredient: RecipeIngredient(name: "矿泉水", amount: 300, unit: "ml"),
            inventory: []
        )
        #expect(mineralWaterState == .missing)

        // Gap analyzer and shopping list omit always-available basics even when seasonings are included
        let gapRecipe = RecipeSnapshot(
            id: UUID(),
            title: "气泡牛肉冷面",
            summary: "",
            source: .importedText,
            baseServings: 1,
            prepMinutes: 15,
            flavorTags: ["酸辣"],
            goalTags: ["均衡"],
            includesInstantFood: false,
            requiredCookwareCodes: ["soup_pot"],
            ingredients: [
                RecipeIngredient(name: "面条", amount: 100, unit: "g"),
                RecipeIngredient(name: "矿泉水", amount: 250, unit: "ml"),
                RecipeIngredient(name: "热水", amount: 500, unit: "ml", isPantrySeasoning: false),
                RecipeIngredient(name: "冰水", amount: 200, unit: "ml", isPantrySeasoning: true),
                RecipeIngredient(name: "高汤或热水", amount: 200, unit: "ml", isPantrySeasoning: false)
            ],
            steps: [],
            perServingNutrition: .zero,
            isFavorite: false,
            cookedCount: 0,
            matchReason: nil
        )
        let gapReport = RecipeGapAnalyzer.analyze(
            selections: [RecipeSelectionItem(recipe: gapRecipe, servings: 1)],
            inventory: []
        )
        let entryNames = gapReport.entries.map(\.displayName)
        #expect(entryNames.contains("面条"))
        #expect(entryNames.contains("矿泉水"))
        #expect(!entryNames.contains("热水"))
        #expect(!entryNames.contains("冰水"))
        #expect(!entryNames.contains("高汤或热水"))
        #expect(gapReport.missingMainCount == 2)
        #expect(gapReport.missingSeasoningCount == 0)

        let shopping = RecipeGapAnalyzer.formatShoppingList(
            report: gapReport,
            includeSeasonings: true,
            includeOptional: true
        )
        #expect(shopping.contains("面条"))
        #expect(shopping.contains("矿泉水"))
        #expect(!shopping.contains("热水"))
        #expect(!shopping.contains("冰水"))

        // Deduction candidates never deduct always-available water even if an item with that name exists
        let candidates = RecipeMatcher.buildDeductionCandidates(
            recipe: soupRecipe,
            servings: 1.0,
            inventory: [beef, purifiedWaterInFridge]
        )
        #expect(candidates.count == 1)
        #expect(candidates[0].itemName == "牛肉")

        let silentPlan = RecipeMatcher.buildSilentDeductionPlan(
            recipe: soupRecipe,
            servings: 1.0,
            inventory: [beef, purifiedWaterInFridge]
        )
        #expect(silentPlan.autoCandidates.count == 1)
        #expect(silentPlan.autoCandidates[0].itemName == "牛肉")
        #expect(silentPlan.skippedManualCount == 0)

        #expect(LocalRecipeTextParser.estimateIngredientKcal(
            name: "热水",
            amount: 500,
            unit: "ml",
            isSeasoning: false,
            rules: []
        ) == 0)
    }

    @Test func cloudSyncConfigNormalizesURLAndWebSocketScheme() {
        let bare = CloudSyncConfig(
            serverURL: "food.example.com/",
            isEnabled: true,
            deviceId: "ios-test123",
            lastServerSeq: 0,
            lastSyncedAtMs: nil
        )
        #expect(bare.normalizedBaseURL?.absoluteString == "https://food.example.com")
        #expect(bare.webSocketURL?.absoluteString == "wss://food.example.com/ws?deviceId=ios-test123")

        let local = CloudSyncConfig(
            serverURL: "http://127.0.0.1:8787/",
            isEnabled: true,
            deviceId: "ios-local",
            lastServerSeq: 12,
            lastSyncedAtMs: nil
        )
        #expect(local.normalizedBaseURL?.absoluteString == "http://127.0.0.1:8787")
        #expect(local.webSocketURL?.absoluteString == "ws://127.0.0.1:8787/ws?deviceId=ios-local")
    }

    @Test func cloudSyncOutboxCapturesUpsertsDeletesAndPreventsEcho() throws {
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("freshgrid-outbox-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        let outbox = SyncOutboxStore(fileURL: tmpURL)
        let zoneId = UUID().uuidString
        let zoneV1 = SyncStorageZoneDTO(
            id: zoneId, name: "冷藏区", zoneTypeRaw: "chilled", temperatureLabel: "4-8°C",
            sortOrder: 0, columnSpan: 2, heightWeight: 1.4, iconName: "refrigerator",
            isArchived: false, updatedAtMs: 1000
        )
        let snapV1 = try SyncSnapshotItem.make(entityType: .storageZone, entityId: zoneId, updatedAtMs: 1000, dto: zoneV1)

        // First capture enqueues upsert
        let enqueued1 = outbox.captureLocalDiff(currentItems: [snapV1], nowMs: 1000)
        #expect(enqueued1 == 1)
        #expect(outbox.pendingCount == 1)
        #expect(outbox.pendingChanges.first?.op == .upsert)

        // Identical second capture produces zero new diffs
        let enqueuedSame = outbox.captureLocalDiff(currentItems: [snapV1], nowMs: 1500)
        #expect(enqueuedSame == 0)

        // Acknowledge clears pending queue while keeping known hashes
        outbox.acknowledge(outbox.pendingChanges)
        #expect(outbox.pendingCount == 0)

        // Modifying same zone enqueues updated upsert
        var zoneV2 = zoneV1
        zoneV2.name = "保鲜冷藏区"
        zoneV2.updatedAtMs = 2000
        let snapV2 = try SyncSnapshotItem.make(entityType: .storageZone, entityId: zoneId, updatedAtMs: 2000, dto: zoneV2)
        let enqueued2 = outbox.captureLocalDiff(currentItems: [snapV2], nowMs: 2000)
        #expect(enqueued2 == 1)
        outbox.acknowledge(outbox.pendingChanges)

        // Deleting zone locally emits explicit delete tombstone
        let enqueuedDelete = outbox.captureLocalDiff(currentItems: [], nowMs: 3000)
        #expect(enqueuedDelete == 1)
        #expect(outbox.pendingChanges.first?.op == .delete)
        #expect(outbox.pendingChanges.first?.deletedAtMs == 3000)

        // Re-reading from disk preserves pending tombstone across app restart
        let reloaded = SyncOutboxStore(fileURL: tmpURL)
        #expect(reloaded.pendingCount == 1)
        #expect(reloaded.pendingChanges.first?.op == .delete)

        // Resetting known hashes after remote apply suppresses echo
        reloaded.resetKnownHashes(from: [snapV2], clearPending: true)
        #expect(reloaded.pendingCount == 0)
        #expect(reloaded.captureLocalDiff(currentItems: [snapV2], nowMs: 4000) == 0)
    }

    @Test @MainActor func cloudSyncEngineAppliesRemoteZonesItemsRecipesAndTombstones() throws {
        let modelContainer = AppModelContainerFactory.makeContainer(inMemory: true)
        let outboxURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("freshgrid-engine-outbox-\(UUID().uuidString).json")
        let consumableURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("freshgrid-engine-consumables-\(UUID().uuidString).json")
        let aliasKey = "freshgrid.test.aliases.\(UUID().uuidString)"
        let suiteName = "freshgrid.test.sync.\(UUID().uuidString)"
        defer {
            try? FileManager.default.removeItem(at: outboxURL)
            try? FileManager.default.removeItem(at: consumableURL)
            UserDefaults.standard.removeObject(forKey: aliasKey)
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }

        let consumableStore = ConsumableCountdownStore(fileURL: consumableURL)
        let aliasStore = IngredientAliasStore(storageKey: aliasKey)
        let engine = CloudSyncEngine(
            modelContainer: modelContainer,
            configStore: CloudSyncConfigStore(defaultsSuiteName: suiteName),
            outboxStore: SyncOutboxStore(fileURL: outboxURL),
            consumableStore: consumableStore,
            aliasStore: aliasStore
        )

        let zoneUUID = UUID()
        let itemUUID = UUID()
        let recipeUUID = UUID()
        let consumableUUID = UUID()

        let zoneDTO = SyncStorageZoneDTO(
            id: zoneUUID.uuidString, name: "冷藏区", zoneTypeRaw: "chilled", temperatureLabel: "4-8°C",
            sortOrder: 0, columnSpan: 2, heightWeight: 1.4, iconName: "refrigerator",
            isArchived: false, updatedAtMs: 5000
        )
        let itemDTO = SyncInventoryItemDTO(
            id: itemUUID.uuidString, name: "鲜牛奶", brand: "每日鲜语", itemKindRaw: "fresh",
            foodGroupRaw: "eggDairy", categoryTag: "milk", zoneId: zoneUUID.uuidString,
            measureModeRaw: "exact", quantity: 950, unitRaw: "ml", fuzzyLevelRaw: "full",
            remainingPercent: 100, isOpened: false, openedAtMs: nil, addedAtMs: 5000,
            suggestedExpiryAtMs: 6000, expiryAtMs: 6000, expirySourceRaw: "manual",
            nutritionBasisRaw: "per100ml", gramsPerUnit: nil, kcal: 64, proteinG: 3.6,
            carbsG: 4.8, fatG: 3.5, unitPrice: nil, totalPrice: 19.9, currencyCode: "CNY",
            barcode: "6901234567890", coverFileName: nil, coverStyleRaw: "symbol",
            bowlTemplateId: nil, statusRaw: "active", notes: "来自 Web 端同步", updatedAtMs: 5000
        )
        let recipeDTO = SyncRecipeDTO(
            id: recipeUUID.uuidString, title: "番茄鸡蛋面", summary: "快手晚餐", sourceRaw: "manual",
            baseServings: 1, prepMinutes: 12, flavorTags: ["咸鲜"], goalTags: ["均衡"],
            includesInstantFood: false, requiredCookwareCodes: ["soup_pot"],
            ingredients: [RecipeIngredient(name: "番茄", amount: 2, unit: "个")],
            steps: [RecipeStep(index: 1, phase: "煮制", instruction: "水开下面", timerSeconds: 180)],
            qualityStandards: nil, perServingKcal: 420, perServingProteinG: 18,
            perServingCarbsG: 62, perServingFatG: 10, coverFileName: nil,
            isFavorite: true, cookedCount: 2, folderName: "快手面", createdAtMs: 5000, updatedAtMs: 5000
        )
        let consumableDTO = SyncConsumableDTO(
            id: consumableUUID.uuidString, name: "净水器滤芯", category: "waterFilter",
            iconName: "drop.fill", cycleDays: 180, lastReplacedAtMs: 5000, remindLeadDays: 14,
            reminderEnabled: true, replacedCount: 1, historyDatesMs: [], notes: "", updatedAtMs: 5000
        )

        let incoming: [SyncChangeWire] = [
            // Intentionally put item before zone to verify Engine sorts zones first
            SyncChangeWire(
                seq: 1, entityType: .inventoryItem, entityId: itemUUID.uuidString, op: .upsert,
                payload: try SyncJSONValue.encodeDTO(itemDTO), updatedAtMs: 5000, deletedAtMs: nil, originDeviceId: "web-1"
            ),
            SyncChangeWire(
                seq: 2, entityType: .storageZone, entityId: zoneUUID.uuidString, op: .upsert,
                payload: try SyncJSONValue.encodeDTO(zoneDTO), updatedAtMs: 5000, deletedAtMs: nil, originDeviceId: "web-1"
            ),
            SyncChangeWire(
                seq: 3, entityType: .recipe, entityId: recipeUUID.uuidString, op: .upsert,
                payload: try SyncJSONValue.encodeDTO(recipeDTO), updatedAtMs: 5000, deletedAtMs: nil, originDeviceId: "web-1"
            ),
            SyncChangeWire(
                seq: 4, entityType: .consumable, entityId: consumableUUID.uuidString, op: .upsert,
                payload: try SyncJSONValue.encodeDTO(consumableDTO), updatedAtMs: 5000, deletedAtMs: nil, originDeviceId: "web-1"
            )
        ]

        engine.applyRemoteChanges(incoming)

        let ctx = modelContainer.mainContext
        let fetchedItems = try ctx.fetch(FetchDescriptor<InventoryItem>())
        #expect(fetchedItems.count == 1)
        #expect(fetchedItems.first?.name == "鲜牛奶")
        #expect(fetchedItems.first?.zone?.id == zoneUUID)

        let fetchedRecipes = try ctx.fetch(FetchDescriptor<Recipe>())
        let syncedRecipe = fetchedRecipes.first(where: { $0.id == recipeUUID })
        #expect(syncedRecipe != nil)
        #expect(syncedRecipe?.title == "番茄鸡蛋面")
        #expect(syncedRecipe?.folderName == "快手面")

        let fetchedConsumables = consumableStore.loadAll()
        #expect(fetchedConsumables.count == 1)
        #expect(fetchedConsumables.first?.name == "净水器滤芯")

        // Verify delete tombstone removes item and consumable cleanly
        engine.applyRemoteChanges([
            SyncChangeWire(
                seq: 5, entityType: .inventoryItem, entityId: itemUUID.uuidString, op: .delete,
                payload: nil, updatedAtMs: 6000, deletedAtMs: 6000, originDeviceId: "web-1"
            ),
            SyncChangeWire(
                seq: 6, entityType: .consumable, entityId: consumableUUID.uuidString, op: .delete,
                payload: nil, updatedAtMs: 6000, deletedAtMs: 6000, originDeviceId: "web-1"
            )
        ])

        let remainingItems = try ctx.fetch(FetchDescriptor<InventoryItem>())
        #expect(remainingItems.isEmpty)
        #expect(consumableStore.loadAll().isEmpty)
    }

    // MARK: - StapleFoodCatalog

    @Test func stapleFoodCatalogScalesCustomWeightAndSuggestsBudgetGrams() {
        let rice = StapleFoodCatalog.defaultPreset
        #expect(rice.id == "cooked_white_rice")

        let bowl = rice.nutrition(forGrams: 150)
        #expect(abs(bowl.kcal - 174.0) < 0.01)
        #expect(abs(bowl.proteinG - 3.9) < 0.01)
        #expect(abs(bowl.carbsG - 38.9) < 0.01)
        #expect(abs(bowl.fatG - 0.5) < 0.01)
        #expect(rice.formattedTitle(forGrams: 150) == "熟白米饭 150g")
        #expect(rice.formattedTitle(forGrams: 125.5) == "熟白米饭 125.5g")

        let clampedZero = rice.nutrition(forGrams: -50)
        #expect(clampedZero.kcal == 0)
        #expect(clampedZero.carbsG == 0)

        let rawRice = StapleFoodCatalog.preset(id: "raw_white_rice")
        #expect(rawRice != nil)
        if let rawRice {
            let raw75 = rawRice.nutrition(forGrams: 75)
            #expect(abs(raw75.kcal - 259.5) < 0.01)
            #expect(abs(raw75.carbsG - 57.8) < 0.01)
        }

        #expect(StapleFoodCatalog.suggestedGrams(for: rice, targetKcal: 232) == 200)
        #expect(StapleFoodCatalog.suggestedGrams(for: rice, targetKcal: 20) == nil)
        #expect(StapleFoodCatalog.suggestedGrams(for: rice, targetKcal: 1200) == 400)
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
