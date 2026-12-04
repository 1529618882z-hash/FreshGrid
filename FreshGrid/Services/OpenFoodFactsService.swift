import Foundation

struct OpenFoodFactsService: OpenFoodFactsServiceProtocol {
    private let timeoutSeconds: TimeInterval

    init(timeoutSeconds: TimeInterval = 5.0) {
        self.timeoutSeconds = timeoutSeconds
    }

    func lookup(barcode: String) async throws -> BarcodeLookupResult? {
        let cleaned = barcode.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty,
              let encoded = cleaned.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(encoded).json") else {
            return nil
        }

        var request = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        request.httpMethod = "GET"
        request.setValue("FreshGrid-iOS/0.1 (local barcode cache)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = root["status"] as? Int, status == 1,
              let product = root["product"] as? [String: Any] else {
            return nil
        }

        let rawName = (product["product_name_zh"] as? String)
            ?? (product["product_name"] as? String)
            ?? (product["generic_name"] as? String)
            ?? ""
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }

        let brand = (product["brands"] as? String)?.split(separator: ",").first.map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let categoriesText = ((product["categories"] as? String) ?? "").lowercased()
        let inferredKind: InventoryItemKind
        if categoriesText.contains("sauce") || categoriesText.contains("condiment") || categoriesText.contains("oil") || categoriesText.contains("vinegar") || name.contains("酱") || name.contains("醋") || name.contains("油") || name.contains("生抽") {
            inferredKind = .condiment
        } else if categoriesText.contains("fresh") || categoriesText.contains("milk") || categoriesText.contains("yogurt") || categoriesText.contains("fruit") || categoriesText.contains("vegetable") {
            inferredKind = .fresh
        } else {
            inferredKind = .instantMeal
        }

        let (qty, unit) = parseQuantity(product["quantity"] as? String, fallbackUnit: inferredKind.defaultUnit)

        let nutriments = product["nutriments"] as? [String: Any] ?? [:]
        let kcal = numericValue(nutriments["energy-kcal_100g"])
            ?? (numericValue(nutriments["energy-kj_100g"]).map { ($0 / 4.184).rounded() })
            ?? 0
        let protein = numericValue(nutriments["proteins_100g"]) ?? 0
        let carbs = numericValue(nutriments["carbohydrates_100g"]) ?? 0
        let fat = numericValue(nutriments["fat_100g"]) ?? 0

        let basis: NutritionBasis = (unit == .milliliter || unit == .liter) ? .per100ml : .per100g

        return BarcodeLookupResult(
            barcode: cleaned,
            name: name,
            brand: brand,
            itemKind: inferredKind,
            categoryTag: "other",
            defaultQuantity: qty,
            defaultUnit: unit,
            defaultShelfLifeDays: nil,
            openedShelfLifeDays: nil,
            nutritionBasis: basis,
            nutrition: NutritionSnapshot(kcal: kcal, proteinG: protein, carbsG: carbs, fatG: fat),
            lastKnownPrice: nil,
            source: .openFoodFacts
        )
    }

    private func numericValue(_ raw: Any?) -> Double? {
        if let doubleVal = raw as? Double { return doubleVal }
        if let intVal = raw as? Int { return Double(intVal) }
        if let strVal = raw as? String { return Double(strVal) }
        return nil
    }

    private func parseQuantity(_ raw: String?, fallbackUnit: MeasurementUnit) -> (Double, MeasurementUnit) {
        guard let text = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !text.isEmpty else {
            return (1, fallbackUnit)
        }
        let pattern = #"([0-9]+(?:\.[0-9]+)?)\s*(kg|g|ml|l|克|千克|毫升|升)"#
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
