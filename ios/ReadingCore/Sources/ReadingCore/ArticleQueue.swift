import Foundation
import GRDB

public enum ArticleSaveDestination: String, CaseIterable, Codable, Sendable {
    case queueTop = "Top of Queue"
    case queueBottom = "Bottom of Queue"
    case archive = "Archive"
}

public struct SharedArticleLink: Codable, Sendable {
    public let url: String
    public let destination: ArticleSaveDestination
    public let tags: [String]

    public init(url: String, destination: ArticleSaveDestination, tags: [String]) {
        self.url = url
        self.destination = destination
        self.tags = tags
    }
}

public enum ArticleTagError: LocalizedError {
    case limitsExceeded

    public var errorDescription: String? {
        "Use up to 20 tags, with at most 50 characters each."
    }
}

public enum ArticleQueue {
    public static func inReadingOrder(_ articles: [Article]) -> [Article] {
        articles.sorted { first, second in
            let left = first.queuePosition ?? 0
            let right = second.queuePosition ?? 0
            if left != right { return left < right }
            if first.createdAt != second.createdAt { return first.createdAt > second.createdAt }
            return first.id < second.id
        }
    }

    public static func normalizedTags(_ tags: [String]) throws -> [String] {
        var seen = Set<String>()
        let names = tags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
        guard names.count <= 20, names.allSatisfy({ $0.count <= 50 }) else {
            throw ArticleTagError.limitsExceeded
        }
        return names
    }

    public static func showsContinueReading(at progress: Double?) -> Bool {
        guard let progress else { return false }
        return progress >= 0.02 && progress < 1
    }
}

extension Library {
    func nextQueuePosition(atTop: Bool, in db: Database) throws -> Int64 {
        let query = atTop
            ? "SELECT MIN(queuePosition) FROM article"
            : "SELECT MAX(queuePosition) FROM article"
        let edge = try Int64.fetchOne(db, sql: query) ?? 0
        return atTop ? min(edge, 0) - 1 : max(edge, 0) + 1
    }

    public func moveInQueue(id: String, toTop: Bool) throws {
        try database.write { db in
            guard let article = try Article.fetchOne(db, key: id), !article.isArchived,
                  try !isDeleted(id: id, in: db) else { return }
            let position = try nextQueuePosition(atTop: toTop, in: db)
            try db.execute(sql: "UPDATE article SET queuePosition = ? WHERE id = ?", arguments: [position, id])
        }
    }

    public func setArchived(id: String, archived: Bool, keepQueuePosition: Bool = false) throws {
        try database.write { db in
            guard var article = try Article.fetchOne(db, key: id), article.isArchived != archived,
                  try !isDeleted(id: id, in: db) else { return }
            article.isArchived = archived
            if !archived && !keepQueuePosition {
                article.queuePosition = try nextQueuePosition(atTop: false, in: db)
            }
            try db.execute(
                sql: "UPDATE article SET isArchived = ?, queuePosition = ? WHERE id = ?",
                arguments: [archived, article.queuePosition, id]
            )
            if syncEnabled {
                try enqueuePatch(id: id, patch: NativeLibraryPatch(isArchived: archived), in: db)
            }
        }
    }

    public func toggleArchived(id: String) throws {
        guard let article = try database.read({ try Article.fetchOne($0, key: id) }) else { return }
        try setArchived(id: id, archived: !article.isArchived)
    }

    public func setTags(id: String, tags: [String]) throws {
        let names = try ArticleQueue.normalizedTags(tags)
        try database.write { db in
            guard var article = try Article.fetchOne(db, key: id), try !isDeleted(id: id, in: db) else { return }
            article.tags = names
            try article.update(db, columns: [Column("tags")])
        }
    }

    public func readingProgressByArticle() throws -> [String: Double] {
        try database.read {
            let positions = try ReadingPosition.fetchAll($0, sql: "SELECT * FROM reading_position")
            return Dictionary(uniqueKeysWithValues: positions.map { ($0.articleId, $0.progress) })
        }
    }
}
