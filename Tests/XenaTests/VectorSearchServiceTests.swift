import XCTest
import Foundation
import GRDB
@testable import Xena

final class VectorSearchServiceTests: XCTestCase {
    var tempDirectory: URL!
    var storageManager: StorageManager!
    var database: XenaDatabase!
    var service: VectorSearchService!

    override func setUp() async throws {
        try await super.setUp()
        tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("XenaVectorSearchTests-\(UUID().uuidString)")
        storageManager = StorageManager(baseDirectory: tempDirectory)
        database = try XenaDatabase(storageManager: storageManager)
        service = VectorSearchService(database: database)
    }

    override func tearDown() async throws {
        service = nil
        database = nil
        if let tempDirectory = tempDirectory {
            try? FileManager.default.removeItem(at: tempDirectory)
        }
        try await super.tearDown()
    }

    func testFolderRanksOnlyRelatedCallsAndDocumentsAndPreservesIndividualNotes() async throws {
        let meetings = MeetingRepository(database: database)
        let docs = DocumentRepository(database: database)
        let plans = MeetingPlanRepository(database: database)
        let prior = MeetingPlan(eventId: "kickoff", focus: "Confirm the delivery date")
        let next = MeetingPlan(eventId: "renewal", folder: "Northwind", focus: "Ask about pricing")
        try await plans.save(prior, related: [], documents: [])
        let date = Date()
        for (index, event) in ["other-account", "kickoff"].enumerated() {
            let id = UUID().uuidString
            try await meetings.create(MeetingRecord(id: id, title: event, startedAt: date, endedAt: date,
                mode: "meeting", status: "completed", createdAt: date, calendarEventId: event))
            try await meetings.addTranscriptSegment(TranscriptSegmentRecord(id: event, meetingId: id,
                text: "Review delivery dates", speaker: "You", startTime: 0, endTime: 3, createdAt: date))
            try await service.insert(id: event, embedding: .init(repeating: Float(index), count: 768))
        }
        try await docs.create(DocumentRecord(id: "terms", name: "Pricing", type: "txt", path: "terms.txt",
                                             status: "completed", pageCount: 1, createdAt: date))
        try await docs.addChunk(DocumentChunkRecord(id: "price", documentId: "terms", content: "Net 30",
                                                    chunkIndex: 0, pageNumber: 1, createdAt: date))
        try await service.insert(id: "price", embedding: .init(repeating: 2, count: 768))
        try await plans.save(next, related: [prior.eventId], documents: ["terms"])
        var quickStart = MeetingPlan(eventId: UUID().uuidString, folder: next.folder, focus: "Check the contract")
        try await plans.saveSelection(quickStart)
        quickStart.folder = ""
        try await plans.saveSelection(quickStart)
        let saved = try await plans.plans()
        XCTAssertEqual(saved[quickStart.eventId], quickStart)
        XCTAssertEqual(saved[next.eventId], next)
        XCTAssertEqual(saved[prior.eventId]?.focus, prior.focus)
        let query = [Float](repeating: 0, count: 768)
        let all = try await service.search(query: query, limit: 1)
        XCTAssertEqual(all.first?.id, "other-account")
        do {
            try await service.insert(id: "different-model", embedding: .init(repeating: 0, count: 384))
            XCTFail("Changing models must not erase the existing index")
        } catch VectorSearchError.invalidEmbeddingDimension(let expected, let got) {
            XCTAssertEqual(expected, query.count)
            XCTAssertEqual(got, 384)
        }
        let scoped = try await service.search(query: query, limit: 2, folder: next.folder)
        XCTAssertEqual(scoped.map(\.id), ["kickoff", "price"])
        let empty = try await service.search(query: query, limit: 2, folder: "New client")
        XCTAssertTrue(empty.isEmpty)
        try await plans.save(next, related: [], removed: [prior.eventId], documents: [])
        let detached = try await service.search(query: query, limit: 2, folder: next.folder)
        XCTAssertTrue(detached.isEmpty)
        let updated = try await plans.plans()
        XCTAssertEqual(updated[prior.eventId], prior)
    }

    func testDeletedSourcesCannotCrowdOutLiveDocuments() async throws {
        let meetings = MeetingRepository(database: database)
        let docs = DocumentRepository(database: database)
        let now = Date()
        let query: [Float] = [1, 0]
        try await meetings.create(MeetingRecord(id: "call", title: "Review", startedAt: now, endedAt: now,
            mode: "meeting", status: "completed", createdAt: now))
        for n in 0..<6 {
            let segment = TranscriptSegmentRecord(id: "turn-\(n)", meetingId: "call", text: "Review the marketing budget",
                speaker: "You", startTime: Double(n), endTime: Double(n + 1), createdAt: now)
            try await meetings.addTranscriptSegment(segment)
            try await service.insert(id: segment.id, embedding: query)
        }
        try await docs.create(DocumentRecord(id: "report", name: "Report", type: "md", path: "Report.md",
                                             status: "ready", pageCount: 1, createdAt: now))
        try await docs.addChunk(DocumentChunkRecord(id: "budget", documentId: "report", content: "Marketing budget",
                                                    chunkIndex: 0, pageNumber: 1, createdAt: now))
        try await service.insert(id: "budget", embedding: query)
        try await service.insert(id: "budget", embedding: [0, 1])
        try await meetings.delete(id: "call")
        let remaining = try await service.search(query: query, limit: 5)
        XCTAssertEqual(remaining.map(\.id), ["budget"])
        let count = try await service.count()
        XCTAssertEqual(count, 1)
        try await docs.delete(id: "report")
        let deleted = try await service.count()
        let matches = try await service.documentMatches(text: "marketing", limit: 5, folder: nil)
        XCTAssertEqual(deleted, 0)
        XCTAssertTrue(matches.isEmpty)
    }

    func testLivePromptFindsSplitTableWithoutEmbeddingsAndKeepsFolderScope() async throws {
        let docs = DocumentRepository(database: database)
        let plans = MeetingPlanRepository(database: database)
        let plan = MeetingPlan(eventId: "review", folder: "Campaign")
        let now = Date()
        let rows = ["| Month | Marketing spend |\n\n| --- | --- |", "| Jan | $200 |", "| Feb | $180 |", "| Mar | $170 |"]
        for (id, parts) in [("spend", rows), ("other", ["Marketing spend: unrelated account"])] {
            try await docs.create(DocumentRecord(id: id, name: "\(id).md", type: "md", path: "\(id).md",
                                                 status: "ready", pageCount: 1, createdAt: now))
            for (index, text) in parts.enumerated() {
                try await docs.addChunk(DocumentChunkRecord(id: "\(id)-\(index)", documentId: id, content: text,
                    chunkIndex: index, pageNumber: 1, createdAt: now))
            }
        }
        try await plans.save(plan, related: [], documents: ["spend"])
        let engine = SuggestionEngine(textGenerationEngine: TextGenerationEngine(), vectorSearchService: service,
            embeddingEngine: EmbeddingEngine(), meetingRepository: MeetingRepository(database: database),
            documentRepository: docs, chatMessageRepository: ChatMessageRepository(database: database))
        let speech = TranscriptSegmentRecord(id: "request", meetingId: plan.eventId,
            text: "It would be good to know the marketing spend over the last three months.",
            speaker: "You", startTime: 38, endTime: 43, createdAt: now)
        let prompt = try await engine.suggestionPrompt(transcript: [speech], focus: "", folder: plan.folder)
        XCTAssertTrue(prompt.contains("spend.md"))
        XCTAssertTrue(prompt.contains(rows.dropFirst().joined(separator: "\n")))
        XCTAssertFalse(prompt.contains("unrelated account"))
        let global = try await engine.suggestionPrompt(transcript: [speech], focus: "", folder: "")
        XCTAssertTrue(global.contains("unrelated account"))
        let empty = try await service.documentMatches(text: speech.text, limit: 1, folder: "No documents")
        XCTAssertTrue(empty.isEmpty)
    }

    func testInsertAndSearchReturnsClosestMatch() async throws {
        let id1 = "chunk-1"
        let embedding1 = [Float](repeating: 1.0, count: 768)

        let id2 = "chunk-2"
        let embedding2 = [Float](repeating: 0.5, count: 768)

        let id3 = "chunk-3"
        let embedding3 = [Float](repeating: 0.0, count: 768)

        try await service.insert(id: id1, embedding: embedding1)
        try await service.insert(id: id2, embedding: embedding2)
        try await service.insert(id: id3, embedding: embedding3)

        let queryEmbedding = [Float](repeating: 0.9, count: 768)
        let results = try await service.search(query: queryEmbedding, limit: 3)

        XCTAssertEqual(results.count, 3)
        XCTAssertEqual(results[0].id, id1, "ID with embedding closest to query should be first")
        XCTAssertLessThan(results[0].distance, results[1].distance, "Results should be ordered by distance ascending")
        XCTAssertLessThan(results[1].distance, results[2].distance)
    }

    func testCosineSimilarityRankingCorrect() async throws {
        let id1 = "chunk-1"
        var embedding1 = [Float](repeating: 0.0, count: 768)
        embedding1[0] = 1.0

        let id2 = "chunk-2"
        var embedding2 = [Float](repeating: 0.0, count: 768)
        embedding2[1] = 1.0

        try await service.insert(id: id1, embedding: embedding1)
        try await service.insert(id: id2, embedding: embedding2)

        var queryEmbedding = [Float](repeating: 0.0, count: 768)
        queryEmbedding[0] = 1.0

        let results = try await service.search(query: queryEmbedding, limit: 2)

        XCTAssertEqual(results.count, 2)
        XCTAssertEqual(results[0].id, id1, "Should return exact match first")
        XCTAssertEqual(results[0].distance, 0.0, accuracy: 0.001, "Distance for identical vectors should be 0")
    }

    func testDeleteRemovesVectorFromResults() async throws {
        let id1 = "chunk-1"
        let embedding1 = [Float](repeating: 1.0, count: 768)

        let id2 = "chunk-2"
        let embedding2 = [Float](repeating: 0.5, count: 768)

        try await service.insert(id: id1, embedding: embedding1)
        try await service.insert(id: id2, embedding: embedding2)

        var count = try await service.count()
        XCTAssertEqual(count, 2)

        let queryEmbedding = [Float](repeating: 1.0, count: 768)
        var results = try await service.search(query: queryEmbedding, limit: 10)
        XCTAssertEqual(results.count, 2)

        try await service.delete(id: id1)

        count = try await service.count()
        XCTAssertEqual(count, 1)

        results = try await service.search(query: queryEmbedding, limit: 10)
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].id, id2)
    }

    func testCountReturnsCorrectNumber() async throws {
        var count = try await service.count()
        XCTAssertEqual(count, 0)

        let id1 = "chunk-1"
        let embedding1 = [Float](repeating: 1.0, count: 768)
        try await service.insert(id: id1, embedding: embedding1)

        count = try await service.count()
        XCTAssertEqual(count, 1)

        let id2 = "chunk-2"
        let embedding2 = [Float](repeating: 0.5, count: 768)
        try await service.insert(id: id2, embedding: embedding2)

        count = try await service.count()
        XCTAssertEqual(count, 2)

        try await service.delete(id: id1)
        count = try await service.count()
        XCTAssertEqual(count, 1)
    }

    func testSearchWithLimitReturnsAtMostLimitResults() async throws {
        for i in 0..<10 {
            let id = "chunk-\(i)"
            let embedding = [Float](repeating: Float(i) / 10.0, count: 768)
            try await service.insert(id: id, embedding: embedding)
        }

        let queryEmbedding = [Float](repeating: 0.5, count: 768)

        let results3 = try await service.search(query: queryEmbedding, limit: 3)
        XCTAssertEqual(results3.count, 3)

        let results5 = try await service.search(query: queryEmbedding, limit: 5)
        XCTAssertEqual(results5.count, 5)

        let results100 = try await service.search(query: queryEmbedding, limit: 100)
        XCTAssertEqual(results100.count, 10, "Should not return more than available")
    }

    func testSearchOnEmptyDatabaseReturnsEmpty() async throws {
        let queryEmbedding = [Float](repeating: 0.5, count: 768)
        let results = try await service.search(query: queryEmbedding, limit: 10)
        XCTAssertEqual(results.count, 0)
    }

    func testInsert100RandomVectorsSearchReturnsClosestMatch() async throws {
        var targetEmbedding = [Float](repeating: 0.0, count: 768)
        targetEmbedding[0] = 1.0
        targetEmbedding[1] = 1.0

        let targetId = "target-vector"
        try await service.insert(id: targetId, embedding: targetEmbedding)

        for i in 0..<100 {
            let id = "random-\(i)"
            var embedding = [Float](repeating: 0.0, count: 768)
            for j in 0..<768 {
                embedding[j] = Float.random(in: -1.0...1.0)
            }
            try await service.insert(id: id, embedding: embedding)
        }

        let results = try await service.search(query: targetEmbedding, limit: 1)

        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(results[0].id, targetId, "Closest match should be the identical target vector")
        XCTAssertEqual(results[0].distance, 0.0, accuracy: 0.001, "Distance to identical vector should be 0")
    }
}
