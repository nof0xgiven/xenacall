import Foundation
import Testing
@testable import Xena

struct MeetingDetectionTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private func event(_ id: String, notes: String? = "Join https://us02web.zoom.us/j/123456789") -> UnifiedCalendarEvent {
        LocalCalendarEvent(identifier: id, title: "Project sync", startDate: start,
                           endDate: start.addingTimeInterval(1800), location: nil, notes: notes,
                           calendarTitle: "Work", isAllDay: false, url: nil, organizer: nil).unified
    }

    @Test func calendarAndCallProduceOnePrompt() {
        var detector = MeetingDetection()
        let meeting = event("sync")
        func tick(_ offset: Double, _ client: String? = nil) -> MeetingDetection.Prompt? {
            detector.evaluate(events: [meeting], client: client, now: start.addingTimeInterval(offset),
                              lead: 60, videoOnly: true, busy: false)
        }
        #expect(tick(-61) == nil)
        #expect(tick(-60)?.event?.id == meeting.id)
        #expect(tick(-30) == nil)
        #expect(tick(0, "Zoom") == nil)
        #expect(tick(3, "Zoom") == nil)
    }

    @Test func expiredReminderAllowsOneLiveInvitationWhenJoining() throws {
        var detector = MeetingDetection()
        let meeting = event("sync")
        func tick(_ offset: Double, _ client: String?) -> MeetingDetection.Prompt? {
            detector.evaluate(events: [meeting], client: client, now: start.addingTimeInterval(offset),
                              lead: 60, videoOnly: true, busy: false)
        }
        let early = try #require(tick(-60, nil))
        detector.expire(early)
        #expect(tick(-10, nil) == nil)
        #expect(tick(0, "Zoom") == nil)
        let live = try #require(tick(3, "Zoom"))
        #expect(live.event == meeting && live.client == "Zoom")
        #expect(tick(6, "Zoom") == nil)
    }

    @Test func browserNeedsDuplexAudioAndCallsSurviveBriefDisconnects() {
        let browser = "com.google.Chrome.helper"
        #expect(CallActivity.client(bundleID: browser, hasOutput: false) == nil)
        #expect(CallActivity.client(bundleID: browser, hasOutput: true) == "Browser")
        #expect(CallActivity.client(bundleID: "ai.xena.app", hasOutput: true) == nil)
        var detector = MeetingDetection()
        func tick(_ offset: Double, _ client: String?) -> MeetingDetection.Prompt? {
            detector.evaluate(events: [], client: client, now: start.addingTimeInterval(offset),
                              lead: 60, videoOnly: true, busy: false)
        }
        #expect(tick(0, "Zoom") == nil)
        #expect(tick(3, "Zoom")?.client == "Zoom")
        #expect(tick(6, nil) == nil)
        #expect(tick(9, "Zoom") == nil)
        #expect(tick(12, "Zoom") == nil)
        #expect(tick(36, nil) == nil)
        #expect(tick(39, "Teams") == nil)
        #expect(tick(42, "Teams")?.client == "Teams")
    }

    @Test func overlappingCallsNeverGuessAFolder() throws {
        let meetings = [event("a"), event("b")]
        var detector = MeetingDetection()
        func tick(_ offset: Double) -> MeetingDetection.Prompt? {
            detector.evaluate(events: meetings, client: "Zoom", now: start.addingTimeInterval(offset),
                              lead: 60, videoOnly: true, busy: false)
        }
        #expect(tick(600) == nil)
        let prompt = try #require(tick(603))
        #expect(prompt.event == nil)
    }

    @Test func busyAndNonVideoMeetingsDoNotInterrupt() {
        var detector = MeetingDetection()
        let meetings = [event("work"), event("personal", notes: "https://zoom.us.example.org/j/123")]
        #expect(meetings.last?.meetingLink == nil)
        for busy in [true, false, false] {
            let prompt = detector.evaluate(events: meetings, client: "Teams", now: start, lead: 60,
                                           videoOnly: true, busy: busy)
            #expect(prompt == nil)
        }
    }
}
