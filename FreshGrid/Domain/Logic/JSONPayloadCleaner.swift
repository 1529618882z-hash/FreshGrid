import Foundation

enum JSONPayloadCleaner {
    /// Strips Markdown fenced code blocks or surrounding commentary to extract the root JSON object/array.
    static func extractJSONString(from raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        if let fenceStart = text.range(of: "```json", options: .caseInsensitive) {
            let remainder = text[fenceStart.upperBound...]
            if let fenceEnd = remainder.range(of: "```") {
                text = String(remainder[..<fenceEnd.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        } else if let fenceStart = text.range(of: "```") {
            let remainder = text[fenceStart.upperBound...]
            if let fenceEnd = remainder.range(of: "```") {
                text = String(remainder[..<fenceEnd.lowerBound])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        if let firstObj = text.firstIndex(of: "{"),
           let lastObj = text.lastIndex(of: "}"),
           firstObj < lastObj {
            if let firstArr = text.firstIndex(of: "["), firstArr < firstObj,
               let lastArr = text.lastIndex(of: "]"), lastArr > lastObj {
                return String(text[firstArr...lastArr])
            }
            return String(text[firstObj...lastObj])
        }

        if let firstArr = text.firstIndex(of: "["),
           let lastArr = text.lastIndex(of: "]"),
           firstArr < lastArr {
            return String(text[firstArr...lastArr])
        }

        return text
    }
}
