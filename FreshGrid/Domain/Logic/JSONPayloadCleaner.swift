import Foundation

enum JSONPayloadCleaner {
    /// Strips reasoning blocks, Markdown code fences, trailing commas, and unescaped
    /// control characters inside string literals to extract the root JSON object or array.
    static func extractJSONString(from raw: String) -> String {
        var text = stripBOMAndReasoning(raw)
        text = stripCodeFence(text)
        let extracted = extractRootBalancedOrPrefix(from: text)
        let escaped = escapeRawControlCharsInStrings(extracted)
        return removeTrailingCommas(in: escaped).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Recovers every complete JSON `{...}` object inside an array (for example `"recipes": [...]`)
    /// even when the trailing element was truncated mid-stream by `max_tokens`.
    static func salvageCompleteObjects(inArrayNamed key: String?, from raw: String) -> [String] {
        var text = stripBOMAndReasoning(raw)
        text = stripCodeFence(text)
        text = escapeRawControlCharsInStrings(text)

        let startIndex: String.Index
        if let key {
            guard let keyRange = text.range(of: "\"\(key)\"") else { return [] }
            let afterKey = text[keyRange.upperBound...]
            guard let bracketIdx = afterKey.firstIndex(of: "[") else { return [] }
            startIndex = text.index(after: bracketIdx)
        } else {
            guard let bracketIdx = text.firstIndex(of: "[") else { return [] }
            startIndex = text.index(after: bracketIdx)
        }

        var results: [String] = []
        var idx = startIndex
        var inString = false
        var escaped = false
        var depth = 0
        var objectStart: String.Index? = nil

        while idx < text.endIndex {
            let ch = text[idx]
            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                if ch == "\"" {
                    inString = true
                } else if ch == "{" {
                    if depth == 0 {
                        objectStart = idx
                    }
                    depth += 1
                } else if ch == "}" {
                    if depth > 0 {
                        depth -= 1
                        if depth == 0, let start = objectStart {
                            let slice = String(text[start...idx])
                            results.append(removeTrailingCommas(in: slice))
                            objectStart = nil
                        }
                    }
                } else if ch == "]" && depth == 0 {
                    break
                }
            }
            idx = text.index(after: idx)
        }

        return results
    }

    private static func stripBOMAndReasoning(_ raw: String) -> String {
        var text = raw.replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Strip <think>...</think> and <reasoning>...</reasoning> blocks emitted by reasoning models.
        for tag in ["think", "reasoning", "thought"] {
            let openTag = "<\(tag)>"
            let closeTag = "</\(tag)>"
            while let start = text.range(of: openTag, options: .caseInsensitive),
                  let end = text.range(of: closeTag, options: .caseInsensitive, range: start.upperBound..<text.endIndex) {
                text.removeSubrange(start.lowerBound..<end.upperBound)
            }
            if let strayClose = text.range(of: closeTag, options: [.caseInsensitive, .backwards]) {
                text = String(text[strayClose.upperBound...])
            }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func stripCodeFence(_ input: String) -> String {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let fenceStart = text.range(of: "```json", options: .caseInsensitive) {
            let remainder = text[fenceStart.upperBound...]
            if let fenceEnd = remainder.range(of: "```") {
                return String(remainder[..<fenceEnd.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            // Handle unclosed ```json when output was truncated.
            return String(remainder).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let fenceStart = text.range(of: "```") {
            let remainder = text[fenceStart.upperBound...]
            let contentStart: String.Index
            if let newline = remainder.firstIndex(of: "\n") {
                let header = remainder[..<newline].trimmingCharacters(in: .whitespaces)
                contentStart = header.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
                    ? remainder.index(after: newline)
                    : remainder.startIndex
            } else {
                contentStart = remainder.startIndex
            }
            let body = remainder[contentStart...]
            if let fenceEnd = body.range(of: "```") {
                return String(body[..<fenceEnd.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            return String(body).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }

    private static func extractRootBalancedOrPrefix(from text: String) -> String {
        guard let startIdx = text.firstIndex(where: { $0 == "{" || $0 == "[" }) else {
            return text
        }
        let openChar = text[startIdx]
        let closeChar: Character = openChar == "{" ? "}" : "]"

        var idx = startIdx
        var inString = false
        var escaped = false
        var depth = 0

        while idx < text.endIndex {
            let ch = text[idx]
            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
            } else {
                if ch == "\"" {
                    inString = true
                } else if ch == openChar {
                    depth += 1
                } else if ch == closeChar {
                    depth -= 1
                    if depth == 0 {
                        return String(text[startIdx...idx])
                    }
                }
            }
            idx = text.index(after: idx)
        }

        // Unbalanced (likely truncated): return slice starting from root opener for diagnostics or salvage.
        return String(text[startIdx...])
    }

    private static func escapeRawControlCharsInStrings(_ text: String) -> String {
        var out = String()
        out.reserveCapacity(text.count)
        var inString = false
        var escaped = false

        for ch in text {
            if inString {
                if escaped {
                    out.append(ch)
                    escaped = false
                } else if ch == "\\" {
                    out.append(ch)
                    escaped = true
                } else if ch == "\"" {
                    out.append(ch)
                    inString = false
                } else if ch == "\n" {
                    out.append("\\n")
                } else if ch == "\r" {
                    out.append("\\r")
                } else if ch == "\t" {
                    out.append("\\t")
                } else {
                    out.append(ch)
                }
            } else {
                if ch == "\"" {
                    inString = true
                }
                out.append(ch)
            }
        }
        return out
    }

    private static func removeTrailingCommas(in text: String) -> String {
        let chars = Array(text)
        var out: [Character] = []
        out.reserveCapacity(chars.count)
        var inString = false
        var escaped = false
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if inString {
                out.append(ch)
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
                i += 1
                continue
            }

            if ch == "\"" {
                inString = true
                out.append(ch)
                i += 1
                continue
            }

            if ch == "," {
                var look = i + 1
                while look < chars.count && chars[look].isWhitespace {
                    look += 1
                }
                if look < chars.count && (chars[look] == "}" || chars[look] == "]") {
                    i += 1
                    continue
                }
            }

            out.append(ch)
            i += 1
        }
        return String(out)
    }
}
