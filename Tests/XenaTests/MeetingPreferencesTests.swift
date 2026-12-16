import Foundation
import Testing
@testable import Xena

struct MeetingPreferencesTests {
    @Test func profileAndIntervalSurviveReopeningAndCanBeCleared() throws {
        let suite = UUID().uuidString
        let preferences = try #require(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let profile = "I’m Mark. Flag changes to customer commitments."
        let generic = SuggestionEngine.coachingPrompt(profile: MeetingPreferences.profile(in: preferences))
        #expect(MeetingPreferences.interval(in: preferences) == 30)
        preferences.set("  \(profile)\n", forKey: MeetingPreferences.profileKey)
        preferences.set(15, forKey: MeetingPreferences.intervalKey)
        let reopened = try #require(UserDefaults(suiteName: suite))
        let personalized = SuggestionEngine.coachingPrompt(profile: MeetingPreferences.profile(in: reopened))
        #expect(personalized.contains(profile))
        #expect(MeetingPreferences.interval(in: reopened) == 15)
        reopened.set(" \n", forKey: MeetingPreferences.profileKey)
        reopened.set(-1, forKey: MeetingPreferences.intervalKey)
        #expect(SuggestionEngine.coachingPrompt(profile: MeetingPreferences.profile(in: reopened)) == generic)
        #expect(MeetingPreferences.interval(in: reopened) == 30)
    }

    @Test func switchingScopeNeverStartsAnUnnamedFolderAsGlobalSearch() {
        var choice = MeetingContextSelection(folder: "Renewals")
        #expect(choice.scope == .folder)
        choice.scope = .all
        #expect(choice.isValid && choice.folder.isEmpty)
        choice.scope = .folder
        #expect(choice.folder == "Renewals")
        choice.name = "  "
        #expect(!choice.isValid)
        choice.name = "  New client "
        #expect(choice.isValid && choice.folder == "New client")
    }
}
