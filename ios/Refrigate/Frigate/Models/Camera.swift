import Foundation

struct Camera: Equatable, Hashable, Identifiable, Sendable {
    var id: String { name }
    let name: String
    let enabled: Bool
    let trackedObjects: [String]
    let hasAudio: Bool

    /// UI-friendly version of `name`. Splits trailing digit runs into a separate
    /// word, replaces `_` and `-` with spaces, and title-cases the rest.
    var displayName: String {
        guard !name.isEmpty else { return name }

        let separated = name.replacingOccurrences(of: "_", with: " ")
                            .replacingOccurrences(of: "-", with: " ")

        var trailingDigits = ""
        var withoutDigits = separated
        while let last = withoutDigits.last, last.isNumber {
            trailingDigits = String(last) + trailingDigits
            withoutDigits.removeLast()
        }
        let trimmed = withoutDigits.trimmingCharacters(in: .whitespaces)

        if trimmed.isEmpty { return name }

        let words = trimmed.split(separator: " ").map { word -> String in
            guard let first = word.first else { return String(word) }
            return first.uppercased() + word.dropFirst()
        }
        let prettyWords = words.joined(separator: " ")
        if trailingDigits.isEmpty { return prettyWords }
        return "\(prettyWords) \(trailingDigits)"
    }
}
