import Foundation
import GRDB
import os

private let vsLogger = Logger(subsystem: "ai.xena.app", category: "VectorSearchService")

public struct VectorSearchResult: Sendable {
    public let id: String
    public let distance: Float

    public init(id: String, distance: Float) {
        self.id = id
        self.distance = distance
    }
}

public final class VectorSearchService: Sendable {
    private let database: XenaDatabase
    private let _embeddingDimension: Int

    public var embeddingDimension: Int { _embeddingDimension }

    /// Initialize with explicit dimension. Use 0 to skip dimension validation (auto-detect on first insert).
    public init(database: XenaDatabase, embeddingDimension: Int = 0) {
        self.database = database
        self._embeddingDimension = embeddingDimension
        vsLogger.info("VectorSearchService initialized with dimension=\(embeddingDimension, privacy: .public)")
    }

    private static func isEmpty(_ db: Database) throws -> Bool {
        try Int.fetchOne(db, sql: "SELECT 1 FROM embedding_id_mapping LIMIT 1") == nil
    }

    private static func prepareIndex(in db: Database, dimension: Int) throws {
        guard let current = try Int.fetchOne(db, sql: "SELECT dimension FROM embedding_metadata LIMIT 1"),
              current != dimension else { return }
        // Never discard an existing index when a different provider is selected.
        guard try isEmpty(db) else {
            throw VectorSearchError.invalidEmbeddingDimension(expected: current, got: dimension)
        }
        try db.execute(sql: "DROP TABLE embeddings")
        try db.execute(sql: "CREATE VIRTUAL TABLE embeddings USING vec0(embedding FLOAT[\(dimension)])")
        try db.execute(sql: "UPDATE embedding_metadata SET dimension = ?", arguments: [dimension])
    }

    public func insert(id: String, embedding: [Float]) async throws {
        if _embeddingDimension > 0 {
            guard embedding.count == _embeddingDimension else {
                throw VectorSearchError.invalidEmbeddingDimension(expected: _embeddingDimension, got: embedding.count)
            }
        }

        guard !embedding.isEmpty else { throw VectorSearchError.invalidEmbeddingDimension(expected: _embeddingDimension, got: 0) }
        let blob = embedding.withUnsafeBytes { Data($0) }

        try await database.dbQueue.write { db in
            try Self.prepareIndex(in: db, dimension: embedding.count)
            try Self.delete(id: id, in: db)
            try db.execute(
                sql: "INSERT INTO embeddings(embedding) VALUES (?)",
                arguments: [blob]
            )
            let rowId = db.lastInsertedRowID
            try db.execute(
                sql: "INSERT INTO embedding_id_mapping(rowid, chunk_id) VALUES (?, ?)",
                arguments: [rowId, id]
            )
        }
    }

    private static let folderChunks = """
        WITH related AS (
            SELECT m.id FROM meetings m JOIN meeting_plans p
            ON p.eventId = COALESCE(m.calendarEventId, m.id)
            WHERE p.folder = ? AND m.status = 'completed'
        )
        SELECT id FROM transcript_segments WHERE meetingId IN related
        UNION ALL
        SELECT id FROM document_chunks WHERE documentId IN (
            SELECT documentId FROM folder_documents WHERE folder = ?
            UNION ALL SELECT id FROM documents WHERE meetingId IN related
        )
        """

    public func documentMatches(text: String, limit: Int, folder: String?) async throws -> [String] {
        try await database.dbQueue.read { db in
            let tokens = try db.makeTokenizer(.unicode61()).tokenize(query: text)
            var seen = Set<String>()
            let terms = tokens.map(\.token).filter { $0.count > 2 && seen.insert($0).inserted }
            guard !terms.isEmpty else { return [] }
            let pattern = terms.map { "\"\($0)\"" }.joined(separator: " OR ")
            var sql = """
                SELECT c.id FROM document_search JOIN document_chunks c ON c.rowid = document_search.rowid
                JOIN documents d ON d.id = c.documentId
                WHERE document_search MATCH ? AND d.status = 'ready'
                """
            var arguments: StatementArguments = [pattern]
            if let folder {
                sql += " AND c.id IN (\(Self.folderChunks))"
                arguments += [folder, folder]
            }
            sql += " ORDER BY rank LIMIT ?"
            arguments += [limit]
            return try String.fetchAll(db, sql: sql, arguments: arguments)
        }
    }

    public func search(query: [Float], limit: Int) async throws -> [VectorSearchResult] {
        try await search(query: query, limit: limit, folder: nil)
    }

    public func search(query: [Float], limit: Int, folder: String?) async throws -> [VectorSearchResult] {
        if _embeddingDimension > 0 {
            guard query.count == _embeddingDimension else {
                throw VectorSearchError.invalidEmbeddingDimension(expected: _embeddingDimension, got: query.count)
            }
        }

        let queryBlob = query.withUnsafeBytes { Data($0) }

        return try await database.dbQueue.read { db -> [VectorSearchResult] in
            guard try !Self.isEmpty(db) else { return [] }
            var sql = "SELECT rowid, distance FROM embeddings WHERE embedding MATCH ?"
            var arguments: StatementArguments = [queryBlob]
            if let folder {
                // Restrict candidates before ranking so unrelated hits cannot displace folder results.
                sql += """
                     AND rowid IN (
                        SELECT rowid FROM embedding_id_mapping WHERE chunk_id IN (\(Self.folderChunks))
                    )
                    """
                arguments += [folder, folder]
            }
            sql += " ORDER BY distance LIMIT ?"
            arguments += [limit]
            let rows = try Row.fetchAll(db, sql: sql, arguments: arguments)

            var searchResults: [VectorSearchResult] = []
            for row in rows {
                let rowId: Int64 = row["rowid"]
                let distance: Float = row["distance"]

                if let chunkId = try String.fetchOne(
                    db,
                    sql: "SELECT chunk_id FROM embedding_id_mapping WHERE rowid = ?",
                    arguments: [rowId]
                ) {
                    searchResults.append(VectorSearchResult(id: chunkId, distance: distance))
                }
            }
            return searchResults
        }
    }

    public func delete(id: String) async throws {
        try await database.dbQueue.write { db in try Self.delete(id: id, in: db) }
    }

    private static func delete(id: String, in db: Database) throws {
        guard let rowId = try Int64.fetchOne(db, sql: "SELECT rowid FROM embedding_id_mapping WHERE chunk_id = ?",
                                             arguments: [id]) else { return }
        try db.execute(sql: "DELETE FROM embeddings WHERE rowid = ?", arguments: [rowId])
        try db.execute(sql: "DELETE FROM embedding_id_mapping WHERE rowid = ?", arguments: [rowId])
    }

    public func count() async throws -> Int {
        try await database.dbQueue.read { db in
            try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM embeddings") ?? 0
        }
    }
}

public enum VectorSearchError: Error, LocalizedError {
    case invalidEmbeddingDimension(expected: Int, got: Int)

    public var errorDescription: String? {
        switch self {
        case .invalidEmbeddingDimension(let expected, let got):
            return "Invalid embedding dimension: expected \(expected), got \(got)"
        }
    }
}
