import Foundation

/// Keep only references in history: removing a document also removes access to its passages.
struct SuggestionSource: Codable, Sendable {
    enum Origin: Codable, Sendable {
        case document([String])
        case conversation(String)
    }

    let origin: Origin
    let title: String
    let length: Int
    var calculation: String?

    static func join(_ chunks: [DocumentChunkRecord]) -> String {
        chunks.map(\.content).joined(separator: "\n").replacingOccurrences(of: "|\n\n|", with: "|\n|")
    }

    static func figures(in text: String) -> [Range<String.Index>] {
        text.matches(of: /[-−+]?[$£€]?\d+(?:,\d{3})*(?:\.\d+)?%?(?!\w)/).map(\.range)
    }

    static func key(_ value: Substring) -> String {
        String(value.filter { !",$£€+".contains($0) }).replacingOccurrences(of: "−", with: "-")
    }

    static func matchingFigures(in text: String, answer: String) -> [Range<String.Index>] {
        let values = Set(figures(in: answer).map { key(answer[$0]) })
        return figures(in: text).filter { values.contains(key(text[$0])) }
    }
}

struct SuggestionPassage: Sendable {
    var source: SuggestionSource
    let text: String

    var reference: String { "[\(source.title)]\n\(text)" }

    // Rank retrieved context by overlap, without treating a model-written citation as proof.
    func relevance(to answer: String) -> Int {
        let figures = SuggestionSource.matchingFigures(in: text, answer: answer)
        func terms(_ value: String) -> Set<Substring> {
            Set(value.lowercased().split { !$0.isLetter }.filter { $0.count > 3 })
        }
        return Set(figures.map { text[$0] }).count * 100 + terms(answer).intersection(terms(text)).count
    }
}
