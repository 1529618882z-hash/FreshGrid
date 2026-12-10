import Foundation

enum LocalRecipeTextParser {
    private static let cookwareKeywords: [(code: String, keywords: [String])] = [
        ("rice_cooker", ["电饭煲", "电饭锅", "煮饭键", "焖饭"]),
        ("steamer", ["电蒸锅", "蒸锅", "上汽", "隔水蒸", "蒸箱"]),
        ("air_fryer", ["空气炸锅", "炸锅"]),
        ("microwave", ["微波炉", "微波", "高火叮", "叮"]),
        ("oven", ["烤箱", "上下火", "预热"]),
        ("nonstick_pan", ["不粘锅", "平底锅", "香煎", "少油煎"]),
        ("wok", ["炒锅", "爆香", "翻炒", "颠锅", "大火炒", "热锅"]),
        ("soup_pot", ["汤锅", "奶锅", "砂锅", "炖锅", "煮面", "水沸", "沸水"]),
        ("blender", ["破壁机", "榨汁机", "料理机", "搅拌机"]),
        ("health_pot", ["养生壶"]),
        ("no_cook", ["免开火", "凉拌", "直接组装", "无需加热"])
    ]

    private static let ingredientSectionHeaders: [(header: String, canonicalGroup: String, isSeasoningGroup: Bool)] = [
        ("炒制调料", "炒制调料", true),
        ("腌制调料", "腌料", true),
        ("腌制料", "腌料", true),
        ("准备材料", "主料", false),
        ("所需食材", "主料", false),
        ("调味汁", "酱汁", true),
        ("调味料", "炒制调料", true),
        ("主料", "主料", false),
        ("食材", "主料", false),
        ("材料", "主料", false),
        ("用料", "主料", false),
        ("配料", "辅料", false),
        ("辅料", "辅料", false),
        ("配菜", "辅料", false),
        ("腌料", "腌料", true),
        ("酱汁", "酱汁", true),
        ("料汁", "酱汁", true),
        ("碗汁", "酱汁", true),
        ("蘸料", "酱汁", true),
        ("汤底", "酱汁", true),
        ("调料", "炒制调料", true),
        ("调味", "炒制调料", true)
    ]

    private static let stepSectionHeaders: [(header: String, canonicalPhase: String)] = [
        ("制作步骤", "烹饪"),
        ("制作方法", "烹饪"),
        ("烹饪步骤", "烹饪"),
        ("前期处理", "预处理"),
        ("准备工作", "预处理"),
        ("预处理", "预处理"),
        ("备菜", "预处理"),
        ("炒制", "炒制"),
        ("烹制", "烹饪"),
        ("烹饪", "烹饪"),
        ("炖煮", "炖煮"),
        ("煮制", "煮制"),
        ("蒸制", "蒸制"),
        ("焖煮", "焖煮"),
        ("烘烤", "烘烤"),
        ("煎制", "煎制"),
        ("组装", "组装"),
        ("收尾", "收尾"),
        ("步骤", "步骤"),
        ("做法", "做法"),
        ("教程", "步骤"),
        ("操作", "步骤")
    ]

    private static let qualitySectionHeaders = ["成品标准", "出锅标准", "验收标准", "成品要求"]
    private static let nutritionSectionHeaders = ["热量及营养", "营养及热量", "营养成分", "热量参考", "热量估算", "营养信息", "营养数据"]

    private static let seasoningKeywords: Set<String> = [
        "盐", "食盐", "生抽", "老抽", "酱油", "蚝油", "鱼露", "陈醋", "香醋", "米醋", "白醋", "醋",
        "料酒", "花雕酒", "食用油", "炒制用油", "腌制用油", "底油", "花生油", "橄榄油", "香油", "芝麻油", "花椒油", "辣椒油",
        "白糖", "白砂糖", "冰糖", "红糖", "糖", "黑胡椒", "白胡椒", "胡椒粉", "孜然", "孜然粉", "五香粉",
        "十三香", "辣椒面", "辣椒粉", "鸡精", "味精", "松鲜鲜", "淀粉", "玉米淀粉", "生粉",
        "小葱", "葱花", "葱", "生姜", "姜", "姜片", "大蒜", "蒜", "蒜末", "蒜瓣", "香菜",
        "老干妈", "豆瓣酱", "郫县豆瓣", "韩式辣酱", "剁椒", "番茄酱", "照烧汁", "油醋汁", "沙拉酱", "芝麻酱", "花生酱"
    ]

    private static let unitToGrams: [String: Double] = [
        "g": 1, "克": 1,
        "kg": 1000, "千克": 1000, "公斤": 1000,
        "斤": 500, "两": 50,
        "ml": 1, "毫升": 1,
        "l": 1000, "升": 1000,
        "勺": 15, "大勺": 15, "汤匙": 15, "tbsp": 15,
        "小勺": 5, "茶匙": 5, "tsp": 5,
        "杯": 200, "碗": 180,
        "瓣": 4, "片": 12, "段": 10, "根": 15, "把": 30, "撮": 2, "颗": 25,
        "袋": 120, "包": 120, "盒": 200, "罐": 150, "瓶": 250, "份": 150, "块": 40
    ]

    private static let standardUnitsPattern = "kg|g|ml|l|tbsp|tsp|千克|公斤|毫升|克|升|斤|两|大勺|小勺|汤匙|茶匙|勺|个|颗|根|枚|只|片|块|把|瓣|段|袋|包|盒|罐|瓶|碗|杯|份|撮"

    static func parse(rawText: String, rules: [ShelfLifeRule]) -> RecipeSnapshot {
        let normalized = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "：", with: ":")

        let lines = normalized
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else {
            return RecipeSnapshot(
                id: UUID(),
                title: "未命名菜谱",
                summary: "",
                source: .importedText,
                baseServings: 1,
                prepMinutes: 15,
                flavorTags: [],
                goalTags: ["均衡"],
                includesInstantFood: false,
                requiredCookwareCodes: [],
                ingredients: [],
                steps: [],
                qualityStandards: nil,
                perServingNutrition: .zero,
                isFavorite: false,
                cookedCount: 0,
                matchReason: nil
            )
        }

        enum SectionMode {
            case header
            case ingredients(group: String, isSeasoning: Bool)
            case steps(phase: String)
            case quality
            case nutrition
        }

        var mode: SectionMode = .header
        var title = ""
        var summaryParts: [String] = []
        var rawIngredients: [(line: String, group: String, isSeasoningGroup: Bool)] = []
        var rawSteps: [(line: String, phase: String)] = []
        var quality = RecipeQualityStandards()
        var nutritionLines: [String] = []

        for line in lines {
            let cleanLine = stripNoiseLine(line)
            if cleanLine.isEmpty { continue }

            // 1. Check Quality section header
            if let inline = matchHeader(cleanLine, headers: qualitySectionHeaders) {
                mode = .quality
                if !inline.isEmpty { consumeQualityLine(inline, into: &quality) }
                continue
            }

            // 2. Check Nutrition section header
            if let inline = matchHeader(cleanLine, headers: nutritionSectionHeaders) {
                mode = .nutrition
                if !inline.isEmpty { nutritionLines.append(inline) }
                continue
            }

            // 3. Check Ingredient section headers (主料 / 腌料 / 炒制调料 / 酱汁 / 食材 ...)
            if let (group, isSeasoning, inline) = matchIngredientHeader(cleanLine) {
                mode = .ingredients(group: group, isSeasoning: isSeasoning)
                if !inline.isEmpty {
                    for part in splitInlineIngredientsSmart(inline) {
                        rawIngredients.append((part, group, isSeasoning))
                    }
                }
                continue
            }

            // 4. Check Step phase headers (预处理 / 炒制 / 步骤 / 做法 ...)
            if let (phase, inline) = matchStepHeader(cleanLine) {
                mode = .steps(phase: phase)
                if !inline.isEmpty {
                    rawSteps.append((inline, phase))
                }
                continue
            }

            // 5. Explicit title prefix
            if let inlineTitle = matchHeader(cleanLine, headers: ["菜名", "标题", "名称", "食谱名"]) {
                if !inlineTitle.isEmpty { title = cleanTitle(inlineTitle) }
                continue
            }

            // 6. Skip metadata-only lines like "份量: 1份" / "耗时: 20分钟"
            if isMetadataOnlyLine(cleanLine) {
                continue
            }

            // 7. Catch inline nutrition lines even if user omitted the "热量及营养:" heading
            if isExplicitNutritionLine(cleanLine) {
                nutritionLines.append(cleanLine)
                continue
            }

            switch mode {
            case .header:
                if title.isEmpty {
                    title = cleanTitle(cleanLine)
                } else if looksLikeNumberedStep(cleanLine) {
                    mode = .steps(phase: "步骤")
                    rawSteps.append((cleanLine, "步骤"))
                } else if looksLikeIngredientLine(cleanLine) {
                    mode = .ingredients(group: "主料", isSeasoning: false)
                    for part in splitInlineIngredientsSmart(cleanLine) {
                        rawIngredients.append((part, "主料", false))
                    }
                } else if !isNoiseSummaryToken(cleanLine) && summaryParts.count < 2 {
                    summaryParts.append(cleanLine)
                }

            case .ingredients(let group, let isSeasoning):
                if looksLikeNumberedStep(cleanLine) && cleanLine.count > 10 {
                    mode = .steps(phase: "步骤")
                    rawSteps.append((cleanLine, "步骤"))
                } else {
                    for part in splitInlineIngredientsSmart(cleanLine) {
                        rawIngredients.append((part, group, isSeasoning))
                    }
                }

            case .steps(let phase):
                rawSteps.append((cleanLine, phase))

            case .quality:
                consumeQualityLine(cleanLine, into: &quality)

            case .nutrition:
                nutritionLines.append(cleanLine)
            }
        }

        let servings = extractServings(from: normalized) ?? 1

        let parsedIngredients = rawIngredients.compactMap { entry in
            parseIngredientLine(entry.line, group: entry.group, forceSeasoning: entry.isSeasoningGroup, rules: rules)
        }

        let parsedSteps: [RecipeStep] = rawSteps.enumerated().compactMap { idx, entry in
            let cleaned = stripStepPrefix(entry.line)
            guard !cleaned.isEmpty else { return nil }
            let timer = extractTimerSeconds(from: cleaned)
            let phaseLabel: String
            if entry.phase == "步骤" || entry.phase == "做法" {
                phaseLabel = inferStepPhase(from: cleaned)
            } else {
                phaseLabel = entry.phase
            }
            return RecipeStep(index: idx + 1, phase: phaseLabel, instruction: cleaned, timerSeconds: timer)
        }

        let totalStepMinutes = parsedSteps.compactMap(\.timerSeconds).reduce(0, +) / 60
        let explicitMinutes = extractPrepMinutes(from: normalized)
        let prepMinutes = max(3, explicitMinutes ?? (totalStepMinutes > 0 ? totalStepMinutes + 5 : 15))

        let detectedCookware = detectCookware(in: normalized)
        let detectedFlavors = detectFlavors(in: normalized)
        let includesInstant = parsedIngredients.contains { ing in
            ShelfLifeCalculator.matchRule(name: ing.name, rules: rules)?.resolvedItemKind == .instantMeal
        } || ["泡面", "方便面", "螺蛳粉", "速冻", "即食", "罐头", "料理包"].contains(where: { normalized.contains($0) })

        let explicitNutrition = parseExplicitNutritionBlock(nutritionLines.joined(separator: "\n"), servings: servings)
        let perServing = explicitNutrition ?? estimateNutrition(ingredients: parsedIngredients, servings: servings, rules: rules)
        let detectedGoals = detectGoals(in: normalized, perServingKcal: perServing.kcal, perServingProtein: perServing.proteinG)

        let summary = summaryParts.joined(separator: " ")
        return RecipeSnapshot(
            id: UUID(),
            title: title.isEmpty ? "导入菜谱" : String(title.prefix(36)),
            summary: summary.isEmpty ? "标准 SOP 菜谱，已自动量化食材与营养。" : String(summary.prefix(80)),
            source: .importedText,
            baseServings: servings,
            prepMinutes: prepMinutes,
            flavorTags: detectedFlavors,
            goalTags: detectedGoals,
            includesInstantFood: includesInstant,
            requiredCookwareCodes: detectedCookware,
            ingredients: parsedIngredients,
            steps: parsedSteps,
            qualityStandards: quality.isEmpty ? nil : quality,
            perServingNutrition: perServing,
            isFavorite: false,
            cookedCount: 0,
            matchReason: nil
        )
    }

    /// Exports any recipe back into the user's unified SOP plain-text template.
    static func formatAsSOP(_ recipe: RecipeSnapshot, servings: Int) -> String {
        let count = max(1, servings)
        let scale = Double(count) / Double(max(1, recipe.baseServings))
        var out: [String] = []
        let heading = recipe.title.hasSuffix("SOP") ? recipe.title : "\(recipe.title) SOP"
        out.append(heading)
        out.append("")
        out.append("份量：\(count)份")
        out.append("")

        let grouped = groupedIngredients(recipe.ingredients)
        for section in grouped {
            out.append("\(section.title)：")
            for ing in section.items {
                let amount = ing.formattedAmount(scale: scale)
                if let note = ing.note, !note.isEmpty {
                    out.append("\(ing.name) \(amount)（\(note)）")
                } else {
                    out.append("\(ing.name) \(amount)")
                }
            }
            out.append("")
        }

        let phases = groupedSteps(recipe.steps)
        for phase in phases {
            out.append("\(phase.title)：")
            for (idx, step) in phase.items.enumerated() {
                out.append("\(idx + 1). \(step.instruction)")
            }
            out.append("")
        }

        if let q = recipe.qualityStandards, !q.isEmpty {
            out.append("成品标准：")
            if !q.color.isEmpty { out.append("- 色泽：\(q.color)") }
            if !q.texture.isEmpty { out.append("- 口感：\(q.texture)") }
            if !q.taste.isEmpty { out.append("- 味道：\(q.taste)") }
            if !q.state.isEmpty { out.append("- 状态：\(q.state)") }
            out.append("")
        }

        let total = recipe.perServingNutrition.scaled(by: Double(count))
        out.append("热量及营养：")
        out.append("总热量：约\(Int(total.kcal.rounded()))kcal")
        out.append("蛋白质：约\(Int(total.proteinG.rounded()))g")
        out.append("脂肪：约\(Int(total.fatG.rounded()))g")
        out.append("碳水化合物：约\(Int(total.carbsG.rounded()))g")
        return out.joined(separator: "\n")
    }

    static func groupedIngredients(_ list: [RecipeIngredient]) -> [(title: String, items: [RecipeIngredient])] {
        let hasExplicitGroup = list.contains { !($0.group ?? "").isEmpty }
        guard hasExplicitGroup else {
            let mains = list.filter { !$0.isPantrySeasoning }
            let seasonings = list.filter(\.isPantrySeasoning)
            var result: [(String, [RecipeIngredient])] = []
            if !mains.isEmpty { result.append(("主料", mains)) }
            if !seasonings.isEmpty { result.append(("调料", seasonings)) }
            return result.isEmpty ? [("主料", list)] : result
        }

        var order: [String] = []
        var map: [String: [RecipeIngredient]] = [:]
        for item in list {
            let key = (item.group?.isEmpty == false ? item.group! : (item.isPantrySeasoning ? "炒制调料" : "主料"))
            if map[key] == nil { order.append(key) }
            map[key, default: []].append(item)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    static func groupedSteps(_ list: [RecipeStep]) -> [(title: String, items: [RecipeStep])] {
        let sorted = list.sorted { $0.index < $1.index }
        let hasExplicitPhase = sorted.contains { !($0.phase ?? "").isEmpty }
        guard hasExplicitPhase else {
            return [("烹饪步骤", sorted)]
        }

        var order: [String] = []
        var map: [String: [RecipeStep]] = [:]
        for step in sorted {
            let key = (step.phase?.isEmpty == false ? step.phase! : "炒制")
            if map[key] == nil { order.append(key) }
            map[key, default: []].append(step)
        }
        return order.map { ($0, map[$0] ?? []) }
    }

    static func inferStepPhase(from instruction: String) -> String {
        let text = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "烹饪" }

        let activeStirFryVerbs = ["翻炒", "爆香", "热锅", "炒锅", "下锅", "滑炒", "煸炒", "锅烧热"]
        let hasActiveStirFry = activeStirFryVerbs.contains(where: { text.contains($0) })

        let sauceNouns = ["料汁", "酱汁", "碗汁", "调味汁", "蘸料", "调汁", "拌面汁", "炒面汁"]
        let mixVerbs = ["混合", "调匀", "拌匀", "搅匀", "搅散", "调成"]
        if sauceNouns.contains(where: { text.contains($0) })
            && mixVerbs.contains(where: { text.contains($0) })
            && !hasActiveStirFry
            && !text.contains("倒入") {
            return "调制料汁"
        }

        let marinadeKeywords = ["腌制", "腌", "上浆", "抓匀", "静置", "抓拌", "锁水", "小苏打", "嫩肉"]
        if marinadeKeywords.contains(where: { text.contains($0) }) && !hasActiveStirFry {
            return "腌制上浆"
        }

        let boilKeywords = ["煮面", "焯水", "飞水", "水烧开", "水开后", "沸水", "烧开水", "过凉", "过冷水", "烫熟", "煮熟", "煮沸"]
        if boilKeywords.contains(where: { text.contains($0) }) && !hasActiveStirFry {
            return "焯水煮面"
        }

        if ["上汽", "隔水蒸", "蒸锅", "电蒸锅", "蒸制", "蒸熟"].contains(where: { text.contains($0) }) {
            return "蒸制"
        }
        if ["焖煮", "焖饭", "电饭煲", "电饭锅", "加盖焖", "小火焖", "焖"].contains(where: { text.contains($0) }) {
            return "焖煮"
        }
        if ["炖煮", "小火炖", "慢炖", "砂锅", "煲汤", "炖"].contains(where: { text.contains($0) }) {
            return "炖煮"
        }
        if ["烤箱", "空气炸锅", "炸锅", "烘烤", "上下火", "烤至", "烤"].contains(where: { text.contains($0) }) {
            return "烘烤"
        }
        if ["平底锅", "香煎", "干煎", "煎至", "两面微焦", "煎熟", "煎"].contains(where: { text.contains($0) }) {
            return "煎制"
        }

        let finishStrongKeywords = ["收汁", "关火", "装盘", "摆盘", "撒葱花", "撒上葱花", "撒芝麻", "即可食用", "淋香油"]
        if finishStrongKeywords.contains(where: { text.contains($0) })
            && !["热锅", "爆香", "烧热"].contains(where: { text.contains($0) }) {
            return "收汁出锅"
        }

        if hasActiveStirFry || ["炒出", "炒熟", "炒香", "中大火", "大火炒", "倒油", "炒"].contains(where: { text.contains($0) }) {
            return "炒制"
        }

        let prepKeywords = ["切", "洗", "浸泡", "泡发", "剥", "刮", "拍碎", "捣碎", "打散", "沥干", "控干", "撕", "去皮", "去骨", "去籽", "改刀", "备用"]
        if prepKeywords.contains(where: { text.contains($0) }) {
            return "备菜切配"
        }

        if ["铺在", "浇在", "盖在", "拌匀", "组装", "盛米饭"].contains(where: { text.contains($0) }) {
            return "组装"
        }

        if text.contains("出锅") || text.contains("盛出") {
            return "收汁出锅"
        }

        return "烹饪"
    }

    // MARK: - Nutrition Estimation

    static func estimateNutrition(
        ingredients: [RecipeIngredient],
        servings: Int,
        rules: [ShelfLifeRule]
    ) -> NutritionSnapshot {
        var total = NutritionSnapshot.zero
        for ing in ingredients {
            if RecipeMatcher.isAlwaysAvailableBasic(ing.name) {
                continue
            }
            if let rule = matchRuleFlexible(for: ing.name, rules: rules),
               let kcal100 = rule.defaultKcalPer100g {
                let grams = estimateGrams(amount: ing.amount, unit: ing.unit, rule: rule, isSeasoning: ing.isPantrySeasoning)
                let factor = grams / 100.0
                total = total + NutritionSnapshot(
                    kcal: kcal100 * factor,
                    proteinG: (rule.defaultProteinPer100g ?? 0) * factor,
                    carbsG: (rule.defaultCarbsPer100g ?? 0) * factor,
                    fatG: (rule.defaultFatPer100g ?? 0) * factor
                )
            } else if ing.estimatedKcal > 0 {
                total.kcal += ing.estimatedKcal
            }
        }
        let divisor = Double(max(1, servings))
        return NutritionSnapshot(
            kcal: (total.kcal / divisor).rounded(),
            proteinG: (total.proteinG / divisor).rounded(),
            carbsG: (total.carbsG / divisor).rounded(),
            fatG: (total.fatG / divisor).rounded()
        )
    }

    static func estimateIngredientKcal(
        name: String,
        amount: Double,
        unit: String,
        isSeasoning: Bool,
        rules: [ShelfLifeRule]
    ) -> Double {
        if RecipeMatcher.isAlwaysAvailableBasic(name) {
            return 0
        }
        guard let rule = matchRuleFlexible(for: name, rules: rules),
              let kcal100 = rule.defaultKcalPer100g else {
            return 0
        }
        let grams = estimateGrams(amount: amount, unit: unit, rule: rule, isSeasoning: isSeasoning)
        return (kcal100 * grams / 100.0).rounded()
    }

    private static func matchRuleFlexible(for name: String, rules: [ShelfLifeRule]) -> ShelfLifeRule? {
        if let direct = ShelfLifeCalculator.matchRule(name: name, rules: rules) {
            return direct
        }
        for alt in RecipeMatcher.expandAlternatives(name) {
            let core = RecipeMatcher.canonicalCore(alt)
            if let hit = ShelfLifeCalculator.matchRule(name: core, rules: rules) {
                return hit
            }
        }
        return nil
    }

    private static func estimateGrams(amount: Double, unit: String, rule: ShelfLifeRule, isSeasoning: Bool) -> Double {
        let lowerUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if amount <= 0 {
            return isSeasoning ? 3.0 : 50.0
        }
        if lowerUnit == "个" || lowerUnit == "枚" || lowerUnit == "只" || lowerUnit == "piece" {
            return amount * (rule.gramsPerPiece ?? 100.0)
        }
        if let mult = unitToGrams[lowerUnit] {
            return amount * mult
        }
        if let gpp = rule.gramsPerPiece {
            return amount * gpp
        }
        return amount
    }

    // MARK: - Smart Ingredient Line Splitting & Parsing

    /// Splits comma-separated ingredients while KEEPING "小米辣4根，约12g" intact as one single line!
    private static func splitInlineIngredientsSmart(_ line: String) -> [String] {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        // Protect ", 约12g" / "，约45g" / "，重约20g" / "，大概15g" from being split into a fake "约" ingredient
        let approxPlaceholder = "§APPROX§"
        let protected = trimmed.replacingOccurrences(
            of: #"[，,、;；]\s*(?=(?:重?约|大约|大概|左右|净重|去皮后约|去骨后约)?\s*[0-9一两二三四五六七八半]+(?:\.[0-9]+)?(?:\s*[-—–~～至到]\s*[0-9]+(?:\.[0-9]+)?)?\s*(?:kg|g|ml|l|克|千克|毫升|升))"#,
            with: approxPlaceholder,
            options: [.regularExpression, .caseInsensitive]
        )

        let parts = protected
            .components(separatedBy: CharacterSet(charactersIn: "、，,;；"))
            .map {
                $0.replacingOccurrences(of: approxPlaceholder, with: "，")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            .filter { !$0.isEmpty }

        return parts
    }

    private static func parseIngredientLine(
        _ rawLine: String,
        group: String,
        forceSeasoning: Bool,
        rules: [ShelfLifeRule]
    ) -> RecipeIngredient? {
        var line = rawLine
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"^[-•·*▪▸◆●]\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^[0-9]+[、.．]\s*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Never emit a bare section label ending with ":" as an ingredient
        if line.isEmpty || line.hasSuffix(":") { return nil }

        let isOptional = line.contains("可选") || line.contains("选放") || line.contains("可不放")
        line = line
            .replacingOccurrences(of: #"[（(][^）)]*(?:可选|选放|可不放)[^）)]*[）)]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Normalize approximate-weight annotation: "小米辣4根，约12g" / "蒜瓣5瓣（约20g）" / "鸡腿2只 约300g"
        let normalizedLine = normalizeChineseNumerals(line)
        let dualWeightPattern = #"^([^\d:，,(（]+?)\s*([0-9]+(?:\.[0-9]+)?)\s*(个|颗|根|枚|只|片|块|把|瓣|段|袋|包|盒|罐|瓶|碗|杯|份|勺|大勺|小勺)\s*(?:[，,/\s]+|[（(])\s*(?:重?约|大约|大概|净重|去皮后约|去骨后约)?\s*([0-9]+(?:\.[0-9]+)?)(?:\s*[-—–~～至到]\s*([0-9]+(?:\.[0-9]+)?))?\s*(kg|g|ml|l|千克|公斤|毫升|克|升)\s*[）)]?$"#
        if let regex = try? NSRegularExpression(pattern: dualWeightPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: normalizedLine, range: NSRange(normalizedLine.startIndex..., in: normalizedLine)),
           let nameR = Range(match.range(at: 1), in: normalizedLine),
           let countR = Range(match.range(at: 2), in: normalizedLine),
           let countUnitR = Range(match.range(at: 3), in: normalizedLine),
           let lowR = Range(match.range(at: 4), in: normalizedLine),
           let wUnitR = Range(match.range(at: 6), in: normalizedLine),
           let lowVal = Double(normalizedLine[lowR]) {
            let name = String(normalizedLine[nameR]).trimmingCharacters(in: .whitespacesAndNewlines)
            let countNote = "\(normalizedLine[countR])\(normalizedLine[countUnitR])"
            let unit = canonicalUnit(String(normalizedLine[wUnitR]))
            let finalWeight: Double
            let noteText: String
            if match.range(at: 5).location != NSNotFound,
               let highR = Range(match.range(at: 5), in: normalizedLine),
               let highVal = Double(normalizedLine[highR]) {
                finalWeight = ((lowVal + highVal) / 2.0 * 10).rounded() / 10
                noteText = "\(countNote)，约\(normalizedLine[lowR])-\(normalizedLine[highR])\(unit)"
            } else {
                finalWeight = lowVal
                noteText = countNote
            }
            if !name.isEmpty {
                let isSeasoning = forceSeasoning || isLikelySeasoning(name: name, rules: rules)
                let kcal = estimateIngredientKcal(name: name, amount: finalWeight, unit: unit, isSeasoning: isSeasoning, rules: rules)
                return RecipeIngredient(
                    name: name,
                    amount: finalWeight,
                    unit: unit,
                    group: group,
                    note: noteText,
                    isOptional: isOptional,
                    isPantrySeasoning: isSeasoning,
                    estimatedKcal: kcal
                )
            }
        }

        // Range weights: "熟米饭150—180g" / "鸡腿肉 150-200g" / "清水 300～350ml"
        let rangePattern = "^([^\\d:]+?)[\\s:]*(?:约|大约)?\\s*([0-9]+(?:\\.[0-9]+)?)\\s*[-—–~～至到]+\\s*([0-9]+(?:\\.[0-9]+)?)\\s*(\(standardUnitsPattern))?$"
        if let regex = try? NSRegularExpression(pattern: rangePattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: normalizedLine, range: NSRange(normalizedLine.startIndex..., in: normalizedLine)),
           let nameR = Range(match.range(at: 1), in: normalizedLine),
           let lowR = Range(match.range(at: 2), in: normalizedLine),
           let highR = Range(match.range(at: 3), in: normalizedLine),
           let lowVal = Double(normalizedLine[lowR]),
           let highVal = Double(normalizedLine[highR]) {
            let name = String(normalizedLine[nameR]).trimmingCharacters(in: .whitespacesAndNewlines)
            let unit: String
            if match.range(at: 4).location != NSNotFound, let uR = Range(match.range(at: 4), in: normalizedLine) {
                unit = canonicalUnit(String(normalizedLine[uR]))
            } else {
                unit = "g"
            }
            if !name.isEmpty {
                let mid = ((lowVal + highVal) / 2.0 * 10).rounded() / 10
                let isSeasoning = forceSeasoning || isLikelySeasoning(name: name, rules: rules)
                let kcal = estimateIngredientKcal(name: name, amount: mid, unit: unit, isSeasoning: isSeasoning, rules: rules)
                return RecipeIngredient(
                    name: name,
                    amount: mid,
                    unit: unit,
                    group: group,
                    note: "\(normalizedLine[lowR])-\(normalizedLine[highR])\(unit)",
                    isOptional: isOptional,
                    isPantrySeasoning: isSeasoning,
                    estimatedKcal: kcal
                )
            }
        }

        // Vague seasoning words: "盐适量" / "黑胡椒少许"
        if let vagueMatch = line.range(of: #"(适量|少许|若干|一点|一点点|按口味)$"#, options: .regularExpression) {
            let name = line[..<vagueMatch.lowerBound]
                .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ":")))
            guard !name.isEmpty else { return nil }
            let kcal = estimateIngredientKcal(name: name, amount: 0, unit: "g", isSeasoning: true, rules: rules)
            return RecipeIngredient(
                name: name,
                amount: 0,
                unit: "适量",
                group: group,
                isOptional: isOptional,
                isPantrySeasoning: true,
                estimatedKcal: kcal
            )
        }

        // Standard tail pattern: "猪肉馅 200g" / "炒制用油8g" / "打抛叶或金不换15g" / "生抽 约10g"
        let tailPattern = "^([^\\d:]+?)[\\s:]*(?:约|大约|大概)?\\s*([0-9]+(?:\\.[0-9]+)?)\\s*(\(standardUnitsPattern))?(?:左右)?$"
        if let regex = try? NSRegularExpression(pattern: tailPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: normalizedLine, range: NSRange(normalizedLine.startIndex..., in: normalizedLine)),
           let nameRange = Range(match.range(at: 1), in: normalizedLine),
           let numRange = Range(match.range(at: 2), in: normalizedLine),
           let amount = Double(normalizedLine[numRange]) {
            let name = String(normalizedLine[nameRange])
                .replacingOccurrences(of: #"(?:约|大约|大概)$"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let unit: String
            if match.range(at: 3).location != NSNotFound, let unitRange = Range(match.range(at: 3), in: normalizedLine) {
                unit = canonicalUnit(String(normalizedLine[unitRange]))
            } else {
                unit = "个"
            }
            guard !name.isEmpty else { return nil }
            let isSeasoning = forceSeasoning || isLikelySeasoning(name: name, rules: rules)
            let kcal = estimateIngredientKcal(name: name, amount: amount, unit: unit, isSeasoning: isSeasoning, rules: rules)
            return RecipeIngredient(
                name: name,
                amount: amount,
                unit: unit,
                group: group,
                isOptional: isOptional,
                isPantrySeasoning: isSeasoning,
                estimatedKcal: kcal
            )
        }

        // Head pattern: "2个番茄" / "150g鸡胸肉"
        let headPattern = "^(?:约|大约)?\\s*([0-9]+(?:\\.[0-9]+)?)\\s*(\(standardUnitsPattern))\\s*(.+)$"
        if let regex = try? NSRegularExpression(pattern: headPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: normalizedLine, range: NSRange(normalizedLine.startIndex..., in: normalizedLine)),
           let numRange = Range(match.range(at: 1), in: normalizedLine),
           let unitRange = Range(match.range(at: 2), in: normalizedLine),
           let nameRange = Range(match.range(at: 3), in: normalizedLine),
           let amount = Double(normalizedLine[numRange]) {
            let name = String(normalizedLine[nameRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let unit = canonicalUnit(String(normalizedLine[unitRange]))
            guard !name.isEmpty else { return nil }
            let isSeasoning = forceSeasoning || isLikelySeasoning(name: name, rules: rules)
            let kcal = estimateIngredientKcal(name: name, amount: amount, unit: unit, isSeasoning: isSeasoning, rules: rules)
            return RecipeIngredient(
                name: name,
                amount: amount,
                unit: unit,
                group: group,
                isOptional: isOptional,
                isPantrySeasoning: isSeasoning,
                estimatedKcal: kcal
            )
        }

        // Ignore stray orphan token like "约"
        if line == "约" || line == "大约" || line == "大概" { return nil }

        let isSeasoning = forceSeasoning || isLikelySeasoning(name: line, rules: rules)
        let kcal = estimateIngredientKcal(name: line, amount: isSeasoning ? 0 : 1, unit: isSeasoning ? "g" : "份", isSeasoning: isSeasoning, rules: rules)
        return RecipeIngredient(
            name: String(line.prefix(28)),
            amount: isSeasoning ? 0 : 1,
            unit: isSeasoning ? "适量" : "份",
            group: group,
            isOptional: isOptional,
            isPantrySeasoning: isSeasoning,
            estimatedKcal: kcal
        )
    }

    // MARK: - Section Header Matchers

    private static func matchIngredientHeader(_ line: String) -> (String, Bool, String)? {
        let stripped = stripHeaderBrackets(line)
        for spec in ingredientSectionHeaders {
            if let inline = matchSingleHeader(stripped, header: spec.header) {
                return (spec.canonicalGroup, spec.isSeasoningGroup, inline)
            }
        }
        return nil
    }

    private static func matchStepHeader(_ line: String) -> (String, String)? {
        let stripped = stripHeaderBrackets(line)
        for spec in stepSectionHeaders {
            if let inline = matchSingleHeader(stripped, header: spec.header) {
                return (spec.canonicalPhase, inline)
            }
        }
        return nil
    }

    private static func matchHeader(_ line: String, headers: [String]) -> String? {
        let stripped = stripHeaderBrackets(line)
        for header in headers {
            if let inline = matchSingleHeader(stripped, header: header) {
                return inline
            }
        }
        return nil
    }

    private static func stripHeaderBrackets(_ line: String) -> String {
        line.replacingOccurrences(of: #"^[#【\[\s*•·▪◆●]+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\*+$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func matchSingleHeader(_ stripped: String, header: String) -> String? {
        if stripped == header || stripped == "\(header):" || stripped == "\(header)】" || stripped == "\(header)]" {
            return ""
        }
        if stripped.hasPrefix("\(header):") {
            return String(stripped.dropFirst(header.count + 1)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if stripped.hasPrefix("\(header)】") || stripped.hasPrefix("\(header)]") {
            return String(stripped.dropFirst(header.count + 1))
                .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ":")))
        }
        return nil
    }

    // MARK: - Quality & Explicit Nutrition Parsers

    private static func consumeQualityLine(_ line: String, into quality: inout RecipeQualityStandards) {
        let cleaned = line
            .replacingOccurrences(of: #"^[-•·*▪▸◆●]\s*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let val = matchSingleHeader(cleaned, header: "色泽") {
            quality.color = val
        } else if let val = matchSingleHeader(cleaned, header: "口感") {
            quality.texture = val
        } else if let val = matchSingleHeader(cleaned, header: "味道") {
            quality.taste = val
        } else if let val = matchSingleHeader(cleaned, header: "风味") {
            quality.taste = val
        } else if let val = matchSingleHeader(cleaned, header: "状态") {
            quality.state = val
        } else if !cleaned.isEmpty {
            quality.state = quality.state.isEmpty ? cleaned : "\(quality.state)；\(cleaned)"
        }
    }

    private static func isExplicitNutritionLine(_ line: String) -> Bool {
        let cleaned = line.replacingOccurrences(of: #"^[-•·*]\s*"#, with: "", options: .regularExpression)
        return cleaned.hasPrefix("总热量:") || cleaned.hasPrefix("热量:")
            || cleaned.hasPrefix("蛋白质:") || cleaned.hasPrefix("脂肪:")
            || cleaned.hasPrefix("碳水化合物:") || cleaned.hasPrefix("碳水:")
    }

    private static func parseExplicitNutritionBlock(_ text: String, servings: Int) -> NutritionSnapshot? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let compact = trimmed
            .replacingOccurrences(of: "千卡", with: "kcal")
            .replacingOccurrences(of: "大卡", with: "kcal")
            .replacingOccurrences(of: "千焦", with: "kJ")
            .replacingOccurrences(of: "克", with: "g")

        let kcal: Double
        if let v = extractMetricMidpoint(in: compact, pattern: #"(?:总热量|热量|能量)[^0-9]{0,8}([0-9]+(?:\.[0-9]+)?)(?:\s*[-—–~～]\s*([0-9]+(?:\.[0-9]+)?))?\s*kcal"#) {
            kcal = v
        } else if let kj = extractMetricMidpoint(in: compact, pattern: #"(?:总热量|热量|能量)[^0-9]{0,8}([0-9]+(?:\.[0-9]+)?)(?:\s*[-—–~～]\s*([0-9]+(?:\.[0-9]+)?))?\s*kJ"#) {
            kcal = (kj / 4.184).rounded()
        } else if let v = extractMetricMidpoint(in: compact, pattern: #"(?:总热量|热量)[^0-9]{0,8}([0-9]+(?:\.[0-9]+)?)"#) {
            kcal = v
        } else {
            kcal = 0
        }

        let protein = extractMetricMidpoint(in: compact, pattern: #"(?:蛋白质|蛋白)[^0-9]{0,8}([0-9]+(?:\.[0-9]+)?)(?:\s*[-—–~～]\s*([0-9]+(?:\.[0-9]+)?))?\s*g?"#) ?? 0
        let fat = extractMetricMidpoint(in: compact, pattern: #"脂肪[^0-9]{0,8}([0-9]+(?:\.[0-9]+)?)(?:\s*[-—–~～]\s*([0-9]+(?:\.[0-9]+)?))?\s*g?"#) ?? 0
        let carbs = extractMetricMidpoint(in: compact, pattern: #"(?:碳水化合物|碳水)[^0-9]{0,8}([0-9]+(?:\.[0-9]+)?)(?:\s*[-—–~～]\s*([0-9]+(?:\.[0-9]+)?))?\s*g?"#) ?? 0

        guard kcal > 0 || protein > 0 || fat > 0 || carbs > 0 else { return nil }

        // If header says "每份" keep as-is; otherwise divide total by servings
        let isPerServing = compact.contains("每份") || compact.contains("单份")
        let divisor = isPerServing ? 1.0 : Double(max(1, servings))
        return NutritionSnapshot(
            kcal: (kcal / divisor).rounded(),
            proteinG: (protein / divisor).rounded(),
            carbsG: (carbs / divisor).rounded(),
            fatG: (fat / divisor).rounded()
        )
    }

    private static func extractMetricMidpoint(in text: String, pattern: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges >= 2,
              let lowR = Range(match.range(at: 1), in: text),
              let low = Double(text[lowR]) else {
            return nil
        }
        if match.numberOfRanges >= 3,
           match.range(at: 2).location != NSNotFound,
           let highR = Range(match.range(at: 2), in: text),
           let high = Double(text[highR]) {
            return ((low + high) / 2.0 * 10).rounded() / 10
        }
        return low
    }

    // MARK: - Helper Utilities

    private static func stripNoiseLine(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        // Skip pure divider lines
        if trimmed.range(of: #"^[-—–=_*~·\s]{2,}$"#, options: .regularExpression) != nil {
            return ""
        }
        // Skip Apple Notes timestamp header like "2026年9月25日 20:47"
        if trimmed.range(of: #"^20[0-9]{2}年[0-9]{1,2}月[0-9]{1,2}日(?:\s+[0-9]{1,2}:[0-9]{2})?$"#, options: .regularExpression) != nil {
            return ""
        }
        // Skip stray single ASCII letter typo like "m"
        if trimmed.range(of: #"^[a-zA-Z]$"#, options: .regularExpression) != nil {
            return ""
        }
        // Skip pure hashtag footer lines like "#一人食 #电饭煲食谱"
        if trimmed.hasPrefix("#") && !trimmed.contains(":") && trimmed.split(separator: " ").allSatisfy({ $0.hasPrefix("#") }) {
            return ""
        }
        return trimmed
    }

    private static func isNoiseSummaryToken(_ line: String) -> Bool {
        line.count <= 2 && line.allSatisfy(\.isASCII)
    }

    private static func looksLikeNumberedStep(_ line: String) -> Bool {
        line.range(of: #"^(?:[0-9]{1,2}[.、．)）]|[①②③④⑤⑥⑦⑧⑨⑩]|第[一二三四五六七八九十0-9]+步|step\s*[0-9]+)"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func looksLikeIngredientLine(_ line: String) -> Bool {
        line.range(of: #"(?:[0-9]+(?:\.[0-9]+)?|半|一|两|二|三)\s*(?:g|kg|ml|l|克|毫升|勺|个|颗|根|片|块|袋|包|盒|把|瓣)|适量$|少许$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func isMetadataOnlyLine(_ line: String) -> Bool {
        line.hasPrefix("份量:") || line.hasPrefix("分量:") || line.hasPrefix("耗时:") || line.hasPrefix("时间:") || line.hasPrefix("人数:") || line.hasPrefix("难度:")
    }

    private static func stripStepPrefix(_ line: String) -> String {
        line.replacingOccurrences(
            of: #"^(?:[0-9]{1,2}[.、．)）]\s*|[①②③④⑤⑥⑦⑧⑨⑩]\s*|第[一二三四五六七八九十0-9]+步[:\s]*|step\s*[0-9]+[:.\s]*|[-•·]\s*)"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        ).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanTitle(_ line: String) -> String {
        line.replacingOccurrences(of: #"^[#【\[\*]+\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s*[】\]\*]+$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizeChineseNumerals(_ text: String) -> String {
        var result = text
            .replacingOccurrences(of: "一个半", with: "1.5个")
            .replacingOccurrences(of: "一勺半", with: "1.5勺")
            .replacingOccurrences(of: "两勺半", with: "2.5勺")
        let pairs: [(String, String)] = [
            ("半", "0.5"),
            ("一", "1"), ("两", "2"), ("二", "2"), ("三", "3"),
            ("四", "4"), ("五", "5"), ("六", "6"), ("七", "7"), ("八", "8")
        ]
        let unitGroup = "(?:大勺|小勺|汤匙|茶匙|勺|个|颗|根|枚|只|片|块|把|瓣|段|袋|包|盒|罐|瓶|碗|杯|份|斤|两)"
        for (cn, num) in pairs {
            let pattern = "\(cn)(?=\(unitGroup))"
            result = result.replacingOccurrences(of: pattern, with: num, options: .regularExpression)
        }
        return result
    }

    private static func canonicalUnit(_ raw: String) -> String {
        switch raw.lowercased() {
        case "克": return "g"
        case "千克", "公斤": return "kg"
        case "毫升": return "ml"
        case "升": return "L"
        default: return raw
        }
    }

    private static func isLikelySeasoning(name: String, rules: [ShelfLifeRule]) -> Bool {
        if seasoningKeywords.contains(name) { return true }
        if name.hasSuffix("用油") || name.hasSuffix("底油") || name.hasSuffix("酱汁") { return true }
        if let rule = matchRuleFlexible(for: name, rules: rules) {
            return rule.resolvedFoodGroup == .condiment || rule.resolvedFoodGroup == .oil
        }
        return false
    }

    private static func extractServings(from text: String) -> Int? {
        let cnMap = ["一": 1, "两": 2, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6]
        if let regex = try? NSRegularExpression(pattern: #"(?:份量|分量|人数)\s*:\s*([1-8一两二三四五六])\s*(?:人)?(?:份|食)?"#),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let r = Range(match.range(at: 1), in: text) {
            let token = String(text[r])
            return Int(token) ?? cnMap[token]
        }
        if let regex = try? NSRegularExpression(pattern: #"([1-8一两二三四五六])\s*人(?:份|食)"#),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let r = Range(match.range(at: 1), in: text) {
            let token = String(text[r])
            return Int(token) ?? cnMap[token]
        }
        return nil
    }

    private static func extractPrepMinutes(from text: String) -> Int? {
        if let regex = try? NSRegularExpression(pattern: #"(?:耗时|总时间|烹饪时间|约需|用时)[^0-9]{0,4}([0-9]{1,3})\s*分"#),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let r = Range(match.range(at: 1), in: text),
           let mins = Int(text[r]), mins > 0 && mins <= 300 {
            return mins
        }
        return nil
    }

    private static func extractTimerSeconds(from step: String) -> Int? {
        if let regex = try? NSRegularExpression(pattern: #"([0-9]+(?:\.[0-9]+)?)\s*(?:小时|h)"#, options: .caseInsensitive),
           let match = regex.firstMatch(in: step, range: NSRange(step.startIndex..., in: step)),
           let r = Range(match.range(at: 1), in: step),
           let val = Double(step[r]), val > 0 && val <= 6 {
            return Int((val * 3600).rounded())
        }
        if let regex = try? NSRegularExpression(pattern: #"([0-9]+)\s*(?:分钟|分)(?!钟?后?加)"#),
           let match = regex.firstMatch(in: step, range: NSRange(step.startIndex..., in: step)),
           let r = Range(match.range(at: 1), in: step),
           let val = Int(step[r]), val > 0 && val <= 180 {
            return val * 60
        }
        if let regex = try? NSRegularExpression(pattern: #"([0-9]+)\s*秒"#),
           let match = regex.firstMatch(in: step, range: NSRange(step.startIndex..., in: step)),
           let r = Range(match.range(at: 1), in: step),
           let val = Int(step[r]), val >= 10 && val <= 600 {
            return val
        }
        let cnMinutes: [(String, Int)] = [
            ("十五分钟", 15), ("二十分钟", 20), ("三十分钟", 30), ("十分钟", 10),
            ("八分钟", 8), ("六分钟", 6), ("五分钟", 5), ("三分钟", 3), ("两分钟", 2), ("一分钟", 1)
        ]
        for (word, mins) in cnMinutes where step.contains(word) {
            return mins * 60
        }
        return nil
    }

    private static func detectCookware(in text: String) -> [String] {
        var found: [String] = []
        for entry in cookwareKeywords {
            if entry.keywords.contains(where: { text.contains($0) }) {
                found.append(entry.code)
            }
        }
        return Array(found.prefix(3))
    }

    private static func detectFlavors(in text: String) -> [String] {
        var tags: [String] = []
        if ["酸辣", "剁椒", "小米辣", "美人椒", "泡菜", "陈醋", "柠檬", "酸汤", "打抛"].contains(where: { text.contains($0) }) {
            tags.append("酸辣")
        }
        if ["老干妈", "豆瓣酱", "麻辣", "红烧", "重口", "火锅", "咖喱", "孜然", "辣酱", "打抛", "鱼露"].contains(where: { text.contains($0) }) {
            tags.append("重口")
        }
        if ["清淡", "白灼", "清蒸", "水煮", "少油", "无油", "沙拉", "酸奶"].contains(where: { text.contains($0) }) {
            tags.append("清淡")
        }
        if tags.isEmpty || ["生抽", "蚝油", "咸鲜", "照烧", "黑椒", "番茄"].contains(where: { text.contains($0) }) {
            tags.append("咸鲜")
        }
        return Array(Set(tags)).sorted()
    }

    private static func detectGoals(in text: String, perServingKcal: Double, perServingProtein: Double) -> [String] {
        var tags: [String] = []
        if text.contains("减脂") || text.contains("低卡") || text.contains("轻食") || (perServingKcal > 0 && perServingKcal <= 420 && perServingProtein >= 20) {
            tags.append("减脂")
        }
        if text.contains("放纵") || text.contains("芝士") || text.contains("五花肉") || perServingKcal >= 620 {
            tags.append("放纵")
        }
        if tags.isEmpty || (perServingKcal >= 300 && perServingKcal <= 620) {
            tags.append("均衡")
        }
        return Array(Set(tags)).sorted()
    }
}
