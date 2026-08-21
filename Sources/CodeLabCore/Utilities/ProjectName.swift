import Foundation

public enum ProjectName {
    public static func normalized(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "-")
            .filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
    }

    public static func isValid(_ value: String) -> Bool {
        let normalized = normalized(value)
        guard !normalized.isEmpty, normalized.count <= 63 else { return false }
        return normalized.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_"
        }
    }
}
