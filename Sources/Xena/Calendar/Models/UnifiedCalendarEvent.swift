import Foundation

enum CalendarEventSource: String, Sendable, Equatable {
    case google
    case eventKit
}

struct UnifiedCalendarEvent: Sendable, Equatable, Identifiable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date
    let location: String?
    let isAllDay: Bool
    let meetingLink: String?
    let attendees: [MeetingAttendee]
    let source: CalendarEventSource
    let googleEventId: String?
    let calendarId: String?

    static func == (lhs: UnifiedCalendarEvent, rhs: UnifiedCalendarEvent) -> Bool {
        lhs.id == rhs.id
    }
}

extension UnifiedCalendarEvent {
    static func videoLink(in fields: String?...) -> String? {
        let hosts = ["meet.google.com", "zoom.us", "zoom.com", "teams.microsoft.com", "teams.live.com", "webex.com", "facetime.apple.com"]
        for field in fields.compactMap({ $0 }) {
            for match in field.matches(of: #/https?://[^\s<>"]+/#) {
                let link = String(match.output)
                if let host = URL(string: link)?.host?.lowercased(), hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                    return link
                }
            }
        }
        return nil
    }
}

extension LocalCalendarEvent {
    var unified: UnifiedCalendarEvent {
        UnifiedCalendarEvent(id: "eventkit-\(identifier)", title: title, startDate: startDate, endDate: endDate,
                             location: location, isAllDay: isAllDay,
                             meetingLink: UnifiedCalendarEvent.videoLink(in: url?.absoluteString, location, notes),
                             attendees: [], source: .eventKit, googleEventId: nil, calendarId: nil)
    }
}
