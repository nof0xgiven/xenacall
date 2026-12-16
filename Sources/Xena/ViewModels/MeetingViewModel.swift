import Foundation
import SwiftUI

@MainActor
@Observable
public final class MeetingViewModel {
    private let sessionController: MeetingSessionController
    private let suggestionEngine: SuggestionEngine
    let chatMessageRepository: ChatMessageRepository
    let plan: MeetingPlan
    private let calendarEventId: String?
    private let meetingId: String
    private var suggestionTask: Task<Void, Never>?
    private var automaticTask: Task<Void, Never>?
    private var requestDetector = InformationRequest()
    private var questionTask: Task<Void, Never>?
    private var pendingQuestion = false
    private var lastReviewedSegment: String?
    var streamingText = ""
    var suggestionError: String?
    var islandEnabled = true
    var canDismiss: Bool { status == .idle || status == .completed }
    var canSuggest: Bool { status == .active && !transcriptSegments.isEmpty && !isGeneratingSuggestion }
    var formattedDuration: String {
        let seconds = Int(duration)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    public var title: String = "Meeting · " + Date().formatted(date: .abbreviated, time: .shortened)
    public var status: MeetingStatus = .idle
    public var transcriptSegments: [TranscriptSegmentRecord] = []
    public var suggestions: [ChatMessageRecord] = []
    public var duration: TimeInterval = 0
    public var errorMessage: String?
    public var isGeneratingSuggestion = false
    public var selectedLanguage: AppLanguage = {
        if let saved = UserDefaults.standard.string(forKey: "languagePreference"),
           let lang = AppLanguage(rawValue: saved) {
            return lang
        }
        return .auto
    }()

    private var closed = false
    private var eventTask: Task<Void, Never>?
    private var durationTimer: Timer?
    private var meetingStartTime: Date?

    init(sessionController: MeetingSessionController, suggestionEngine: SuggestionEngine,
         chatMessageRepository: ChatMessageRepository, plan: MeetingPlan, event: UnifiedCalendarEvent?) {
        self.sessionController = sessionController
        self.suggestionEngine = suggestionEngine
        self.chatMessageRepository = chatMessageRepository
        self.plan = plan
        calendarEventId = event?.planKey
        meetingId = event == nil ? plan.eventId : UUID().uuidString
        if let event { title = event.title }
        eventTask = Task { [weak self, events = sessionController.eventStream] in
            for await event in events { self?.handleEvent(event) }
        }
    }

    public func startMeeting() async {
        guard status == .idle, !closed else { return }
        status = .starting
        transcriptSegments.removeAll()
        suggestions.removeAll()
        lastReviewedSegment = nil
        suggestionError = nil
        duration = 0
        meetingStartTime = nil
        do {
            try await sessionController.start(title: title, calendarEventId: calendarEventId, meetingId: meetingId)
            if closed { try await sessionController.stop() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func stopMeeting() async {
        guard status == .active || status == .paused else { return }
        status = .stopping
        stopUpdates()
        do { try await sessionController.stop() }
        catch { errorMessage = error.localizedDescription }
    }

    public func pauseMeeting() async {
        stopUpdates()
        await sessionController.pause()
    }

    public func resumeMeeting() async {
        do { try await sessionController.resume() }
        catch { errorMessage = error.localizedDescription }
    }

    func close() async {
        closed = true
        if status == .active || status == .paused { await stopMeeting() }
        eventTask?.cancel()
        stopUpdates()
    }

    public func updateLanguage(_ language: AppLanguage) async {
        selectedLanguage = language
        UserDefaults.standard.set(language.rawValue, forKey: "languagePreference")
        await sessionController.setTranscriptionLanguage(language)
    }

    func refreshSuggestions() {
        guard canSuggest else { return }
        questionTask?.cancel()
        pendingQuestion = false
        isGeneratingSuggestion = true
        suggestionError = nil
        lastReviewedSegment = transcriptSegments.last?.id
        suggestionTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled {
                    streamingText = ""
                    isGeneratingSuggestion = false
                    if pendingQuestion { refreshSuggestions() }
                }
            }
            do {
                let message = try await suggestionEngine.generateRecord(
                    meetingId: meetingId, plan: plan, profile: MeetingPreferences.profile()
                ) { [weak self] token in
                    if !Task.isCancelled { self?.streamingText += token }
                }
                if let message, !Task.isCancelled { suggestions.append(message) }
            } catch {
                guard !Task.isCancelled else { return }
                if case SuggestionError.contextUnavailable = error {
                    suggestionError = "Context search unavailable. Check the embedding model and index."
                } else {
                    suggestionError = "Suggestions unavailable. Check your text model or provider."
                }
            }
        }
    }

    private func startUpdates() {
        meetingStartTime = Date().addingTimeInterval(-duration)
        startDurationTimer()
        let interval = suggestionEngine.autoTriggerInterval
        automaticTask = Task { [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(interval)) } catch { return }
                guard let self else { return }
                if lastReviewedSegment != transcriptSegments.last?.id { refreshSuggestions() }
            }
        }
    }

    private func checkForQuestion(_ segment: TranscriptSegment) {
        guard status == .active, MeetingPreferences.fastAnswers,
              requestDetector.shouldReview(segment.text, at: segment.endTime) else { return }
        questionTask?.cancel()
        questionTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard let self, status == .active, lastReviewedSegment != transcriptSegments.last?.id else { return }
            if isGeneratingSuggestion { pendingQuestion = true } else { refreshSuggestions() }
        }
    }

    private func stopUpdates() {
        questionTask?.cancel()
        pendingQuestion = false
        requestDetector = InformationRequest()
        durationTimer?.invalidate()
        durationTimer = nil
        automaticTask?.cancel()
        suggestionTask?.cancel()
        streamingText = ""
        isGeneratingSuggestion = false
    }

    private func handleEvent(_ event: MeetingEvent) {
        switch event {
        case .transcriptSegment(let segment):
            let record = TranscriptSegmentRecord(
                id: UUID().uuidString,
                meetingId: meetingId,
                text: segment.text,
                speaker: segment.speaker,
                startTime: segment.startTime,
                endTime: segment.endTime,
                createdAt: Date()
            )
            transcriptSegments.append(record)
            checkForQuestion(segment)

        case .suggestion(let suggestionText):
            suggestions.append(ChatMessageRecord(
                id: UUID().uuidString, role: "assistant", content: suggestionText,
                meetingId: meetingId, createdAt: Date()
            ))

        case .statusChange(let newStatus):
            status = newStatus
            if status == .active { startUpdates() } else { stopUpdates() }

        case .playbackProgress:
            break

        case .automation:
            break

        case .error(let error):
            if let errorWrapper = error as? MeetingEvent.ErrorWrapper {
                errorMessage = errorWrapper.underlyingError
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func startDurationTimer() {
        let startTime = meetingStartTime
        durationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self = self, let startTime = startTime else { return }
            Task { @MainActor in
                self.duration = Date().timeIntervalSince(startTime)
            }
        }
    }
}
