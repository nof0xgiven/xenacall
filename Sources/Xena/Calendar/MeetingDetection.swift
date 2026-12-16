import Foundation

struct MeetingDetection {
    struct Prompt {
        let event: UnifiedCalendarEvent?
        let client: String?
    }

    private var prompted: Set<String> = []
    private var expiredReminders: Set<String> = []
    mutating func expire(_ prompt: Prompt) {
        if prompt.client == nil, let event = prompt.event { expiredReminders.insert(event.id) }
    }

    private var previousClient: String?
    private var handledCall = false
    private var lastActivity = Date.distantPast
    private static let reconnectGrace: TimeInterval = 20
    private static let lateReminderWindow: TimeInterval = 300

    mutating func evaluate(events: [UnifiedCalendarEvent], client: String?, now: Date,
                           lead: TimeInterval, videoOnly: Bool, busy: Bool) -> Prompt? {
        let relevant = events.filter {
            !$0.isAllDay && $0.endDate > now && $0.startDate.timeIntervalSince(now) <= lead &&
            (!videoOnly || $0.meetingLink != nil) &&
            !$0.attendees.contains(where: { $0.isSelf && $0.responseStatus == "declined" })
        }
        prompted.formIntersection(relevant.map(\.id))
        expiredReminders.formIntersection(prompted)
        let due = relevant.filter { $0.startDate.timeIntervalSince(now) >= -Self.lateReminderWindow }
        if now.timeIntervalSince(lastActivity) > Self.reconnectGrace { handledCall = false }
        let active = client != nil && previousClient == client
        previousClient = client
        if client != nil { lastActivity = now }
        if busy {
            if client != nil { handledCall = true }
            prompted.formUnion(due.map(\.id))
            expiredReminders.removeAll()
            return nil
        }
        if let event = due.first(where: { !prompted.contains($0.id) }) {
            prompted.insert(event.id)
            if client != nil { handledCall = true }
            return Prompt(event: event, client: nil)
        }
        guard active && !handledCall else { return nil }
        handledCall = true
        // Don't silently attach a call to one of several overlapping contexts.
        let match = relevant.count == 1 ? relevant.first : nil
        if let match, !prompted.insert(match.id).inserted, expiredReminders.remove(match.id) == nil { return nil }
        return Prompt(event: match, client: client)
    }
}
