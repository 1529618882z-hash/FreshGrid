import Foundation
import UIKit

enum AIServiceError: Error, LocalizedError, Sendable {
    case notConfigured
    case invalidEndpoint
    case unauthorized
    case timeout
    case httpError(statusCode: Int, message: String)
    case emptyResponse
    case invalidJSON(detail: String)
    case networkFailure(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "尚未配置 AI 接口与 API Key，请前往「厨房 > AI 模型配置」填写。"
        case .invalidEndpoint:
            return "Base URL 格式无效，请检查地址是否以 https:// 或 http:// 开头。"
        case .unauthorized:
            return "接口鉴权失败，请检查 API Key 是否有效或余额是否充足。"
        case .timeout:
            return "AI 接口请求超时，请检查网络连接后重试。"
        case .httpError(let status, let message):
            return "接口返回异常状态 \(status)：\(message)"
        case .emptyResponse:
            return "模型未返回有效文本内容。"
        case .invalidJSON(let detail):
            return "模型返回 JSON 解析失败：\(detail)"
        case .networkFailure(let detail):
            return "网络请求失败：\(detail)"
        }
    }
}

enum ImageCompressor {
    /// Scales image so the longest side is at most `maxDimension` and encodes as JPEG.
    static func compressedJPEGData(from rawData: Data, maxDimension: CGFloat = 1280, quality: CGFloat = 0.75) -> Data {
        guard let image = UIImage(data: rawData) else { return rawData }
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > 0 else { return rawData }

        let targetSize: CGSize
        if longest > maxDimension {
            let scale = maxDimension / longest
            targetSize = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        } else {
            targetSize = size
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            UIColor.white.setFill()
            UIRectFill(CGRect(origin: .zero, size: targetSize))
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return rendered.jpegData(compressionQuality: quality) ?? rawData
    }
}

struct OpenAICompatibleAIService: AIServiceProtocol {
    private let configStore: AIConfigurationStore
    private let timeoutSeconds: TimeInterval

    init(configStore: AIConfigurationStore = AIConfigurationStore(), timeoutSeconds: TimeInterval = 60) {
        self.configStore = configStore
        self.timeoutSeconds = timeoutSeconds
    }

    func testConnection() async throws -> (latencyMs: Int, model: String) {
        let config = try requireConfig()
        let start = Date()
        let content = try await sendChatRequest(
            config: config,
            model: config.textModel,
            systemPrompt: "你是连通性检测助手，只输出 JSON：{\"ok\":true}",
            userText: "ping",
            imagesJPEGData: [],
            temperature: 0,
            maxTokens: 32
        )
        let cleaned = JSONPayloadCleaner.extractJSONString(from: content)
        if cleaned.isEmpty {
            throw AIServiceError.emptyResponse
        }
        let elapsed = Int(Date().timeIntervalSince(start) * 1000)
        return (elapsed, config.textModel)
    }

    func estimateShelfLifeDays(
        name: String,
        itemKind: InventoryItemKind,
        zoneType: StorageZoneType,
        isOpened: Bool
    ) async throws -> Int {
        let config = try requireConfig()
        let systemPrompt = """
        你是食品安全与储存期限估算助手。请根据食材/商品名称、大类、存放温区与开封状态，给出保守合理的家庭建议保存天数。
        严格只输出 JSON 对象，不得包含多余解释：{"days": 整数}
        """
        let userText = "名称：\(name)\n大类：\(itemKind.title)\n温区：\(zoneType.title) \(zoneType.defaultTemperatureLabel)\n开封状态：\(isOpened ? "已开封" : "未开封")"
        let raw = try await sendChatRequest(
            config: config,
            model: config.textModel,
            systemPrompt: systemPrompt,
            userText: userText,
            imagesJPEGData: [],
            temperature: 0.1,
            maxTokens: 64
        )
        struct DaysResponse: Decodable { let days: Int }
        let decoded = try decodeJSON(DaysResponse.self, from: raw)
        return max(1, min(1095, decoded.days))
    }

    func estimateFoodNutrition(
        name: String,
        foodGroup: FoodCategoryGroup,
        zoneType: StorageZoneType,
        isOpened: Bool
    ) async throws -> EstimatedFoodInfo {
        let config = try requireConfig()
        let systemPrompt = """
        你是中国食物成分表与食品安全营养估算助手。请根据食材或食品名称，给出每 100g（液体为每 100ml）的准确参考热量与三大营养素、最匹配的分类代码以及家庭保守保存天数。
        foodGroup 仅使用：meat, poultry, seafood, vegetable, mushroom, fruit, eggDairy, tofu, grain, condiment, oil, pickle, instantMeal, frozenFood, dryNut, beverage, leftover, other。
        basis 仅使用：per100g, per100ml, perServing, perPiece。
        注意区分干制品与熟制品热量（例如干拉条子面约 345 kcal/100g，熟面约 130 kcal/100g）。
        严格只输出 JSON 对象：
        {
          "basis": "per100g",
          "kcal": 数值,
          "proteinG": 数值,
          "carbsG": 数值,
          "fatG": 数值,
          "foodGroup": "grain",
          "suggestedShelfLifeDays": 整数,
          "note": "简短依据如按干面条估算"
        }
        """
        let userText = "食材名称：\(name)\n当前分类：\(foodGroup.title)\n存放温区：\(zoneType.title) \(zoneType.defaultTemperatureLabel)\n开封状态：\(isOpened ? "已开封" : "未开封")"
        let raw = try await sendChatRequest(
            config: config,
            model: config.textModel,
            systemPrompt: systemPrompt,
            userText: userText,
            imagesJPEGData: [],
            temperature: 0.1,
            maxTokens: 240
        )
        struct RawFoodInfo: Decodable {
            let basis: String?
            let kcal: Double?
            let proteinG: Double?
            let carbsG: Double?
            let fatG: Double?
            let foodGroup: String?
            let suggestedShelfLifeDays: Int?
            let note: String?
        }
        let decoded = try decodeJSON(RawFoodInfo.self, from: raw)
        return EstimatedFoodInfo(
            nutrition: NutritionSnapshot(
                kcal: max(0, (decoded.kcal ?? 0).rounded()),
                proteinG: max(0, ((decoded.proteinG ?? 0) * 10).rounded() / 10),
                carbsG: max(0, ((decoded.carbsG ?? 0) * 10).rounded() / 10),
                fatG: max(0, ((decoded.fatG ?? 0) * 10).rounded() / 10)
            ),
            basis: NutritionBasis(rawValue: decoded.basis ?? "") ?? .per100g,
            suggestedFoodGroup: FoodCategoryGroup(rawValue: decoded.foodGroup ?? "") ?? foodGroup,
            suggestedShelfLifeDays: decoded.suggestedShelfLifeDays.map { max(1, min(1095, $0)) },
            note: decoded.note
        )
    }

    func recognizeItems(imagesJPEGData: [Data], barcodeHint: String?) async throws -> [RecognizedItemDraft] {
        let config = try requireConfig()
        let compressed = imagesJPEGData.prefix(2).map { ImageCompressor.compressedJPEGData(from: $0) }
        let systemPrompt = """
        你是食品与营养成分表视觉识别助手。请识别图片中的生鲜食材、酱料调味品或预包装速食简餐，以及包装上的营养成分表。
        注意：中国营养成分表常见能量单位为千焦 kJ，请务必换算为千卡 kcal（1 kcal = 4.184 kJ）。
        严格只输出 JSON，不要包含 Markdown 说明：
        {
          "items": [
            {
              "name": "商品或食材中文名",
              "brand": "品牌名或null",
              "itemKind": "fresh|condiment|instantMeal",
              "categoryTag": "英文小驼峰分类如chickenBreast/soySauce/instantNoodle/other",
              "quantity": 数值,
              "unit": "g|kg|ml|l|piece|pack|bottle|serving",
              "nutritionBasis": "per100g|per100ml|perServing|perPiece",
              "kcal": 数值,
              "proteinG": 数值,
              "carbsG": 数值,
              "fatG": 数值,
              "suggestedZoneType": "chilled|softFreeze|frozen|pantry",
              "suggestedShelfLifeDays": 整数或null,
              "confidence": 0到1小数
            }
          ]
        }
        """
        var prompt = "请识别图片中的全部食品信息并提取营养数值。"
        if let barcodeHint, !barcodeHint.isEmpty {
            prompt += " 关联条形码：\(barcodeHint)。"
        }

        let raw = try await sendChatRequest(
            config: config,
            model: config.effectiveVisionModel,
            systemPrompt: systemPrompt,
            userText: prompt,
            imagesJPEGData: compressed,
            temperature: 0.2,
            maxTokens: 1200
        )

        let payload = try decodeJSON(RawVisionItemsResponse.self, from: raw)
        return payload.items.compactMap { $0.toDraft(barcodeHint: barcodeHint) }
    }

    func parseReceipt(imagesJPEGData: [Data]) async throws -> (merchant: String?, items: [RecognizedItemDraft]) {
        let config = try requireConfig()
        let compressed = imagesJPEGData.prefix(2).map { ImageCompressor.compressedJPEGData(from: $0) }
        let systemPrompt = """
        你是购物小票与线上买菜订单截图解析助手。请忽略满减、配送费、购物袋与非食品日用品，仅提取可入库的食材、酱料与速食商品。
        严格只输出 JSON：
        {
          "merchant": "商户名或null",
          "items": [
            {
              "name": "商品名",
              "itemKind": "fresh|condiment|instantMeal",
              "categoryTag": "分类标签如tomato/egg/soySauce/other",
              "quantity": 数值,
              "unit": "g|kg|ml|l|piece|pack|bottle|serving",
              "totalPrice": 实付金额数字或null,
              "suggestedZoneType": "chilled|softFreeze|frozen|pantry",
              "suggestedShelfLifeDays": 整数或null,
              "confidence": 0到1小数
            }
          ]
        }
        """
        let raw = try await sendChatRequest(
            config: config,
            model: config.effectiveVisionModel,
            systemPrompt: systemPrompt,
            userText: "请批量提取这张小票或订单截图中的食品条目、数量、单位与实付价格。",
            imagesJPEGData: compressed,
            temperature: 0.1,
            maxTokens: 1600
        )

        let payload = try decodeJSON(RawReceiptResponse.self, from: raw)
        let drafts = payload.items.compactMap { $0.toDraft(barcodeHint: nil) }
        return (payload.merchant, drafts)
    }

    func recommendRecipes(
        inventory: [InventoryItemSnapshot],
        ownedCookwareNames: [String],
        filter: RecommendationFilter,
        remainingDailyBudget: NutritionSnapshot?
    ) async throws -> [RecipeSnapshot] {
        let config = try requireConfig()
        let systemPrompt = """
        你是家庭厨房与减脂配餐专家，擅长一人食、电饭煲一锅出、电蒸锅快手菜以及生鲜搭配速食简餐。
        请严格根据用户提供的厨具、筛选条件与可选库存，生成恰好 3 道可量化、步骤精炼的中文食谱（每道 3-6 步，文字简洁不冗长）。
        若用户提供了已拥有厨具列表且开启限制，绝对不要推荐需要未拥有厨具的菜品。
        requiredCookwareCodes 仅使用以下标准代码：rice_cooker, steamer, wok, nonstick_pan, soup_pot, air_fryer, microwave, oven, induction, blender, health_pot, no_cook。
        严禁输出 Markdown 代码块、解释文字或思考标签，严格只输出紧凑合法的 JSON 对象（所有数值字段均为纯数字，不要带引号或单位）：
        {"recipes":[{"title":"菜名","summary":"一句简短亮点","baseServings":1,"prepMinutes":15,"flavorTags":["咸鲜"],"goalTags":["均衡"],"includesInstantFood":false,"requiredCookwareCodes":["wok"],"matchReason":"推荐理由","ingredients":[{"name":"食材名","amount":150,"unit":"g","group":"主料|配菜辅料|肉类腌料|酱汁料汁|炒制调料|炒制用油|出锅点缀","note":null,"isOptional":false,"isPantrySeasoning":false,"estimatedKcal":180}],"steps":[{"index":1,"phase":"备菜切配|腌制上浆|调制料汁|焯水煮面|炒制|收汁出锅","instruction":"精炼步骤描述","timerSeconds":180}],"qualityStandards":{"color":"色泽","texture":"口感","taste":"味道","state":"状态"},"perServingKcal":420,"perServingProteinG":32,"perServingCarbsG":40,"perServingFatG":14}]}
        """

        var lines: [String] = []
        lines.append("用餐人数：\(filter.servings) 人")
        lines.append("口味倾向：\(filter.flavor.rawValue)")
        lines.append("饮食目标：\(filter.goal?.title ?? "不限")")
        lines.append("库存策略：\(filter.strategy.title)")
        lines.append("餐食形态：\(filter.mealStyle.rawValue)")
        lines.append("耗时上限：\(filter.maxPrepMinutes.title)")
        if let pinned = filter.pinnedCookwareCode, !pinned.isEmpty {
            lines.append("必须使用厨具代码：\(pinned)")
        }
        if filter.restrictToOwnedCookware && !ownedCookwareNames.isEmpty {
            lines.append("仅限使用已拥有厨具：\(ownedCookwareNames.joined(separator: "、"))")
        }
        if let budget = remainingDailyBudget, budget.kcal > 0 {
            lines.append("今日剩余营养预算参考：\(Int(budget.kcal)) kcal，蛋白 \(Int(budget.proteinG))g，碳水 \(Int(budget.carbsG))g，脂肪 \(Int(budget.fatG))g")
        }

        if filter.strategy == .randomNoInventory {
            lines.append("模式说明：免库存随机灵感模式，无需局限当前冰箱库存，鼓励给出快手实用的一人食或电饭煲灵感。")
        } else {
            let active = inventory.filter(\.isAvailableForCooking).prefix(40)
            let expiring = active.filter { $0.urgency == .urgent || $0.urgency == .soon }
            if !expiring.isEmpty {
                let text = expiring.map { "\($0.name)(\($0.formattedAmount), 剩\($0.daysRemaining ?? 0)天)" }.joined(separator: "、")
                lines.append("临期优先消耗：\(text)")
            }
            if active.isEmpty {
                lines.append("当前库存为空，请推荐食材常见且易采购的快手食谱。")
            } else {
                let text = active.map { "\($0.name)[\($0.itemKind.title)]:\($0.formattedAmount)" }.joined(separator: "；")
                lines.append("当前在库清单：\(text)")
            }
        }

        let envelope = try await sendChatRequestEnvelope(
            config: config,
            model: config.textModel,
            systemPrompt: systemPrompt,
            userText: lines.joined(separator: "\n"),
            imagesJPEGData: [],
            temperature: 0.45,
            maxTokens: 4096
        )

        return try decodeRecommendedRecipes(from: envelope.content, finishReason: envelope.finishReason)
    }

    func parseRecipeText(_ rawText: String) async throws -> RecipeSnapshot {
        let config = try requireConfig()
        let systemPrompt = Self.sopSystemPrompt(modeInstruction: "无论用户输入的是口语语音转写、松散菜谱文案，还是已有 SOP 模板，都请统一整理并量化为标准 SOP JSON 格式。")
        let envelope = try await sendChatRequestEnvelope(
            config: config,
            model: config.textModel,
            systemPrompt: systemPrompt,
            userText: rawText,
            imagesJPEGData: [],
            temperature: 0.15,
            maxTokens: 4096
        )
        let decoded = try decodeJSON(RawGeneratedRecipe.self, from: envelope.content, finishReason: envelope.finishReason)
        var snapshot = decoded.toSnapshot()
        snapshot.source = .importedText
        return snapshot
    }

    func optimizeRecipeSOP(_ recipe: RecipeSnapshot) async throws -> RecipeSnapshot {
        let config = try requireConfig()
        let systemPrompt = Self.sopSystemPrompt(modeInstruction: "请对下面这道已有菜谱做完整 SOP 规范化优化：精确拆分并命名每条食材的语义分组（区分主料、配菜辅料、肉类腌料、酱汁料汁、炒制调料、炒制用油、煮制底料、出锅点缀等），精确为每一步分配清晰阶段名（绝不留空），修正每条食材的 isPantrySeasoning 与 isOptional 标记，补全缺失的每条食材 estimatedKcal 与单份三大营养素，补全步骤计时 timerSeconds 与成品标准。保留原菜品的核心食材与风味，不随意增删主料。")

        let currentSOP = LocalRecipeTextParser.formatAsSOP(recipe, servings: recipe.baseServings)
        let envelope = try await sendChatRequestEnvelope(
            config: config,
            model: config.textModel,
            systemPrompt: systemPrompt,
            userText: currentSOP,
            imagesJPEGData: [],
            temperature: 0.15,
            maxTokens: 4096
        )
        let decoded = try decodeJSON(RawGeneratedRecipe.self, from: envelope.content, finishReason: envelope.finishReason)
        var optimized = decoded.toSnapshot()
        // Preserve original identity, folder assignment & user metadata
        optimized.id = recipe.id
        optimized.source = recipe.source
        optimized.isFavorite = recipe.isFavorite
        optimized.cookedCount = recipe.cookedCount
        optimized.folderName = recipe.folderName
        return optimized
    }

    func estimateRecipeNutrition(
        title: String,
        servings: Int,
        ingredients: [RecipeIngredient]
    ) async throws -> (ingredients: [RecipeIngredient], perServing: NutritionSnapshot) {
        let config = try requireConfig()
        let systemPrompt = """
        你是中国食物成分表营养精算助手。根据菜谱名称、总份数与食材明细列表，按序号逐条估算该条食材实际用量对应的总热量 estimatedKcal（单位 kcal），并汇总计算「单人份」的总热量与三大营养素。
        规则：
        1. 严禁因为特色食材（如干拉条子面、黄喉、碱水面、打抛叶、鱼露、小苏打等）不常见就填 0；食盐/清水/小苏打等确实无热量填 0，其余食材必须给出合理估算。
        2. 严格区分干重与熟重（如干拉条子面 85g 约 295 kcal）。
        3. 返回的 items 数量与 index 必须与输入一一对应。
        严格只输出 JSON 对象：
        {
          "items": [
            {"index": 0, "estimatedKcal": 数值}
          ],
          "perServingKcal": 数值,
          "perServingProteinG": 数值,
          "perServingCarbsG": 数值,
          "perServingFatG": 数值
        }
        """

        let lines = ingredients.enumerated().map { idx, ing in
            let amt = ing.amount > 0 ? "\(ing.amount)\(ing.unit)" : "适量"
            let note = (ing.note?.isEmpty == false) ? "（\(ing.note!)）" : ""
            return "\(idx). \(ing.name) \(amt)\(note)"
        }.joined(separator: "\n")

        let userText = "菜名：\(title.isEmpty ? "未命名菜谱" : title)\n总份数：\(max(1, servings)) 份\n食材明细：\n\(lines)"
        let envelope = try await sendChatRequestEnvelope(
            config: config,
            model: config.textModel,
            systemPrompt: systemPrompt,
            userText: userText,
            imagesJPEGData: [],
            temperature: 0.1,
            maxTokens: 2048
        )

        struct RawNutriItem: Decodable {
            let index: Int
            let estimatedKcal: Double?

            enum CodingKeys: String, CodingKey { case index, estimatedKcal }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                self.index = c.decodeFlexibleInt(forKey: .index) ?? -1
                self.estimatedKcal = c.decodeFlexibleDouble(forKey: .estimatedKcal)
            }
        }
        struct RawRecipeNutriResponse: Decodable {
            let items: [RawNutriItem]?
            let perServingKcal: Double?
            let perServingProteinG: Double?
            let perServingCarbsG: Double?
            let perServingFatG: Double?

            enum CodingKeys: String, CodingKey {
                case items, perServingKcal, perServingProteinG, perServingCarbsG, perServingFatG
            }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                self.items = try? c.decodeIfPresent([RawNutriItem].self, forKey: .items)
                self.perServingKcal = c.decodeFlexibleDouble(forKey: .perServingKcal)
                self.perServingProteinG = c.decodeFlexibleDouble(forKey: .perServingProteinG)
                self.perServingCarbsG = c.decodeFlexibleDouble(forKey: .perServingCarbsG)
                self.perServingFatG = c.decodeFlexibleDouble(forKey: .perServingFatG)
            }
        }

        let decoded = try decodeJSON(RawRecipeNutriResponse.self, from: envelope.content, finishReason: envelope.finishReason)
        var updated = ingredients
        for entry in (decoded.items ?? []) {
            if entry.index >= 0 && entry.index < updated.count, let kcal = entry.estimatedKcal {
                updated[entry.index].estimatedKcal = max(0, kcal.rounded())
            }
        }
        let summedKcal = updated.reduce(0.0) { $0 + $1.estimatedKcal } / Double(max(1, servings))
        let finalPerServingKcal = (decoded.perServingKcal ?? 0) > 0 ? decoded.perServingKcal!.rounded() : summedKcal.rounded()
        let perServing = NutritionSnapshot(
            kcal: max(0, finalPerServingKcal),
            proteinG: max(0, (decoded.perServingProteinG ?? 0).rounded()),
            carbsG: max(0, (decoded.perServingCarbsG ?? 0).rounded()),
            fatG: max(0, (decoded.perServingFatG ?? 0).rounded())
        )
        return (updated, perServing)
    }

    private static func sopSystemPrompt(modeInstruction: String) -> String {
        """
        你是标准厨房 SOP 食谱结构化专家。\(modeInstruction)
        强制规则：
        1. 像「小米辣4根，约12g」必须合并为一条食材：name="小米辣", amount=12, unit="g", note="4根"，严禁拆成两条。
        2. 像「熟米饭150—180g」取中间值 amount=165, unit="g", note="150-180g"。
        3. 【食材分组 group 必填且语义清晰】请根据实际烹饪用途细分，例如：主料、配菜辅料、肉类腌料、酱汁料汁、炒制调料、炒制用油、煮面汤底、出锅点缀。例如给牛肉腌制用的生抽/淀粉/小苏打放「肉类腌料」，提前混匀的炒面汁/碗汁放「酱汁料汁」，同一调料若既用于腌肉又用于炒制请拆为两条各自归入对应分组。
        4. 【isPantrySeasoning 严谨判断】仅对油、盐、糖、生抽、老抽、蚝油、醋、料酒、鱼露、淀粉、小苏打、胡椒、孜然等常备基础调味品设为 true；严禁把肉类、鱼虾、蛋、豆腐、蔬菜、面条、米饭等主辅料设为 true。
        5. 【isOptional】仅对不放也能做的点缀配料（如香菜、葱花、白芝麻、可选配菜）设为 true。
        6. 【每条食材 estimatedKcal 必填】按该条食材实际用量计算热量千卡（含干拉条子面等特色食材，区分干重熟重；仅盐/水/小苏打等零热量填 0）。
        7. 【每步 phase 必填且不可留空】按实际流程归类为简洁中文阶段名，例如：备菜切配、腌制上浆、调制料汁、焯水煮面、炒制、煎制、蒸制、炖煮、焖煮、烘烤、收汁出锅、组装。
        8. 【热量及营养】若原文已明确给出热量及三大营养素且与食材一致，优先沿用并折算为单份；否则按食材明细精确汇总单份数值。
        9. requiredCookwareCodes 仅使用：rice_cooker, steamer, wok, nonstick_pan, soup_pot, air_fryer, microwave, oven, induction, blender, health_pot, no_cook。
        严格只输出 JSON 对象，不要包含任何多余文字：
        {
          "title": "菜品名称",
          "summary": "一句简短亮点",
          "baseServings": 整数,
          "prepMinutes": 整数,
          "flavorTags": ["清淡|咸鲜|酸辣|重口"],
          "goalTags": ["减脂|均衡|放纵"],
          "includesInstantFood": true或false,
          "requiredCookwareCodes": ["wok"],
          "ingredients": [
            {"name": "食材名", "amount": 数值, "unit": "g|ml|个|勺|袋|适量", "group": "主料|配菜辅料|肉类腌料|酱汁料汁|炒制调料|炒制用油|出锅点缀", "note": "可选备注如4根或150-180g", "isOptional": false, "isPantrySeasoning": false, "estimatedKcal": 数值}
          ],
          "steps": [
            {"index": 1, "phase": "备菜切配|腌制上浆|调制料汁|焯水煮面|炒制|收汁出锅", "instruction": "具体可执行的切制/火候/时间描述", "timerSeconds": 秒数或null}
          ],
          "qualityStandards": {
            "color": "色泽标准",
            "texture": "口感标准",
            "taste": "味道标准",
            "state": "状态标准"
          },
          "perServingKcal": 数值,
          "perServingProteinG": 数值,
          "perServingCarbsG": 数值,
          "perServingFatG": 数值
        }
        """
    }

    private func requireConfig() throws -> AIConfiguration {
        let config = configStore.load()
        guard config.isConfigured else {
            throw AIServiceError.notConfigured
        }
        return config
    }

    private func sendChatRequest(
        config: AIConfiguration,
        model: String,
        systemPrompt: String,
        userText: String,
        imagesJPEGData: [Data],
        temperature: Double,
        maxTokens: Int
    ) async throws -> String {
        try await sendChatRequestEnvelope(
            config: config,
            model: model,
            systemPrompt: systemPrompt,
            userText: userText,
            imagesJPEGData: imagesJPEGData,
            temperature: temperature,
            maxTokens: maxTokens
        ).content
    }

    private func sendChatRequestEnvelope(
        config: AIConfiguration,
        model: String,
        systemPrompt: String,
        userText: String,
        imagesJPEGData: [Data],
        temperature: Double,
        maxTokens: Int
    ) async throws -> (content: String, finishReason: String?) {
        guard let url = config.chatCompletionsURL() else {
            throw AIServiceError.invalidEndpoint
        }

        var userContent: Any
        if imagesJPEGData.isEmpty {
            userContent = userText
        } else {
            var parts: [[String: Any]] = [
                ["type": "text", "text": userText]
            ]
            for data in imagesJPEGData {
                let b64 = data.base64EncodedString()
                parts.append([
                    "type": "image_url",
                    "image_url": ["url": "data:image/jpeg;base64,\(b64)"]
                ])
            }
            userContent = parts
        }

        let body: [String: Any] = [
            "model": model,
            "temperature": temperature,
            "max_tokens": maxTokens,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": userContent]
            ]
        ]

        var request = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(config.apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let urlError as URLError where urlError.code == .timedOut {
            throw AIServiceError.timeout
        } catch {
            throw AIServiceError.networkFailure(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw AIServiceError.networkFailure("响应格式异常")
        }

        if http.statusCode == 401 || http.statusCode == 403 {
            throw AIServiceError.unauthorized
        }

        guard (200...299).contains(http.statusCode) else {
            let snippet = String(data: data.prefix(300), encoding: .utf8) ?? "无详情"
            throw AIServiceError.httpError(statusCode: http.statusCode, message: snippet)
        }

        let envelope = try decodeChatEnvelope(from: data)
        guard !envelope.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AIServiceError.emptyResponse
        }
        return envelope
    }

    private func decodeChatEnvelope(from data: Data) throws -> (content: String, finishReason: String?) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = root["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else {
            throw AIServiceError.invalidJSON(detail: "缺少 choices.message 字段")
        }
        let finishReason = first["finish_reason"] as? String
        if let text = message["content"] as? String,
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (text, finishReason)
        }
        if let parts = message["content"] as? [[String: Any]] {
            let merged = parts.compactMap { $0["text"] as? String }.joined(separator: "\n")
            if !merged.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (merged, finishReason)
            }
        }
        if let reasoning = message["reasoning_content"] as? String,
           !reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw AIServiceError.invalidJSON(detail: "模型仅返回思考过程未输出 JSON，finish_reason=\(finishReason ?? "unknown")")
        }
        throw AIServiceError.emptyResponse
    }

    private func decodeRecommendedRecipes(from raw: String, finishReason: String?) throws -> [RecipeSnapshot] {
        let extracted = JSONPayloadCleaner.extractJSONString(from: raw)
        let decoder = JSONDecoder()

        if let data = extracted.data(using: .utf8) {
            if let wrapped = try? decoder.decode(RawRecipeRecommendResponse.self, from: data) {
                let list = wrapped.allRecipes
                    .filter { !$0.title.isEmpty || !($0.ingredients ?? []).isEmpty }
                    .map { $0.toSnapshot() }
                if !list.isEmpty { return list }
            }
            if let directArray = try? decoder.decode([RawGeneratedRecipe].self, from: data) {
                let list = directArray
                    .filter { !$0.title.isEmpty || !($0.ingredients ?? []).isEmpty }
                    .map { $0.toSnapshot() }
                if !list.isEmpty { return list }
            }
            if let single = try? decoder.decode(RawGeneratedRecipe.self, from: data),
               !single.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               !(single.ingredients ?? []).isEmpty {
                return [single.toSnapshot()]
            }
        }

        // Salvage complete recipe objects if output was truncated mid-array by max_tokens.
        var objectStrings = JSONPayloadCleaner.salvageCompleteObjects(inArrayNamed: "recipes", from: raw)
        if objectStrings.isEmpty {
            objectStrings = JSONPayloadCleaner.salvageCompleteObjects(inArrayNamed: nil, from: raw)
        }
        let salvaged: [RecipeSnapshot] = objectStrings.compactMap { obj in
            guard let data = obj.data(using: .utf8),
                  let rec = try? decoder.decode(RawGeneratedRecipe.self, from: data),
                  !rec.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            return rec.toSnapshot()
        }
        if !salvaged.isEmpty {
            return salvaged
        }

        let snippet = sanitizedPreview(extracted)
        if finishReason == "length" {
            throw AIServiceError.invalidJSON(detail: "模型输出超过长度上限被截断，请重试或切换更精简的模型。片段：\(snippet)")
        }
        throw AIServiceError.invalidJSON(detail: "返回内容不是合法食谱 JSON。片段：\(snippet)")
    }

    private func decodeJSON<T: Decodable>(_ type: T.Type, from raw: String, finishReason: String? = nil) throws -> T {
        let extracted = JSONPayloadCleaner.extractJSONString(from: raw)
        guard let data = extracted.data(using: .utf8) else {
            throw AIServiceError.invalidJSON(detail: "UTF-8 编码转换失败")
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            if finishReason == "length" {
                throw AIServiceError.invalidJSON(detail: "模型输出被长度上限截断，请重试。")
            }
            let detail = describeDecodingError(error)
            let preview = sanitizedPreview(extracted)
            throw AIServiceError.invalidJSON(detail: "\(detail) 片段：\(preview)")
        }
    }

    private func describeDecodingError(_ error: Error) -> String {
        guard let decoding = error as? DecodingError else {
            return error.localizedDescription
        }
        switch decoding {
        case .keyNotFound(let key, _):
            return "缺少字段 \(key.stringValue)。"
        case .typeMismatch(let type, let ctx):
            let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
            return "字段 \(path.isEmpty ? "根节点" : path) 类型不匹配 \(type)。"
        case .valueNotFound(let type, let ctx):
            let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
            return "字段 \(path.isEmpty ? "根节点" : path) 缺少 \(type) 值。"
        case .dataCorrupted(let ctx):
            return ctx.debugDescription
        @unknown default:
            return error.localizedDescription
        }
    }

    private func sanitizedPreview(_ text: String) -> String {
        let compact = text
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if compact.count <= 90 { return compact }
        return "\(compact.prefix(55)) ... \(compact.suffix(28))"
    }
}

private struct RawVisionItemsResponse: Decodable {
    let items: [RawRecognizedItem]
}

private struct RawReceiptResponse: Decodable {
    let merchant: String?
    let items: [RawRecognizedItem]
}

private struct RawRecognizedItem: Decodable {
    let name: String?
    let brand: String?
    let itemKind: String?
    let categoryTag: String?
    let quantity: Double?
    let unit: String?
    let nutritionBasis: String?
    let kcal: Double?
    let proteinG: Double?
    let carbsG: Double?
    let fatG: Double?
    let suggestedZoneType: String?
    let suggestedShelfLifeDays: Int?
    let totalPrice: Double?
    let confidence: Double?

    func toDraft(barcodeHint: String?) -> RecognizedItemDraft? {
        guard let rawName = name?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawName.isEmpty else { return nil }
        let kind = InventoryItemKind(rawValue: itemKind ?? "") ?? .fresh
        let parsedUnit = unit.map { MeasurementUnit.parseFlexible($0) } ?? kind.defaultUnit
        let basis = NutritionBasis(rawValue: nutritionBasis ?? "") ?? .per100g
        let zone = StorageZoneType(rawValue: suggestedZoneType ?? "") ?? (kind == .condiment ? .pantry : .chilled)
        return RecognizedItemDraft(
            name: rawName,
            brand: brand?.trimmingCharacters(in: .whitespacesAndNewlines),
            itemKind: kind,
            categoryTag: (categoryTag?.isEmpty == false ? categoryTag! : "other"),
            quantity: max(0.1, quantity ?? 1),
            unit: parsedUnit,
            nutritionBasis: basis,
            kcal: max(0, kcal ?? 0),
            proteinG: max(0, proteinG ?? 0),
            carbsG: max(0, carbsG ?? 0),
            fatG: max(0, fatG ?? 0),
            suggestedZoneType: zone,
            suggestedShelfLifeDays: suggestedShelfLifeDays,
            totalPrice: totalPrice,
            confidence: max(0, min(1, confidence ?? 0.75)),
            barcode: barcodeHint,
            isSelected: true
        )
    }
}

private struct RawRecipeRecommendResponse: Decodable {
    let recipes: [RawGeneratedRecipe]?
    let data: [RawGeneratedRecipe]?
    let items: [RawGeneratedRecipe]?

    var allRecipes: [RawGeneratedRecipe] {
        recipes ?? data ?? items ?? []
    }
}

private struct RawGeneratedRecipe: Decodable {
    let title: String
    let summary: String?
    let baseServings: Int?
    let prepMinutes: Int?
    let flavorTags: [String]?
    let goalTags: [String]?
    let includesInstantFood: Bool?
    let requiredCookwareCodes: [String]?
    let matchReason: String?
    let ingredients: [RecipeIngredient]?
    let steps: [RecipeStep]?
    let qualityStandards: RecipeQualityStandards?
    let perServingKcal: Double?
    let perServingProteinG: Double?
    let perServingCarbsG: Double?
    let perServingFatG: Double?

    enum CodingKeys: String, CodingKey {
        case title, summary, baseServings, prepMinutes, flavorTags, goalTags
        case includesInstantFood, requiredCookwareCodes, matchReason
        case ingredients, steps, qualityStandards
        case perServingKcal, perServingProteinG, perServingCarbsG, perServingFatG
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.title = ((try? c.decodeIfPresent(String.self, forKey: .title)) ?? nil)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? nil
        self.baseServings = c.decodeFlexibleInt(forKey: .baseServings)
        self.prepMinutes = c.decodeFlexibleInt(forKey: .prepMinutes)
        self.flavorTags = (try? c.decodeIfPresent([String].self, forKey: .flavorTags)) ?? nil
        self.goalTags = (try? c.decodeIfPresent([String].self, forKey: .goalTags)) ?? nil
        self.includesInstantFood = c.decodeFlexibleBool(forKey: .includesInstantFood)
        self.requiredCookwareCodes = (try? c.decodeIfPresent([String].self, forKey: .requiredCookwareCodes)) ?? nil
        self.matchReason = (try? c.decodeIfPresent(String.self, forKey: .matchReason)) ?? nil
        self.ingredients = ((try? c.decodeIfPresent([RecipeIngredient].self, forKey: .ingredients)) ?? nil)?
            .filter { !$0.name.isEmpty }
        self.steps = ((try? c.decodeIfPresent([RecipeStep].self, forKey: .steps)) ?? nil)?
            .filter { !$0.instruction.isEmpty }
        self.qualityStandards = (try? c.decodeIfPresent(RecipeQualityStandards.self, forKey: .qualityStandards)) ?? nil
        self.perServingKcal = c.decodeFlexibleDouble(forKey: .perServingKcal)
        self.perServingProteinG = c.decodeFlexibleDouble(forKey: .perServingProteinG)
        self.perServingCarbsG = c.decodeFlexibleDouble(forKey: .perServingCarbsG)
        self.perServingFatG = c.decodeFlexibleDouble(forKey: .perServingFatG)
    }

    func toSnapshot() -> RecipeSnapshot {
        RecipeSnapshot(
            id: UUID(),
            title: title.isEmpty ? "AI 推荐菜谱" : title,
            summary: summary ?? "",
            source: .aiGenerated,
            baseServings: max(1, baseServings ?? 1),
            prepMinutes: max(1, prepMinutes ?? 15),
            flavorTags: flavorTags ?? [],
            goalTags: goalTags ?? [],
            includesInstantFood: includesInstantFood ?? false,
            requiredCookwareCodes: requiredCookwareCodes ?? [],
            ingredients: ingredients ?? [],
            steps: steps ?? [],
            qualityStandards: qualityStandards?.isEmpty == true ? nil : qualityStandards,
            perServingNutrition: NutritionSnapshot(
                kcal: max(0, perServingKcal ?? 0),
                proteinG: max(0, perServingProteinG ?? 0),
                carbsG: max(0, perServingCarbsG ?? 0),
                fatG: max(0, perServingFatG ?? 0)
            ),
            isFavorite: false,
            cookedCount: 0,
            matchReason: matchReason
        )
    }
}
