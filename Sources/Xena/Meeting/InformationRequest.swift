import Foundation

/// Detect information requests on finalized speech, not every partial transcription update.
struct InformationRequest {
    private var previous = ""
    private var lastTime: TimeInterval = -.infinity
    private static let repeatWindow: TimeInterval = 10

    static func matches(_ text: String) -> Bool {
        let speech = text.lowercased().replacingOccurrences(of: "’", with: "'")
        return speech.contains(/\b(?:what|when|where|who|which|how)\b[^?]*\?/)
            || speech.contains(/\b(?:(?:what|when|where|who|which) (?:was|were|is|are|did|do|does|has|have|had|can|will)|what's|how (?:much|many|long|did|does|do|has|was|is|are))\b/)
            || speech.contains(/\b(?:(?:good|useful|helpful|need|like|want) to know|(?:can't|cannot|don't|do not) (?:recall|remember|know))\b/)
            || speech.contains(/\b(?:(?:can|could|would) (?:you|we) (?:check|confirm|tell|find|remind)|(?:remind|tell|show) me|look up|pull up|compare|calculate)\b/)
    }

    mutating func shouldReview(_ text: String, at time: TimeInterval) -> Bool {
        guard Self.matches(text) else { return false }
        let key = text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        guard key != previous || time - lastTime >= Self.repeatWindow else { return false }
        previous = key
        lastTime = time
        return true
    }
}
