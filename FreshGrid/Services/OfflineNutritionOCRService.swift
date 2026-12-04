import Foundation
import UIKit
import Vision

struct OfflineNutritionOCRResult: Hashable, Sendable {
    var nutrition: NutritionSnapshot
    var basis: NutritionBasis
    var recognizedRawText: String
    var matchedFieldCount: Int
}

enum OfflineNutritionOCRService {
    /// On-device free Chinese nutrition table OCR using Apple Vision `VNRecognizeTextRequest`.
    /// Converts kJ to kcal automatically (1 kcal = 4.184 kJ).
    static func extractNutrition(from imageData: Data) async -> OfflineNutritionOCRResult {
        await Task.detached(priority: .userInitiated) {
            guard let uiImage = UIImage(data: imageData),
                  let cgImage = uiImage.cgImage else {
                return OfflineNutritionOCRResult(nutrition: .zero, basis: .per100g, recognizedRawText: "", matchedFieldCount: 0)
            }

            let request = VNRecognizeTextRequest()
            request.recognitionLanguages = ["zh-Hans", "en-US"]
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
                let lines = (request.results ?? [])
                    .compactMap { $0.topCandidates(1).first?.string }
                let merged = lines.joined(separator: "\n")
                return parseNutritionText(merged)
            } catch {
                return OfflineNutritionOCRResult(nutrition: .zero, basis: .per100g, recognizedRawText: "", matchedFieldCount: 0)
            }
        }.value
    }

    static func parseNutritionText(_ rawText: String) -> OfflineNutritionOCRResult {
        let normalized = rawText
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: "，", with: ".")
            .replacingOccurrences(of: "。", with: ".")
            .replacingOccurrences(of: "千焦", with: "kJ")
            .replacingOccurrences(of: "千卡", with: "kcal")
            .replacingOccurrences(of: "大卡", with: "kcal")
            .replacingOccurrences(of: "克", with: "g")
            .replacingOccurrences(of: "毫升", with: "ml")

        let compact = normalized.replacingOccurrences(of: "\n", with: " ")

        let basis: NutritionBasis
        if compact.range(of: #"每\s*100\s*ml"#, options: [.regularExpression, .caseInsensitive]) != nil {
            basis = .per100ml
        } else if compact.range(of: #"每\s*份|per\s*serving"#, options: [.regularExpression, .caseInsensitive]) != nil,
                  compact.range(of: #"100\s*g"#, options: [.regularExpression, .caseInsensitive]) == nil {
            basis = .perServing
        } else {
            basis = .per100g
        }

        var kcal: Double = 0
        var matched = 0

        if let val = firstNumber(in: compact, pattern: #"(?:能量|热量|Energy)[^0-9]{0,12}([0-9]+(?:\.[0-9]+)?)\s*kcal"#) {
            kcal = val
            matched += 1
        } else if let kj = firstNumber(in: compact, pattern: #"(?:能量|热量|Energy)[^0-9]{0,12}([0-9]+(?:\.[0-9]+)?)\s*kJ"#) {
            kcal = (kj / 4.184).rounded()
            matched += 1
        } else if let kj = firstNumber(in: compact, pattern: #"([0-9]{2,4}(?:\.[0-9]+)?)\s*kJ"#) {
            kcal = (kj / 4.184).rounded()
            matched += 1
        }

        let protein = firstNumber(in: compact, pattern: #"(?:蛋白质|蛋白|Protein)[^0-9]{0,12}([0-9]+(?:\.[0-9]+)?)\s*g?"#) ?? 0
        if protein > 0 { matched += 1 }

        let fat = firstNumber(in: compact, pattern: #"(?:脂肪|Fat)[^0-9]{0,12}([0-9]+(?:\.[0-9]+)?)\s*g?"#) ?? 0
        if fat > 0 { matched += 1 }

        let carbs = firstNumber(in: compact, pattern: #"(?:碳水化合物|碳水|Carbohydrate)[^0-9]{0,12}([0-9]+(?:\.[0-9]+)?)\s*g?"#) ?? 0
        if carbs > 0 { matched += 1 }

        return OfflineNutritionOCRResult(
            nutrition: NutritionSnapshot(kcal: kcal, proteinG: protein, carbsG: carbs, fatG: fat),
            basis: basis,
            recognizedRawText: rawText,
            matchedFieldCount: matched
        )
    }

    private static func firstNumber(in text: String, pattern: String) -> Double? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return Double(text[range])
    }
}
