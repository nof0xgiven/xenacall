import Foundation

enum MeetingPreferences {
    static let profileKey = "meeting.coachingProfile"
    static let fastAnswersKey = "meeting.fastAnswers"
    static var fastAnswers: Bool { UserDefaults.standard.object(forKey: fastAnswersKey) as? Bool ?? true }
    static let intervalKey = "autoSuggestInterval"
    static let intervalRange = 10.0...120.0
    static let systemAudioKey = "systemAudioEnabled"

    static var systemAudio: Bool { UserDefaults.standard.object(forKey: systemAudioKey) as? Bool ?? true }
    static var audioLabel: String { systemAudio ? "Microphone + system audio" : "Microphone only" }

    static func interval(in defaults: UserDefaults = .standard) -> TimeInterval {
        let seconds = defaults.double(forKey: intervalKey)
        return intervalRange.contains(seconds) ? seconds : 30
    }

    static func profile(in defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: profileKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }
}
