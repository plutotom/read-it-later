import Foundation
import GRDB

public struct Article: Codable, FetchableRecord, PersistableRecord, Identifiable, Sendable {
    public static let databaseTableName = "article"
    public var id: String
    public var url: String
    public var title: String
    public var text: String
    public var note: String
    public var isRead: Bool
    public var isFavorite: Bool
    public var createdAt: Date
    public var error: String?
    public var downloadSuppressed: Bool = false
    public var isArchived: Bool = false
    public var queuePosition: Int64?
    public var tags: [String]?
    public var isDownloaded: Bool { !text.isEmpty }
    public var isTextArticle: Bool { url.hasPrefix("text://") }

    public var estimatedReadingMinutes: Int? {
        // Match the web app's reading pace.
        let wordsPerMinute = 200
        var wordCount = 0
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: [.byWords, .substringNotRequired]) { _, _, _, _ in
            wordCount += 1
        }
        guard wordCount > 0 else { return nil }
        return (wordCount + wordsPerMinute - 1) / wordsPerMinute
    }
}

public struct PendingArticleDeletion: Equatable, FetchableRecord, Decodable, Sendable {
    public let articleID: String
    public let articleTitle: String
    public let expiresAt: Date
}

public enum LibraryError: LocalizedError {
    case invalidURL, noContent, tooLarge, unsupported, invalidPastedText, pastedTextTooLarge, http(Int)
    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "Enter a public HTTP or HTTPS link without a username or password."
        case .noContent: return "No readable article text found. This page may require login or JavaScript. Your link is still saved."
        case .tooLarge: return "This page exceeds the 5 MB test-build limit. Your link is still saved."
        case .unsupported: return "Version 0.1 reads HTML articles only. Open this document in your browser."
        case .invalidPastedText: return "Enter article text without unsupported characters."
        case .pastedTextTooLarge: return "This article is too long to save. Shorten the title or split the text into separate articles."
        case .http(let code): return "The website returned HTTP \(code). Your link is still saved."
        }
    }
}

public enum ArticleURL {
    public static func parse(_ input: String) throws -> URL {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: trimmed),
              let scheme = parts.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil,
              host != "localhost", !host.hasSuffix(".local"),
              !host.contains(":"), !host.allSatisfy({ $0.isNumber || $0 == "." })
        else { throw LibraryError.invalidURL }
        parts.scheme = scheme
        parts.host = host
        parts.fragment = nil
        guard let url = parts.url, NativeLibraryWire.isPublicURL(url.absoluteString) else { throw LibraryError.invalidURL }
        return url
    }
}

/// Main-actor ownership keeps UI writes ordered. The extension only writes inbox files.
@MainActor public final class Library {
    let database: DatabaseQueue
    public internal(set) var syncEnabled = false
    public internal(set) var annotationSyncEnabled = false
    var syncEpoch: UInt64 = 0
    var activeSync: Task<Void, Error>?

    public init(path: String? = nil, syncEnabled: Bool = false) throws {
        if let path { database = try DatabaseQueue(path: path) }
        else { database = try DatabaseQueue() }
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "article") { t in
                t.column("id", .text).primaryKey()
                t.column("url", .text).notNull().unique()
                t.column("title", .text).notNull()
                t.column("text", .text).notNull()
                t.column("note", .text).notNull()
                t.column("isRead", .boolean).notNull()
                t.column("isFavorite", .boolean).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("error", .text)
            }
        }
        migrator.registerMigration("v2-highlights") { db in
            try db.create(table: "highlight") { t in
                t.column("id", .text).primaryKey()
                t.column("articleId", .text).notNull().references("article", onDelete: .cascade)
                t.column("text", .text).notNull()
                t.column("startOffset", .integer).notNull()
                t.column("endOffset", .integer).notNull()
                t.column("contextPrefix", .text).notNull()
                t.column("contextSuffix", .text).notNull()
                t.column("anchorContentHash", .text).notNull()
                t.column("color", .text).notNull()
                t.column("createdAt", .datetime).notNull()
                t.column("version", .integer).notNull()
                t.uniqueKey(["articleId", "anchorContentHash", "startOffset", "endOffset"])
            }
        }
        migrator.registerMigration("v3-download-storage") { db in
            try db.alter(table: "article") { t in
                t.add(column: "downloadSuppressed", .boolean).notNull().defaults(to: false)
            }
        }
        Self.registerNativeLibraryMigration(&migrator)
        Self.registerNativeAnnotationMigration(&migrator)
        Self.registerReadingPositionMigration(&migrator)
        migrator.registerMigration("article-images") { db in
            try db.create(table: "articleImage") { t in
                t.column("articleId", .text).notNull().indexed().references("article", onDelete: .cascade)
                t.column("offset", .integer).notNull()
                t.column("data", .blob).notNull()
            }
            // Sync and snapshot restores may also replace the text underneath the images.
            try db.execute(sql: """
                CREATE TRIGGER discardArticleImages AFTER UPDATE OF text ON article
                WHEN OLD.text != NEW.text
                BEGIN DELETE FROM articleImage WHERE articleId = OLD.id; END
                """)
        }
        migrator.registerMigration("reader-blocks") { db in
            try db.create(table: "readerBlocks") { t in
                t.column("articleId", .text).primaryKey().references("article", onDelete: .cascade)
                t.column("payload", .blob).notNull()
            }
            try db.execute(sql: """
                CREATE TRIGGER discardReaderBlocks AFTER UPDATE OF text ON article
                WHEN OLD.text != NEW.text
                BEGIN DELETE FROM readerBlocks WHERE articleId = OLD.id; END
                """)
        }
        migrator.registerMigration("v10-queue-organization") { db in
            try db.alter(table: "article") { table in
                table.add(column: "queuePosition", .integer)
                table.add(column: "tags", .text)
            }
        }
        migrator.registerMigration("v11-pending-article-deletions") { db in
            try db.create(table: "pending_article_deletion") { table in
                table.column("articleID", .text).primaryKey().references("article", onDelete: .cascade)
                table.column("expiresAt", .datetime).notNull()
            }
        }
        migrator.registerMigration("v12-staged-delete-server-identity") { db in
            try db.alter(table: "pending_article_deletion") { table in
                table.add(column: "requiresOriginalID", .boolean).notNull().defaults(to: false)
            }
            try db.alter(table: "native_pending") { table in
                table.add(column: "requiredServerID", .text)
            }
            // Old staged rows did not record when an alias was discovered. Preserve
            // a different server ID when we cannot verify it was known at the tap.
            try db.execute(sql: """
                UPDATE pending_article_deletion SET requiresOriginalID = 1
                WHERE NOT EXISTS (
                    SELECT 1 FROM native_mapping
                    WHERE localID = pending_article_deletion.articleID AND serverID = clientID COLLATE NOCASE
                )
                """)
        }
        try migrator.migrate(database)
        annotationSyncEnabled = try database.read { try Bool.fetchOne($0, sql: "SELECT annotationsEnabled FROM native_sync_state WHERE singleton = 1") ?? false }
        if syncEnabled { try enableSync() }
    }

    public func articles() throws -> [Article] {
        try database.read { try Article.fetchAll($0, sql: "SELECT article.* FROM article LEFT JOIN native_mapping ON native_mapping.localID = article.id LEFT JOIN pending_article_deletion ON pending_article_deletion.articleID = article.id WHERE COALESCE(native_mapping.deleted, 0) = 0 AND pending_article_deletion.articleID IS NULL ORDER BY createdAt DESC, article.id") }
    }

    public func backup(to path: String) throws {
        let destination = try DatabaseQueue(path: path)
        try database.backup(to: destination)
    }

    @discardableResult public func saveURL(_ input: String, destination: ArticleSaveDestination = .queueBottom, tags: [String] = []) throws -> Article {
        let url = try ArticleURL.parse(input)
        let tags = try ArticleQueue.normalizedTags(tags)
        return try database.write { db in
            if var existing = try Article.fetchOne(db, sql: "SELECT article.* FROM article LEFT JOIN native_mapping ON native_mapping.localID = article.id WHERE url = ? AND COALESCE(native_mapping.deleted, 0) = 0 ORDER BY createdAt, article.id LIMIT 1", arguments: [url.absoluteString]) {
                // Explicitly saving this link again cancels a staged deletion of the same article.
                try db.execute(sql: "DELETE FROM pending_article_deletion WHERE articleID = ?", arguments: [existing.id])
                if !tags.isEmpty {
                    existing.tags = try ArticleQueue.normalizedTags((existing.tags ?? []) + tags)
                    try existing.update(db, columns: [Column("tags")])
                }
                return existing
            }
            var article = Article(id: UUID().uuidString.lowercased(), url: url.absoluteString, title: url.host ?? "Saved article", text: "", note: "", isRead: false, isFavorite: false, createdAt: Date(), error: nil)
            article.tags = tags.isEmpty ? nil : tags
            return try insertArticle(article, destination: destination, in: db)
        }
    }

    @discardableResult public func saveText(title: String, text: String, destination: ArticleSaveDestination = .queueBottom) throws -> Article {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = text.trimmingCharacters(in: NativeLibraryWire.pastedTextWhitespace)
        guard !text.isEmpty, !text.contains("\0"), !title.contains("\0") else {
            throw LibraryError.invalidPastedText
        }
        let id = UUID().uuidString.lowercased()
        let firstLine = text.prefix { !$0.isNewline }
        let resolvedTitle = title.isEmpty ? String(firstLine.prefix(100)) : title
        let article = Article(id: id, url: NativeLibraryWire.pastedTextURL(id), title: resolvedTitle, text: text,
                              note: "", isRead: false, isFavorite: false, createdAt: Date(), error: nil)
        let mutation = NativeLibraryMutation(mutationId: id, kind: "create", articleId: id,
            url: article.url, title: article.title, text: text, isRead: false, isFavorite: false)
        guard try !exceedsSyncLimit(mutation) else { throw LibraryError.pastedTextTooLarge }
        return try database.write { try insertArticle(article, destination: destination, in: $0) }
    }

    private func insertArticle(_ newArticle: Article, destination: ArticleSaveDestination, in db: Database) throws -> Article {
        var article = newArticle
        article.isArchived = destination == .archive
        if !article.isArchived {
            article.queuePosition = try nextQueuePosition(atTop: destination == .queueTop, in: db)
        }
        try article.insert(db)
        if syncEnabled {
            try enqueueCreate(article, in: db)
            if article.isArchived { try enqueuePatch(id: article.id, patch: NativeLibraryPatch(isArchived: true), in: db) }
        }
        return article
    }

    /// Keep failed inbox files for recovery, but do not let one block other shared links.
    public func importInbox(
        at directory: URL,
        destination: ArticleSaveDestination = .queueBottom,
        onImported: ((Article) -> Void)? = nil
    ) throws {
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        var firstError: (any Error)?
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where file.pathExtension == "json" {
            do {
                let bytes = try Data(contentsOf: file)
                let decoder = JSONDecoder()
                let article: Article
                if let legacyURL = try? decoder.decode(String.self, from: bytes) {
                    article = try saveURL(legacyURL, destination: destination)
                } else {
                    let shared = try decoder.decode(SharedArticleLink.self, from: bytes)
                    article = try saveURL(shared.url, destination: shared.destination, tags: shared.tags)
                }
                try FileManager.default.removeItem(at: file) // Remove only after durable DB commit.
                onImported?(article)
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if let firstError { throw firstError }
    }

    public func images(articleId: String) throws -> [ArticleImage] {
        try database.read { db in
            try Row.fetchAll(db, sql: "SELECT offset, data FROM articleImage WHERE articleId = ? ORDER BY rowid", arguments: [articleId])
                .map { ArticleImage(offset: $0["offset"], data: $0["data"]) }
        }
    }

    public func blocks(articleId: String) throws -> [ReaderBlock] {
        try database.read { db in
            guard let data = try Data.fetchOne(db, sql: "SELECT payload FROM readerBlocks WHERE articleId = ?", arguments: [articleId]) else { return [] }
            return try JSONDecoder().decode([ReaderBlock].self, from: data)
        }
    }

    public func saveContent(id: String, title: String, text: String, images: [ArticleImage] = [], blocks: [ReaderBlock] = []) throws {
        try database.write { db in
            guard let old = try Article.fetchOne(db, key: id) else { return }
            if old.text != text { try retainText(old, in: db) }
            try db.execute(sql: "UPDATE article SET title = ?, text = ?, error = NULL, downloadSuppressed = 0 WHERE id = ?", arguments: [title, text, id])
            try db.execute(sql: "DELETE FROM readerBlocks WHERE articleId = ?", arguments: [id])
            if !blocks.isEmpty {
                let payload = try JSONEncoder().encode(blocks)
                try db.execute(sql: "INSERT INTO readerBlocks VALUES (?, ?)", arguments: [id, payload])
            }
            if !images.isEmpty {
                try db.execute(sql: "DELETE FROM articleImage WHERE articleId = ?", arguments: [id])
                for image in images {
                    try db.execute(sql: "INSERT INTO articleImage (articleId, offset, data) VALUES (?, ?, ?)",
                                   arguments: [id, image.offset, image.data])
                }
            }
            if syncEnabled, let article = try Article.fetchOne(db, key: id) { try enqueueCreate(article, in: db) }
        }
        // Report after committing, so an oversized download never rolls back the local article.
        try validateLocalSyncContent(id: id)
    }
    /// Removes only downloaded text. Links, metadata, notes, and highlight quotes survive.
    /// Suppression is durable so resuming the app does not immediately undo cleanup.
    public func removeDownloads() throws {
        try database.write { db in
            for article in try Article.fetchAll(db) { try retainText(article, in: db) }
            try db.execute(sql: "UPDATE article SET text = '', error = CASE WHEN COALESCE((SELECT contentUnavailable FROM native_mapping WHERE localID = article.id), 0) THEN ? ELSE NULL END, downloadSuppressed = 1 WHERE url NOT LIKE 'text://native/%'", arguments: [NativeLibraryError.contentUnavailable.errorDescription])
            for item in try pending(in: db) {
                if let error = try quarantineError(item.mutation) {
                    try db.execute(sql: "UPDATE article SET error = ? WHERE id = ?", arguments: [error.errorDescription, item.localID])
                }
            }
        }
        // Reclaim freed SQLite pages without deleting the library or its annotations.
        try? database.writeWithoutTransaction { try $0.execute(sql: "VACUUM") }
    }
    public func saveError(id: String, message: String) throws {
        try database.write { try $0.execute(sql: "UPDATE article SET error = ? WHERE id = ?", arguments: [message, id]) }
    }
    public func saveNote(id: String, text: String) throws {
        if annotationSyncEnabled { try Self.validateNoteContent(text) }
        try database.write { db in
            guard annotationSyncEnabled else {
                try db.execute(sql: "UPDATE article SET note = ? WHERE id = ?", arguments: [text, id])
                return
            }
            guard try Article.fetchOne(db, key: id) != nil, try !isDeleted(id: id, in: db) else { return }
            if let noteID = try String.fetchOne(db, sql: "SELECT annotationID FROM native_annotation_import WHERE kind = 'inline-note' AND legacyID = ?", arguments: [id]) {
                try updateNote(id: noteID, content: text, in: db)
            } else {
                let note = LibraryNote(id: UUID().uuidString.lowercased(), articleId: try annotationParentID(id, in: db), highlightId: nil, content: text, createdAt: Date(), updatedAt: Date())
                try note.insert(db)
                _ = try markAnnotationImport(kind: "inline-note", legacyID: id, annotationID: note.id, in: db)
                _ = try markAnnotationImport(kind: "note", legacyID: note.id, annotationID: note.id, in: db)
                try setAnnotationState(kind: "note", id: note.id, articleId: note.articleId, deleted: false, in: db)
                try enqueueNoteCreate(note, in: db)
            }
        }
    }
    public func toggleRead(id: String) throws {
        try database.write { db in
            try db.execute(sql: "UPDATE article SET isRead = NOT isRead WHERE id = ?", arguments: [id])
            if syncEnabled, let article = try Article.fetchOne(db, key: id) {
                try enqueuePatch(id: id, patch: NativeLibraryPatch(isRead: article.isRead), in: db)
            }
        }
    }
    public func toggleFavorite(id: String) throws {
        try database.write { db in
            try db.execute(sql: "UPDATE article SET isFavorite = NOT isFavorite WHERE id = ?", arguments: [id])
            if syncEnabled, let article = try Article.fetchOne(db, key: id) {
                try enqueuePatch(id: id, patch: NativeLibraryPatch(isFavorite: article.isFavorite), in: db)
            }
        }
    }
    public func stageDeletion(id: String, now: Date = .now) throws -> Bool {
        try database.write { db in
            guard try Article.fetchOne(db, key: id) != nil, try !isDeleted(id: id, in: db) else { return false }
            let serverID = try String.fetchOne(db, sql: "SELECT serverID FROM native_mapping WHERE localID = ?", arguments: [id])
            try db.execute(sql: """
                INSERT OR IGNORE INTO pending_article_deletion (articleID, expiresAt, requiresOriginalID)
                VALUES (?, ?, ?)
                """, arguments: [id, now.addingTimeInterval(7), serverID == nil])
            return db.changesCount > 0
        }
    }

    public func undoDeletion(id: String, now: Date = .now) throws -> Bool {
        try database.write { db in
            let alreadyDeleted = try isDeleted(id: id, in: db)
            try db.execute(sql: "DELETE FROM pending_article_deletion WHERE articleID = ? AND expiresAt > ?", arguments: [id, now])
            return db.changesCount > 0 && !alreadyDeleted
        }
    }

    public func pendingDeletions() throws -> [PendingArticleDeletion] {
        try database.read { db in
            try PendingArticleDeletion.fetchAll(db, sql: """
                SELECT pending.articleID, article.title AS articleTitle, pending.expiresAt
                FROM pending_article_deletion pending JOIN article ON article.id = pending.articleID
                ORDER BY pending.expiresAt, pending.rowid
                """)
        }
    }

    @discardableResult public func finalizeExpiredDeletions(now: Date = .now) throws -> Bool {
        try database.write { db in
            let expired = try Row.fetchAll(db, sql: """
                SELECT articleID, requiresOriginalID FROM pending_article_deletion WHERE expiresAt <= ?
                """, arguments: [now])
            for deletion in expired {
                try delete(id: deletion["articleID"], requiresOriginalID: deletion["requiresOriginalID"], in: db)
            }
            return !expired.isEmpty
        }
    }

    public func delete(id: String) throws {
        try database.write { db in try delete(id: id, in: db) }
    }

    private func delete(id: String, requiresOriginalID: Bool = false, in db: Database) throws {
        try db.execute(sql: "DELETE FROM pending_article_deletion WHERE articleID = ?", arguments: [id])
        guard try !isDeleted(id: id, in: db), let article = try Article.fetchOne(db, key: id) else { return }
        try retainText(article, in: db)
        try retainArticleAnnotations(id: id, in: db)
        if syncEnabled {
            try enqueueDelete(id: id, requiresOriginalID: requiresOriginalID, in: db)
        } else {
            try Article.deleteOne(db, key: id)
        }
    }
    public func exportJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let backup = try database.read { db in
            LibraryBackup(formatVersion: 4, articles: try Article.fetchAll(db), highlights: try Highlight.fetchAll(db),
                notes: try LibraryNote.fetchAll(db),
                annotationStates: try NativeAnnotationState.fetchAll(db, sql: "SELECT * FROM native_annotation_state ORDER BY kind, id, articleId"),
                permanentAnnotationDeletions: try NativeAnnotationPermanentDeletion.fetchAll(db, sql: "SELECT * FROM native_annotation_permanent ORDER BY kind, id"),
                annotationRecovery: try NativeAnnotationRecovery.fetchAll(db, sql: "SELECT * FROM native_annotation_recovery ORDER BY capturedAt, id"),
                annotationImports: try NativeAnnotationImport.fetchAll(db, sql: "SELECT * FROM native_annotation_import ORDER BY kind, legacyID"),
                canonicalTextSnapshots: try NativeLibraryTextSnapshot.fetchAll(db, sql: "SELECT * FROM native_canonical_text ORDER BY localID"), textSnapshots: try NativeLibraryTextSnapshot.fetchAll(db, sql: "SELECT * FROM native_text_snapshot ORDER BY localID, capturedAt, contentHash, source"))
        }
        return try encoder.encode(backup)
    }
}

extension Library {
    public func highlights(articleId: String) throws -> [Highlight] {
        try database.read { db in
            let parent = try annotationParentID(articleId, in: db)
            guard try !annotationSyncEnabled || (!isDeleted(id: articleId, in: db) && !isDeleted(id: parent, in: db)) else { return [] }
            return try Highlight.fetchAll(db, sql: "SELECT highlight.* FROM highlight LEFT JOIN native_annotation_state s ON s.kind = 'highlight' AND s.id = highlight.id AND s.articleId = highlight.articleId WHERE highlight.articleId = ? AND COALESCE(s.deleted, 0) = 0 AND COALESCE(s.present, 1) = 1 AND NOT EXISTS (SELECT 1 FROM native_annotation_permanent p WHERE p.kind = 'highlight' AND p.id = lower(highlight.id)) ORDER BY startOffset, createdAt, highlight.id", arguments: [parent])
        }
    }

    @discardableResult public func addHighlight(articleId: String, content: String, range: NSRange, color: HighlightColor = .yellow) throws -> Highlight {
        guard range.location != NSNotFound, range.location >= 0, range.length > 0,
              range.location <= content.utf16.count,
              range.length <= content.utf16.count - range.location,
              let selected = Range(range, in: content), !content[selected].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw HighlightError.invalidSelection }
        return try database.write { db in
            guard try !isDeleted(id: articleId, in: db), let article = try Article.fetchOne(db, key: articleId), article.text == content else { throw HighlightError.invalidSelection }
            let parent = try annotationParentID(articleId, in: db)
            let hash = Highlight.contentHash(content)
            if let existing = try Highlight.fetchOne(db, sql: "SELECT * FROM highlight WHERE articleId = ? AND anchorContentHash = ? AND startOffset = ? AND endOffset = ? AND NOT EXISTS (SELECT 1 FROM native_annotation_state s WHERE s.kind = 'highlight' AND s.id = highlight.id AND s.articleId = highlight.articleId AND (s.deleted = 1 OR s.present = 0)) AND NOT EXISTS (SELECT 1 FROM native_annotation_permanent p WHERE p.kind = 'highlight' AND p.id = lower(highlight.id))", arguments: [parent, hash, range.location, NSMaxRange(range)]) { return existing }
            var highlight = Highlight(id: UUID().uuidString.lowercased(), articleId: parent,
                text: String(content[selected]), startOffset: range.location, endOffset: NSMaxRange(range),
                contextPrefix: NativeAnnotationSourceAnchor.boundedContext(String(content[..<selected.lowerBound].suffix(32)), suffix: true),
                contextSuffix: NativeAnnotationSourceAnchor.boundedContext(String(content[selected.upperBound...].prefix(32)), suffix: false),
                anchorContentHash: hash, color: color, createdAt: Date(), version: 1)
            highlight.sourceAnchor = originalSource(highlight)
            if let canonical = try NativeLibraryTextSnapshot.fetchOne(db, sql: "SELECT * FROM native_canonical_text WHERE localID = ?", arguments: [articleId]),
               canonical.format == "paper-drive-text-v1", canonical.text == content, canonical.contentHash == hash {
                highlight.sourceAnchor?.space = "paper-drive-text-v1"
                highlight.canonicalAnchor = NativeAnnotationCanonicalAnchor(text: highlight.text, startOffset: highlight.startOffset, endOffset: highlight.endOffset, contentHash: hash)
                highlight.resolution = "anchored"
            } else { highlight.resolution = "unresolved" }
            highlight.updatedAt = highlight.createdAt
            guard highlight.sourceAnchor?.isValid == true else { throw HighlightError.invalidSelection }
            try highlight.insert(db)
            try setAnnotationState(kind: "highlight", id: highlight.id, articleId: parent, deleted: false, in: db)
            if annotationSyncEnabled {
                _ = try markAnnotationImport(kind: "highlight", legacyID: highlight.id, annotationID: highlight.id, in: db)
                try enqueueHighlightCreate(highlight, in: db)
            }
            return highlight
        }
    }

    public func setHighlightColor(id: String, color: HighlightColor) throws {
        try database.write { db in
            guard var highlight = try Highlight.fetchOne(db, key: id), try !annotationDeleted(kind: "highlight", id: id, articleId: highlight.articleId, in: db), try !isDeleted(id: highlight.articleId, in: db) else { return }
            try recoverAnnotation(highlight, kind: "highlight", id: id, articleId: highlight.articleId, reason: "local-edit", in: db)
            highlight.color = color; highlight.updatedAt = Date(); try highlight.update(db)
            if annotationSyncEnabled {
                try enqueueAnnotation(NativeLibraryMutation(mutationId: UUID().uuidString.lowercased(), kind: "highlight.update", articleId: highlight.articleId, patch: NativeLibraryPatch(color: color), highlightId: id), localID: highlight.articleId, in: db)
            }
        }
    }
    public func deleteHighlight(id: String) throws {
        try database.write { db in
            guard let highlight = try Highlight.fetchOne(db, key: id), try !annotationDeleted(kind: "highlight", id: id, articleId: highlight.articleId, in: db) else { return }
            try tombstoneAnnotation(kind: "highlight", id: id, articleId: highlight.articleId, reason: "local-delete", in: db)
            if annotationSyncEnabled, try !isDeleted(id: highlight.articleId, in: db) {
                try enqueueAnnotation(NativeLibraryMutation(mutationId: UUID().uuidString.lowercased(), kind: "highlight.delete", articleId: highlight.articleId, highlightId: id), localID: highlight.articleId, in: db)
            }
        }
    }
}
