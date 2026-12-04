import Foundation

struct OpenFoodFactsService: OpenFoodFactsServiceProtocol {
    private let configStore: BarcodeSourceConfigStore
    private let timeoutSeconds: TimeInterval

    init(
        configStore: BarcodeSourceConfigStore = BarcodeSourceConfigStore(),
        timeoutSeconds: TimeInterval = 8.0
    ) {
        self.configStore = configStore
        self.timeoutSeconds = timeoutSeconds
    }

    func lookup(barcode: String) async throws -> BarcodeLookupResult? {
        let outcome = await lookupWithTrace(barcode: barcode, rules: [])
        return outcome.result
    }

    func lookupWithTrace(barcode: String, rules: [ShelfLifeRule]) async -> BarcodeLookupOutcome {
        let cleaned = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            return BarcodeLookupOutcome(barcode: cleaned, result: nil, traces: [])
        }

        let config = configStore.load()
        var traces: [BarcodeSourceTrace] = []

        // 1. MXNZP / RollTools (domestic China 69 EAN-13 database)
        if config.hasMXNZP {
            let (hit, detail) = await queryMXNZP(barcode: cleaned, config: config, rules: rules)
            traces.append(BarcodeSourceTrace(sourceName: "MXNZP 国内 69 码库", detail: detail, hit: hit != nil))
            if let hit {
                return BarcodeLookupOutcome(barcode: cleaned, result: hit, traces: traces)
            }
        } else {
            traces.append(BarcodeSourceTrace(sourceName: "MXNZP 国内 69 码库", detail: "未配置 app_id 与 app_secret", hit: false))
        }

        // 2. Custom HTTP barcode source (Aliyun AppCode / ShowAPI / Tanshu / self-hosted)
        if config.hasCustomAPI {
            let (hit, detail) = await queryCustomAPI(barcode: cleaned, config: config, rules: rules)
            traces.append(BarcodeSourceTrace(sourceName: "自定义条码接口", detail: detail, hit: hit != nil))
            if let hit {
                return BarcodeLookupOutcome(barcode: cleaned, result: hit, traces: traces)
            }
        }

        // 3. Open Food Facts China mirror
        if config.enableOpenFoodFactsCN {
            let (hit, detail) = await queryOpenFoodFacts(
                barcode: cleaned,
                host: "cn.openfoodfacts.org",
                rules: rules
            )
            traces.append(BarcodeSourceTrace(sourceName: "Open Food Facts 中国站", detail: detail, hit: hit != nil))
            if let hit {
                return BarcodeLookupOutcome(barcode: cleaned, result: hit, traces: traces)
            }
        }

        // 4. Open Food Facts Global
        if config.enableOpenFoodFactsGlobal {
            let (hit, detail) = await queryOpenFoodFacts(
                barcode: cleaned,
                host: "world.openfoodfacts.org",
                rules: rules
            )
            traces.append(BarcodeSourceTrace(sourceName: "Open Food Facts 全球站", detail: detail, hit: hit != nil))
            if let hit {
                return BarcodeLookupOutcome(barcode: cleaned, result: hit, traces: traces)
            }
        }

        // 5. UPCitemdb free trial public endpoint
        if config.enableUPCItemDB {
            let (hit, detail) = await queryUPCItemDB(barcode: cleaned, rules: rules)
            traces.append(BarcodeSourceTrace(sourceName: "UPCitemdb 公开库", detail: detail, hit: hit != nil))
            if let hit {
                return BarcodeLookupOutcome(barcode: cleaned, result: hit, traces: traces)
            }
        }

        return BarcodeLookupOutcome(barcode: cleaned, result: nil, traces: traces)
    }

    // MARK: - MXNZP (RollToolsApi)

    private func queryMXNZP(
        barcode: String,
        config: BarcodeSourceConfig,
        rules: [ShelfLifeRule]
    ) async -> (BarcodeLookupResult?, String) {
        var components = URLComponents(string: "https://www.mxnzp.com/api/barcode/goods/details")
        components?.queryItems = [
            URLQueryItem(name: "barcode", value: barcode),
            URLQueryItem(name: "app_id", value: config.mxnzpAppId.trimmingCharacters(in: .whitespacesAndNewlines)),
            URLQueryItem(name: "app_secret", value: config.mxnzpAppSecret.trimmingCharacters(in: .whitespacesAndNewlines))
        ]
        guard let url = components?.url else {
            return (nil, "请求地址无效")
        }

        var request = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        request.httpMethod = "GET"

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return (nil, "响应异常") }
            guard (200...299).contains(http.statusCode) else { return (nil, "HTTP \(http.statusCode)") }
            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return (nil, "JSON 解析失败")
            }
            let code = (root["code"] as? Int) ?? 0
            let msg = (root["msg"] as? String) ?? "未命中"
            guard code == 1, let body = root["data"] as? [String: Any] else {
                return (nil, msg)
            }
            let rawName = (body["goodsName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !rawName.isEmpty else { return (nil, "商品名为空") }

            let brand = (body["brand"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let standard = (body["standard"] as? String) ?? rawName
            let price = numericValue(body["price"])

            let result = buildEnrichedResult(
                barcode: barcode,
                name: rawName,
                brand: brand?.isEmpty == true ? nil : brand,
                specText: standard,
                price: price,
                explicitNutrition: nil,
                source: .mxnzp,
                rules: rules
            )
            return (result, "命中「\(rawName)」")
        } catch let err as URLError where err.code == .timedOut {
            return (nil, "请求超时")
        } catch {
            return (nil, "网络失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Custom HTTP Template (Aliyun Market / ShowAPI / Tanshu / Self-hosted)

    private func queryCustomAPI(
        barcode: String,
        config: BarcodeSourceConfig,
        rules: [ShelfLifeRule]
    ) async -> (BarcodeLookupResult?, String) {
        let encoded = barcode.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? barcode
        let urlString = config.customURLTemplate
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "{barcode}", with: encoded)
        guard let url = URL(string: urlString) else {
            return (nil, "URL 模板格式无效")
        }

        var request = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        request.httpMethod = "GET"
        let auth = config.customAuthHeader.trimmingCharacters(in: .whitespacesAndNewlines)
        if !auth.isEmpty {
            request.setValue(auth, forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return (nil, "响应异常") }
            if http.statusCode == 401 || http.statusCode == 403 {
                return (nil, "鉴权失败 HTTP \(http.statusCode)")
            }
            guard (200...299).contains(http.statusCode) else { return (nil, "HTTP \(http.statusCode)") }
            guard let json = try? JSONSerialization.jsonObject(with: data) else {
                return (nil, "返回非 JSON")
            }

            guard let name = findFirstString(
                in: json,
                keys: ["goodsName", "goods_name", "product_name", "name", "title", "trademark_name"]
            ), !name.isEmpty else {
                return (nil, "未在响应中找到商品名称")
            }

            let brand = findFirstString(in: json, keys: ["brand", "brands", "trademark"])
            let spec = findFirstString(in: json, keys: ["standard", "spec", "specification", "size", "quantity"]) ?? name
            let price = findFirstNumber(in: json, keys: ["price", "ref_price", "lowest_recorded_price"])

            let result = buildEnrichedResult(
                barcode: barcode,
                name: name,
                brand: brand,
                specText: spec,
                price: price,
                explicitNutrition: nil,
                source: .customAPI,
                rules: rules
            )
            return (result, "命中「\(name)」")
        } catch let err as URLError where err.code == .timedOut {
            return (nil, "请求超时")
        } catch {
            return (nil, "网络失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Open Food Facts

    private func queryOpenFoodFacts(
        barcode: String,
        host: String,
        rules: [ShelfLifeRule]
    ) async -> (BarcodeLookupResult?, String) {
        guard let encoded = barcode.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://\(host)/api/v2/product/\(encoded).json") else {
            return (nil, "地址无效")
        }

        var request = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        request.httpMethod = "GET"
        request.setValue("FreshGrid-iOS/0.2 (contact: local-app)", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return (nil, "响应异常") }
            if http.statusCode == 404 { return (nil, "库内无此条码") }
            if http.statusCode == 429 { return (nil, "触发频控限制") }
            guard (200...299).contains(http.statusCode) else { return (nil, "HTTP \(http.statusCode)") }

            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let status = root["status"] as? Int, status == 1,
                  let product = root["product"] as? [String: Any] else {
                return (nil, "库内无此条码")
            }

            let rawName = [
                product["product_name_zh"] as? String,
                product["product_name_zh-hans"] as? String,
                product["product_name"] as? String,
                product["generic_name_zh"] as? String,
                product["generic_name"] as? String
            ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first(where: { !$0.isEmpty }) ?? ""

            guard !rawName.isEmpty else { return (nil, "记录缺少商品名") }

            let brand = (product["brands"] as? String)?
                .split(separator: ",")
                .first
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }

            let nutriments = product["nutriments"] as? [String: Any] ?? [:]
            let kcal = numericValue(nutriments["energy-kcal_100g"])
                ?? numericValue(nutriments["energy-kj_100g"]).map { ($0 / 4.184).rounded() }
                ?? numericValue(nutriments["energy_100g"]).map { $0 > 900 ? ($0 / 4.184).rounded() : $0 }
                ?? 0
            let protein = numericValue(nutriments["proteins_100g"]) ?? 0
            let carbs = numericValue(nutriments["carbohydrates_100g"]) ?? 0
            let fat = numericValue(nutriments["fat_100g"]) ?? 0
            let nutrition: NutritionSnapshot? = (kcal > 0 || protein > 0 || carbs > 0 || fat > 0)
                ? NutritionSnapshot(kcal: kcal, proteinG: protein, carbsG: carbs, fatG: fat)
                : nil

            let spec = (product["quantity"] as? String) ?? rawName
            let result = buildEnrichedResult(
                barcode: barcode,
                name: rawName,
                brand: brand?.isEmpty == true ? nil : brand,
                specText: spec,
                price: nil,
                explicitNutrition: nutrition,
                source: .openFoodFacts,
                rules: rules
            )
            return (result, "命中「\(rawName)」")
        } catch let err as URLError where err.code == .timedOut {
            return (nil, "请求超时")
        } catch {
            return (nil, "连接失败：\(error.localizedDescription)")
        }
    }

    // MARK: - UPCitemdb Trial

    private func queryUPCItemDB(
        barcode: String,
        rules: [ShelfLifeRule]
    ) async -> (BarcodeLookupResult?, String) {
        guard let encoded = barcode.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://api.upcitemdb.com/prod/trial/lookup?upc=\(encoded)") else {
            return (nil, "地址无效")
        }

        var request = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else { return (nil, "响应异常") }
            if http.statusCode == 429 { return (nil, "今日公开额度已满") }
            if http.statusCode == 400 || http.statusCode == 404 { return (nil, "库内无此条码") }
            guard (200...299).contains(http.statusCode) else { return (nil, "HTTP \(http.statusCode)") }

            guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let items = root["items"] as? [[String: Any]],
                  let first = items.first,
                  let title = (first["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty else {
                return (nil, "库内无此条码")
            }

            let brand = (first["brand"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let spec = (first["size"] as? String) ?? (first["weight"] as? String) ?? title
            let currency = (first["currency"] as? String)?.uppercased()
            let price = currency == "CNY" ? numericValue(first["lowest_recorded_price"]) : nil

            let result = buildEnrichedResult(
                barcode: barcode,
                name: title,
                brand: brand?.isEmpty == true ? nil : brand,
                specText: spec,
                price: price,
                explicitNutrition: nil,
                source: .upcItemDB,
                rules: rules
            )
            return (result, "命中「\(title)」")
        } catch let err as URLError where err.code == .timedOut {
            return (nil, "请求超时")
        } catch {
            return (nil, "连接失败：\(error.localizedDescription)")
        }
    }

    // MARK: - Helpers

    private func buildEnrichedResult(
        barcode: String,
        name: String,
        brand: String?,
        specText: String,
        price: Double?,
        explicitNutrition: NutritionSnapshot?,
        source: BarcodeSource,
        rules: [ShelfLifeRule]
    ) -> BarcodeLookupResult {
        let matchedRule = ShelfLifeCalculator.matchRule(name: name, rules: rules)

        let inferredKind: InventoryItemKind
        if let matchedRule {
            inferredKind = matchedRule.resolvedItemKind
        } else if ["酱", "醋", "油", "生抽", "老抽", "蚝油", "料酒", "盐", "糖", "椒", "底料", "咖喱"].contains(where: { name.contains($0) }) {
            inferredKind = .condiment
        } else if ["奶", "酸奶", "蛋", "肉", "鱼", "虾", "菜", "果", "豆腐", "吐司", "面包"].contains(where: { name.contains($0) }) {
            inferredKind = .fresh
        } else {
            inferredKind = .instantMeal
        }

        let (qty, unit) = parseQuantity(specText, fallbackUnit: inferredKind.defaultUnit)
        let basis: NutritionBasis = (unit == .milliliter || unit == .liter) ? .per100ml : .per100g

        let finalNutrition: NutritionSnapshot
        if let explicitNutrition {
            finalNutrition = explicitNutrition
        } else if let rule = matchedRule, let kcal = rule.defaultKcalPer100g {
            finalNutrition = NutritionSnapshot(
                kcal: kcal,
                proteinG: rule.defaultProteinPer100g ?? 0,
                carbsG: rule.defaultCarbsPer100g ?? 0,
                fatG: rule.defaultFatPer100g ?? 0
            )
        } else {
            finalNutrition = .zero
        }

        return BarcodeLookupResult(
            barcode: barcode,
            name: name,
            brand: brand,
            itemKind: inferredKind,
            categoryTag: matchedRule?.categoryTag ?? "other",
            defaultQuantity: qty,
            defaultUnit: unit,
            defaultShelfLifeDays: nil,
            openedShelfLifeDays: nil,
            nutritionBasis: basis,
            nutrition: finalNutrition,
            lastKnownPrice: price,
            source: source
        )
    }

    private func numericValue(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d > 0 ? d : nil }
        if let i = raw as? Int { return i > 0 ? Double(i) : nil }
        if let s = raw as? String {
            let cleaned = s.replacingOccurrences(of: "¥", with: "")
                .replacingOccurrences(of: "元", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let d = Double(cleaned), d > 0 { return d }
        }
        return nil
    }

    private func findFirstString(in object: Any, keys: [String]) -> String? {
        if let dict = object as? [String: Any] {
            for key in keys {
                if let str = dict[key] as? String {
                    let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                }
            }
            for value in dict.values {
                if let nested = findFirstString(in: value, keys: keys) {
                    return nested
                }
            }
        } else if let arr = object as? [Any] {
            for item in arr {
                if let nested = findFirstString(in: item, keys: keys) {
                    return nested
                }
            }
        }
        return nil
    }

    private func findFirstNumber(in object: Any, keys: [String]) -> Double? {
        if let dict = object as? [String: Any] {
            for key in keys {
                if let val = numericValue(dict[key]) { return val }
            }
            for value in dict.values {
                if let nested = findFirstNumber(in: value, keys: keys) {
                    return nested
                }
            }
        } else if let arr = object as? [Any] {
            for item in arr {
                if let nested = findFirstNumber(in: item, keys: keys) {
                    return nested
                }
            }
        }
        return nil
    }

    private func parseQuantity(_ raw: String?, fallbackUnit: MeasurementUnit) -> (Double, MeasurementUnit) {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !text.isEmpty else {
            return (1, fallbackUnit)
        }
        let pattern = #"([0-9]+(?:\.[0-9]+)?)\s*(kg|g|ml|l|克|千克|公斤|毫升|升)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let numRange = Range(match.range(at: 1), in: text),
              let unitRange = Range(match.range(at: 2), in: text),
              let value = Double(text[numRange]), value > 0 else {
            return (1, fallbackUnit)
        }
        return (value, MeasurementUnit.parseFlexible(String(text[unitRange])))
    }
}
