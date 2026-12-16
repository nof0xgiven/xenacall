import Foundation
import Testing
@testable import Xena

struct LiveAnswerTests {
    // Unadjusted AAPL and MSFT closing prices, last trading days of Sep–Nov 2023.
    private let report = """
    | Month | AAPL close | MSFT close |
    | --- | ---: | ---: |
    | Sep | $171.21 | $315.75 |
    | Oct | $170.77 | — |
    | Nov | $189.95 | $378.91 |
    | Dec 1–14 | $198.11 | — |
    """
    private let date = Calendar.current.date(from: DateComponents(year: 2023, month: 12, day: 15))!

    private func answer(_ question: String, in text: String) -> TableAnswer? {
        let source = SuggestionSource(origin: .document(["report"]), title: "Monthly prices", length: text.count)
        return TableAnswer.find(in: [SuggestionPassage(source: source, text: text)], question: question, date: date)
    }

    @Test func questionsTriggerBeforeTheNextReviewWithoutRepeating() {
        var detector = InformationRequest()
        func review(_ text: String, at time: TimeInterval) -> Bool { detector.shouldReview(text, at: time) }
        #expect(!review("Okay, this is a test.", at: 1))
        #expect(review("What were those marketing numbers?", at: 2))
        #expect(!review("What were those marketing numbers", at: 4))
        #expect(review("How does that compare with September?", at: 6))
        #expect(review("I can’t remember what we agreed last time.", at: 9))
        #expect(review("It would be good to know what we've spent on marketing.", at: 12))
    }

    @Test func sourceLinkedAverageSurvivesReopeningWithoutCopyingThePassage() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = StorageManager(baseDirectory: root)
        let database = try XenaDatabase(storageManager: storage)
        let documents = DocumentRepository(database: database)
        let meetings = MeetingRepository(database: database)
        let plan = MeetingPlan(eventId: "review", folder: "Campaign")
        let meeting = MeetingRecord(id: "call", title: "Review", startedAt: date, endedAt: nil,
                                    mode: "meeting", status: "active", createdAt: date, calendarEventId: plan.eventId)
        try await meetings.create(meeting)
        let question = "What was the average monthly AAPL close over the last three months?"
        try await meetings.addTranscriptSegment(TranscriptSegmentRecord(id: "request", meetingId: meeting.id,
            text: question, speaker: "You", startTime: 0, endTime: 5, createdAt: date))
        for id in ["paid", "other"] {
            try await documents.create(DocumentRecord(id: id, name: "\(id).md", type: "md", path: "\(id).md",
                status: "ready", pageCount: 1, createdAt: date))
            for (index, line) in report.split(separator: "\n").enumerated() {
                try await documents.addChunk(DocumentChunkRecord(id: "\(id)-\(index)", documentId: id,
                    content: String(line), chunkIndex: index, pageNumber: 1, createdAt: date))
            }
        }
        try await MeetingPlanRepository(database: database).save(plan, related: [], documents: ["paid"])
        let engine = SuggestionEngine(textGenerationEngine: TextGenerationEngine(),
            vectorSearchService: VectorSearchService(database: database), embeddingEngine: EmbeddingEngine(),
            meetingRepository: meetings, documentRepository: documents,
            chatMessageRepository: ChatMessageRepository(database: database))
        let storedPlan = try await meetings.plan(for: meeting)
        let result = try await engine.generateRecord(meetingId: meeting.id, plan: storedPlan)
        let message = try #require(result)
        #expect(message.content.contains("$177.31"))
        #expect(!message.content.contains("198.11"))
        let repo = ChatMessageRepository(database: try XenaDatabase(storageManager: storage))
        let saved = try await repo.listForMeeting(meetingId: meeting.id)
        #expect(saved.first?.id == message.id)
        #expect(saved.first?.sources?.count == 1)
        let source = try #require(saved.first?.sources?.first)
        #expect(source.title == "paid.md")
        #expect(source.calculation?.contains("÷ 3") == true)
        let passage = try await repo.passage(for: source)
        #expect(passage == report)
        let matches = SuggestionSource.matchingFigures(in: report, answer: message.content)
        #expect(matches.map { String(report[$0]) } == ["$171.21", "$170.77", "$189.95"])
        try await documents.delete(id: "paid")
        let missing = try await repo.passage(for: source)
        #expect(missing == nil)
    }

    @Test func comparisonsKeepUnitsAndRejectMissingOrConflictingData() throws {
        let change = try #require(answer("How did AAPL close change from September to November?", in: report))
        #expect(change.answer.contains("10.95%"))
        #expect(change.answer.contains("$18.74"))
        let monthly = try #require(answer("What was month over month AAPL close growth?", in: report))
        #expect(monthly.answer.contains("11.23%"))
        let total = try #require(answer("What was our sum of AAPL close over the past three months?", in: report))
        #expect(total.answer.contains("$531.93"))
        let question = "What was average AAPL close over the past three months?"
        #expect(answer(question, in: report.replacingOccurrences(of: "$170.77", with: "€170.77")) == nil)
        #expect(answer(question, in: report.replacingOccurrences(of: "Oct", with: "Nov")) == nil)
        #expect(answer(question, in: report + "\n\n" + report) == nil)
        #expect(answer("What was the average MSFT close over the last three months?", in: report) == nil)
        #expect(answer("What was the December AAPL close?", in: report) == nil)
    }

    @Test func inclusiveRangesRequireAllInterveningPeriods() {
        let request = "What was the average AAPL close from September through November?"
        #expect(answer(request, in: report)?.answer.contains("$177.31") == true)
        #expect(answer(request, in: report.replacingOccurrences(of: "Oct", with: "Oct 1–14")) == nil)
        #expect(answer("What was the average MSFT close from September to November?", in: report) == nil)
    }

    @Test func financialRatiosRequireTheCorrectDenominator() throws {
        // Apple FY 2022–24 net sales in millions, 2024 Form 10-K.
        let data = """
        | Year | Annual revenue |
        | 2022 | $394,328 |
        | 2023 | $383,285 |
        | 2024 | $391,035 |
        """
        #expect(answer("What was the year-over-year annual revenue growth in 2024?", in: data)?.answer.contains("2.02%") == true)
        #expect(answer("What was the year-over-year annual revenue growth in 2023?", in: data)?.answer.contains("-2.8%") == true)
        #expect(answer("What was 2024 net revenue retention?", in: data) == nil)
        #expect(answer("What was the 2024 valuation multiple?", in: data) == nil)
        let zero = "| Year | Acquisition spend | New customers |\n| 2024 | $0 | 0 |"
        #expect(answer("What was CAC in 2024?", in: zero) == nil)
        let variance = "| Month | Actual earnings | Forecast earnings |\n| Nov | $1.46 | $1.39 |"
        #expect(answer("Compare actual vs forecast earnings in November", in: variance)?.answer.contains("$0.07") == true)
    }
}
