import Foundation

/// A number as somebody typed it: "1,5" and "1.5" are the same whatever the
/// system's own mark is, but "15,000" is fifteen thousand to an American and
/// fifteen to a Russian, and a price must not come out a thousand times less.
public enum NumberText {
    /// `decimalMark` is the one the reader of the screen is used to.
    public static func read(_ text: String, decimalMark: String) -> Double? {
        let plain = text.filter { !$0.isWhitespace && !"'’_".contains($0) }
        let isNegative = plain.hasPrefix("-") || plain.hasPrefix("−")
        let digits = isNegative ? String(plain.dropFirst()) : plain
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber || ".,".contains($0) }), digits.contains(where: \.isNumber) else { return nil }

        let marks = digits.filter { ".,".contains($0) }
        var decimal: Character?
        if let last = marks.last {
            let parts = digits.split(whereSeparator: { ".,".contains($0) }, omittingEmpty: false)
            let isGrouped = parts.dropFirst().allSatisfy { $0.count == 3 } && (1...3).contains(parts[0].count) && parts[0] != "0"
            if Set(marks).count > 1 {
                // "1,234.5": the last is the decimal one, and stands once.
                guard marks.filter({ $0 == last }).count == 1 else { return nil }
                decimal = last
            } else if marks.count > 1 {
                guard isGrouped else { return nil }
            } else if !isGrouped || String(last) == decimalMark {
                decimal = last
            }
        }
        let written = String(digits.compactMap { $0 == decimal ? "." : ".,".contains($0) ? nil : $0 })
        return Double(written).map { isNegative ? -$0 : $0 }
    }
}

private extension String {
    func split(whereSeparator isSeparator: (Character) -> Bool, omittingEmpty: Bool) -> [Substring] {
        split(maxSplits: .max, omittingEmptySubsequences: omittingEmpty, whereSeparator: isSeparator)
    }
}
