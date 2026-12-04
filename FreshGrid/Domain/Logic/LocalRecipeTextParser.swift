import Foundation

enum LocalRecipeTextParser {
    private static let cookwareKeywords: [(code: String, keywords: [String])] = [
        ("rice_cooker", ["电饭煲", "电饭锅", "煮饭键", "焖饭"]),
        ("steamer", ["电蒸锅", "蒸锅", "上汽", "隔水蒸", "蒸箱"]),
        ("air_fryer", ["空气炸锅", "炸锅"]),
        ("microwave", ["微波炉", "微波", "高火叮", "叮"]),
        ("oven", ["烤箱", "上下火", "预热"]),
        ("nonstick_pan", ["不粘锅", "平底锅", "香煎", "少油煎"]),
        ("wok", ["炒锅", "爆香", "翻炒", "颠锅", "大火炒"]),
        ("soup_pot", ["汤锅", "奶锅", "砂锅", "炖锅", "煮面", "水沸", "沸水"]),
        ("blender", ["破壁机", "榨汁机", "料理机", "搅拌机"]),
        ("health_pot", ["养生壶"]),
        ("no_cook", ["免开火", "凉拌", "直接组装", "无需加热"])
    ]

    private static let seasoningKeywords: Set<String> = [
        "盐", "食盐", "生抽", "老抽", "酱油", "蚝油", "陈醋", "香醋", "米醋", "白醋", "醋",
        "料酒", "花雕酒", "食用油", "花生油", "橄榄油", "香油", "芝麻油", "花椒油", "辣椒油",
        "白糖", "冰糖", "糖", "黑胡椒", "白胡椒", "胡椒粉", "孜然", "孜然粉", "五香粉",
        "十三香", "辣椒面", "辣椒粉", "鸡精", "味精", "松鲜鲜", "淀粉", "玉米淀粉",
        "小葱", "葱花", "葱", "生姜", "姜", "姜片", "大蒜", "蒜", "蒜末", "香菜",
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
        "瓣": 5, "片": 12, "段": 10, "根": 80, "把": 40, "撮": 2, "颗": 25,
        "袋": 120, "包": 120, "盒": 200, "罐": 150, "瓶": 250, "份": 150, "块": 40
    ]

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
                perServingNutrition: .zero,
                isFavorite: false,
                cookedCount: 0,
                matchReason: nil
            )
        }

        enum SectionMode { case header, ingredients, steps }
        var mode: SectionMode = .header
        var title = ""
        var summaryParts: [String] = []
        var ingredientLines: [String] = []
        var stepLines: [String] = []

        for line in lines {
            let cleanLine = stripLeadingHashtagsOrEmojiMarkers(line)
            if cleanLine.isEmpty { continue }

            // Check explicit section header like "食材：" / "用料:" / "做法：" / "步骤："
            if let inline = extractSectionInline(cleanLine, headers: ["食材", "材料", "用料", "配料", "主料", "辅料", "调料", "调味料", "准备材料", "所需食材"]) {
                mode = .ingredients
                if !inline.isEmpty {
                    ingredientLines.append(contentsOf: splitInlineIngredients(inline))
                }
                continue
            }

            if let inline = extractSectionInline(cleanLine, headers: ["步骤", "做法", "制作步骤", "制作方法", "烹饪步骤", "教程", "操作"]) {
                mode = .steps
                if !inline.isEmpty {
                    stepLines.append(inline)
                }
                continue
            }

            if let inlineTitle = extractSectionInline(cleanLine, headers: ["菜名", "标题", "名称", "食谱名"]) {
                if !inlineTitle.isEmpty { title = inlineTitle }
                continue
            }

            switch mode {
            case .header:
                if title.isEmpty {
                    title = cleanTitle(cleanLine)
                } else if looksLikeNumberedStep(cleanLine) {
                    mode = .steps
                    stepLines.append(cleanLine)
                } else if looksLikeIngredientLine(cleanLine) {
                    mode = .ingredients
                    ingredientLines.append(contentsOf: splitInlineIngredients(cleanLine))
                } else if !isMetadataOnlyLine(cleanLine) && summaryParts.count < 2 {
                    summaryParts.append(cleanLine)
                }

            case .ingredients:
                if looksLikeNumberedStep(cleanLine) && cleanLine.count > 12 {
                    mode = .steps
                    stepLines.append(cleanLine)
                } else {
                    ingredientLines.append(contentsOf: splitInlineIngredients(cleanLine))
                }

            case .steps:
                stepLines.append(cleanLine)
            }
        }

        let servings = extractServings(from: normalized) ?? 1
        let parsedIngredients = ingredientLines.compactMap { parseIngredientLine($0, rules: rules) }
        let parsedSteps = stepLines.enumerated().map { idx, text in
            let cleaned = stripStepPrefix(text)
            let timer = extractTimerSeconds(from: cleaned)
            return RecipeStep(index: idx + 1, instruction: cleaned, timerSeconds: timer)
        }.filter { !$0.instruction.isEmpty }

        let totalStepMinutes = parsedSteps.compactMap(\.timerSeconds).reduce(0, +) / 60
        let explicitMinutes = extractPrepMinutes(from: normalized)
        let prepMinutes = max(3, explicitMinutes ?? (totalStepMinutes > 0 ? totalStepMinutes + 5 : 15))

        let detectedCookware = detectCookware(in: normalized)
        let detectedFlavors = detectFlavors(in: normalized)
        let includesInstant = parsedIngredients.contains { ing in
            ShelfLifeCalculator.matchRule(name: ing.name, rules: rules)?.resolvedItemKind == .instantMeal
        } || ["泡面", "方便面", "螺蛳粉", "速冻", "即食", "罐头", "料理包"].contains(where: { normalized.contains($0) })

        let perServing = estimateNutrition(ingredients: parsedIngredients, servings: servings, rules: rules)
        let detectedGoals = detectGoals(in: normalized, perServingKcal: perServing.kcal, perServingProtein: perServing.proteinG)

        let summary = summaryParts.joined(separator: " ")
        return RecipeSnapshot(
            id: UUID(),
            title: title.isEmpty ? "导入菜谱" : String(title.prefix(32)),
            summary: summary.isEmpty ? "由文案自动转化，可按需微调克重与步骤。" : String(summary.prefix(80)),
            source: .importedText,
            baseServings: servings,
            prepMinutes: prepMinutes,
            flavorTags: detectedFlavors,
            goalTags: detectedGoals,
            includesInstantFood: includesInstant,
            requiredCookwareCodes: detectedCookware,
            ingredients: parsedIngredients,
            steps: parsedSteps,
            perServingNutrition: perServing,
            isFavorite: false,
            cookedCount: 0,
            matchReason: nil
        )
    }

    static func estimateNutrition(
        ingredients: [RecipeIngredient],
        servings: Int,
        rules: [ShelfLifeRule]
    ) -> NutritionSnapshot {
        var total = NutritionSnapshot.zero
        for ing in ingredients {
            if let rule = ShelfLifeCalculator.matchRule(name: ing.name, rules: rules),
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

    static func estimateIngredientKcal(name: String, amount: Double, unit: String, isSeasoning: Bool, rules: [ShelfLifeRule]) -> Double {
        guard let rule = ShelfLifeCalculator.matchRule(name: name, rules: rules),
              let kcal100 = rule.defaultKcalPer100g else {
            return 0
        }
        let grams = estimateGrams(amount: amount, unit: unit, rule: rule, isSeasoning: isSeasoning)
        return (kcal100 * grams / 100.0).rounded()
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

    private static func parseIngredientLine(_ rawLine: String, rules: [ShelfLifeRule]) -> RecipeIngredient? {
        var line = rawLine
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"^[-•·*▪▸◆●]\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"^[0-9]+[、.．]\s*"#, with: "", options: .regularExpression)
        guard !line.isEmpty else { return nil }

        let isOptional = line.contains("可选") || line.contains("选放") || line.contains("可不放")
        line = line
            .replacingOccurrences(of: #"[（(][^）)]*(?:可选|选放|可不放)[^）)]*[）)]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Handle vague seasoning words like "盐适量" / "黑胡椒少许"
        if let vagueMatch = line.range(of: #"(适量|少许|若干|一点|一点点|按口味)$"#, options: .regularExpression) {
            let name = line[..<vagueMatch.lowerBound]
                .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ":：")))
            guard !name.isEmpty else { return nil }
            let kcal = estimateIngredientKcal(name: name, amount: 0, unit: "g", isSeasoning: true, rules: rules)
            return RecipeIngredient(name: name, amount: 0, unit: "适量", isOptional: isOptional, isPantrySeasoning: true, estimatedKcal: kcal)
        }

        // Convert simple Chinese numerals before units (半/一/两/二/三/四/五/六)
        let normalizedLine = normalizeChineseNumerals(line)

        // Pattern A: "鸡胸肉 150g" / "番茄2个" / "生抽:1.5勺"
        let tailPattern = #"^([^\d:]+?)[\s:]*([0-9]+(?:\.[0-9]+)?)\s*(kg|g|ml|l|tbsp|tsp|千克|公斤|毫升|克|升|斤|两|大勺|小勺|汤匙|茶匙|勺|个|颗|根|枚|只|片|块|把|瓣|段|袋|包|盒|罐|瓶|碗|杯|份|撮)?$"#
        if let regex = try? NSRegularExpression(pattern: tailPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: normalizedLine, range: NSRange(normalizedLine.startIndex..., in: normalizedLine)),
           let nameRange = Range(match.range(at: 1), in: normalizedLine),
           let numRange = Range(match.range(at: 2), in: normalizedLine),
           let amount = Double(normalizedLine[numRange]) {
            let name = String(normalizedLine[nameRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let unit: String
            if match.range(at: 3).location != NSNotFound, let unitRange = Range(match.range(at: 3), in: normalizedLine) {
                unit = canonicalUnit(String(normalizedLine[unitRange]))
            } else {
                unit = "个"
            }
            guard !name.isEmpty else { return nil }
            let isSeasoning = isLikelySeasoning(name: name, rules: rules)
            let kcal = estimateIngredientKcal(name: name, amount: amount, unit: unit, isSeasoning: isSeasoning, rules: rules)
            return RecipeIngredient(name: name, amount: amount, unit: unit, isOptional: isOptional, isPantrySeasoning: isSeasoning, estimatedKcal: kcal)
        }

        // Pattern B: "2个番茄" / "150g鸡胸肉"
        let headPattern = #"^([0-9]+(?:\.[0-9]+)?)\s*(kg|g|ml|l|千克|公斤|毫升|克|升|斤|两|大勺|小勺|汤匙|茶匙|勺|个|颗|根|枚|只|片|块|把|瓣|段|袋|包|盒|罐|瓶|碗|杯|份)\s*(.+)$"#
        if let regex = try? NSRegularExpression(pattern: headPattern, options: .caseInsensitive),
           let match = regex.firstMatch(in: normalizedLine, range: NSRange(normalizedLine.startIndex..., in: normalizedLine)),
           let numRange = Range(match.range(at: 1), in: normalizedLine),
           let unitRange = Range(match.range(at: 2), in: normalizedLine),
           let nameRange = Range(match.range(at: 3), in: normalizedLine),
           let amount = Double(normalizedLine[numRange]) {
            let name = String(normalizedLine[nameRange]).trimmingCharacters(in: .whitespacesAndNewlines)
            let unit = canonicalUnit(String(normalizedLine[unitRange]))
            guard !name.isEmpty else { return nil }
            let isSeasoning = isLikelySeasoning(name: name, rules: rules)
            let kcal = estimateIngredientKcal(name: name, amount: amount, unit: unit, isSeasoning: isSeasoning, rules: rules)
            return RecipeIngredient(name: name, amount: amount, unit: unit, isOptional: isOptional, isPantrySeasoning: isSeasoning, estimatedKcal: kcal)
        }

        // Bare ingredient name without number
        let isSeasoning = isLikelySeasoning(name: line, rules: rules)
        let kcal = estimateIngredientKcal(name: line, amount: isSeasoning ? 0 : 1, unit: isSeasoning ? "g" : "份", isSeasoning: isSeasoning, rules: rules)
        return RecipeIngredient(
            name: String(line.prefix(24)),
            amount: isSeasoning ? 0 : 1,
            unit: isSeasoning ? "适量" : "份",
            isOptional: isOptional,
            isPantrySeasoning: isSeasoning,
            estimatedKcal: kcal
        )
    }

    private static func splitInlineIngredients(_ line: String) -> [String] {
        let separators = CharacterSet(charactersIn: "、，,;；")
        let parts = line.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts
    }

    private static func extractSectionInline(_ line: String, headers: [String]) -> String? {
        let stripped = line.replacingOccurrences(of: #"^[#【\[\s*]+"#, with: "", options: .regularExpression)
        for header in headers {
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
        }
        return nil
    }

    private static func looksLikeNumberedStep(_ line: String) -> Bool {
        line.range(of: #"^(?:[0-9]{1,2}[.、．)）]|[①②③④⑤⑥⑦⑧⑨⑩]|第[一二三四五六七八九十0-9]+步|step\s*[0-9]+)"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func looksLikeIngredientLine(_ line: String) -> Bool {
        line.range(of: #"(?:[0-9]+(?:\.[0-9]+)?|半|一|两|二|三)\s*(?:g|kg|ml|l|克|毫升|勺|个|颗|根|片|块|袋|包|盒|把|瓣)|适量$|少许$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func isMetadataOnlyLine(_ line: String) -> Bool {
        line.hasPrefix("耗时") || line.hasPrefix("时间") || line.hasPrefix("份量") || line.hasPrefix("人数") || line.hasPrefix("难度")
    }

    private static func stripStepPrefix(_ line: String) -> String {
        line.replacingOccurrences(
            of: #"^(?:[0-9]{1,2}[.、．)）]\s*|[①②③④⑤⑥⑦⑧⑨⑩]\s*|第[一二三四五六七八九十0-9]+步[:\s]*|step\s*[0-9]+[:.\s]*|[-•·]\s*)"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        ).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripLeadingHashtagsOrEmojiMarkers(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        // Skip pure hashtag footer lines like "#一人食 #电饭煲食谱"
        if trimmed.hasPrefix("#") && !trimmed.contains(":") && trimmed.split(separator: " ").allSatisfy({ $0.hasPrefix("#") }) {
            return ""
        }
        return trimmed
    }

    private static func cleanTitle(_ line: String) -> String {
        line.replacingOccurrences(of: #"^[#【\[]+\s*"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s*[】\]]+$"#, with: "", options: .regularExpression)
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
        if let rule = ShelfLifeCalculator.matchRule(name: name, rules: rules) {
            return rule.resolvedFoodGroup == .condiment || rule.resolvedFoodGroup == .oil
        }
        return false
    }

    private static func extractServings(from text: String) -> Int? {
        let cnMap = ["一": 1, "两": 2, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6]
        if let regex = try? NSRegularExpression(pattern: #"([1-6一两二三四五六])\s*人(?:份|食)"#),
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
        if ["酸辣", "剁椒", "小米辣", "泡菜", "陈醋", "柠檬", "酸汤"].contains(where: { text.contains($0) }) {
            tags.append("酸辣")
        }
        if ["老干妈", "豆瓣酱", "麻辣", "红烧", "重口", "火锅", "咖喱", "孜然", "辣酱"].contains(where: { text.contains($0) }) {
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
