import Foundation
import GRDB

enum MeetingScope: String, CaseIterable {
    case all = "All context"
    case folder = "Specific folder"

    var icon: String { self == .all ? "square.stack.3d.up" : "folder" }
}

struct MeetingContextSelection: Equatable {
    var scope: MeetingScope
    var name: String
    var creating = false

    init(folder: String = "") {
        name = folder
        scope = folder.isEmpty ? .all : .folder
    }

    var folder: String { scope == .all ? "" : name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var isValid: Bool { scope == .all || !folder.isEmpty }
}

struct MeetingPreparation: Equatable {
    var event: UnifiedCalendarEvent?
    var selection: MeetingContextSelection?
}

struct MeetingPlan: Codable, FetchableRecord, PersistableRecord, Sendable, Equatable {
    static let databaseTableName = "meeting_plans"
    let eventId: String
    var folder: String = ""
    var focus: String = ""

    var contextLabel: String { folder.isEmpty ? MeetingScope.all.rawValue : folder }

    static func folders(plans: [String: MeetingPlan], documents: [String: Set<String>]) -> [String] {
        Set(plans.values.map(\.folder)).union(documents.keys).filter { !$0.isEmpty }.sorted()
    }
}

extension MeetingRecord {
    var planKey: String { calendarEventId ?? id }
}

extension UnifiedCalendarEvent {
    var planKey: String { googleEventId ?? id }
}

struct MeetingPlanRepository: Sendable {
    let database: XenaDatabase

    func plans() async throws -> [String: MeetingPlan] {
        try await database.dbQueue.read { db in
            Dictionary(uniqueKeysWithValues: try MeetingPlan.fetchAll(db).map { ($0.eventId, $0) })
        }
    }

    func folderDocuments() async throws -> [String: Set<String>] {
        try await database.dbQueue.read { db in
            var folders: [String: Set<String>] = [:]
            for row in try Row.fetchAll(db, sql: "SELECT folder, documentId FROM folder_documents") {
                folders[row["folder"], default: []].insert(row["documentId"])
            }
            return folders
        }
    }

    // A quick start changes only this meeting, never the folder’s documents or other calls.
    func saveSelection(_ plan: MeetingPlan) async throws {
        try await database.dbQueue.write { db in try plan.save(db) }
    }

    func save(_ plan: MeetingPlan, related: Set<String>, removed: Set<String> = [], documents: Set<String>) async throws {
        try await database.dbQueue.write { db in
            try plan.save(db)
            guard !plan.folder.isEmpty else { return }
            for key in removed where key != plan.eventId {
                try db.execute(sql: "UPDATE meeting_plans SET folder = '' WHERE eventId = ? AND folder = ?",
                               arguments: [key, plan.folder])
            }
            for key in related where key != plan.eventId {
                try db.execute(sql: """
                    INSERT INTO meeting_plans(eventId, folder, focus) VALUES (?, ?, '')
                    ON CONFLICT(eventId) DO UPDATE SET folder = excluded.folder
                    """, arguments: [key, plan.folder])
            }
            try db.execute(sql: "DELETE FROM folder_documents WHERE folder = ?", arguments: [plan.folder])
            for id in documents {
                try db.execute(sql: "INSERT INTO folder_documents(folder, documentId) VALUES (?, ?)",
                               arguments: [plan.folder, id])
            }
        }
    }
}
