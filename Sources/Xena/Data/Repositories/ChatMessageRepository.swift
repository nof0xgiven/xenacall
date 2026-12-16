import Foundation
import GRDB

public final class ChatMessageRepository: Sendable {
    private let database: XenaDatabase

    public init(database: XenaDatabase) {
        self.database = database
    }

    public func create(_ message: ChatMessageRecord) async throws {
        try await database.dbQueue.write { db in
            try message.insert(db)
        }
    }

    public func listForMeeting(meetingId: String) async throws -> [ChatMessageRecord] {
        try await database.dbQueue.read { db in
            try ChatMessageRecord
                .filter(Column("meetingId") == meetingId)
                .order(Column("createdAt").asc)
                .fetchAll(db)
        }
    }

    func passage(for source: SuggestionSource) async throws -> String? {
        try await database.dbQueue.read { db in
            let text: String
            switch source.origin {
            case .conversation(let id):
                guard let segment = try TranscriptSegmentRecord.fetchOne(db, key: id) else { return nil }
                text = segment.text
            case .document(let ids):
                let chunks = try DocumentChunkRecord.fetchAll(db, keys: ids).sorted { $0.chunkIndex < $1.chunkIndex }
                guard chunks.count == ids.count else { return nil }
                text = SuggestionSource.join(chunks)
            }
            return String(text.prefix(source.length))
        }
    }

    public func listGlobal() async throws -> [ChatMessageRecord] {
        try await database.dbQueue.read { db in
            try ChatMessageRecord
                .filter(Column("meetingId") == nil)
                .order(Column("createdAt").asc)
                .fetchAll(db)
        }
    }

    public func listForChat(chatId: String) async throws -> [ChatMessageRecord] {
        try await database.dbQueue.read { db in
            try ChatMessageRecord
                .filter(Column("chatId") == chatId)
                .order(Column("createdAt").asc)
                .fetchAll(db)
        }
    }

    public func deleteAllForChat(chatId: String) async throws {
        try await database.dbQueue.write { db in
            _ = try ChatMessageRecord
                .filter(Column("chatId") == chatId)
                .deleteAll(db)
        }
    }

    public func delete(id: String) async throws {
        try await database.dbQueue.write { db in
            _ = try ChatMessageRecord.deleteOne(db, key: id)
        }
    }
}

extension ChatMessageRepository: ChatMessageRepoForSuggestion {}
