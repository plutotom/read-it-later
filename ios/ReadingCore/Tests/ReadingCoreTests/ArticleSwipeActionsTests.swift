import XCTest
@testable import ReadingCore

final class ArticleSwipeActionsTests: XCTestCase {
    private func article(read: Bool = false, favorite: Bool = false, archived: Bool = false) -> Article {
        Article(
            id: "article", url: "https://example.com/story", title: "Story", text: "", note: "",
            isRead: read, isFavorite: favorite, createdAt: Date(timeIntervalSince1970: 0),
            error: nil, isArchived: archived
        )
    }

    func testFullSwipeUsesFavoriteAndArchive() {
        XCTAssertEqual(ArticleSwipeAction.leading(for: article()).map(\.kind), [.favorite])
        XCTAssertEqual(ArticleSwipeAction.trailing(for: article()).map(\.kind), [.archive, .delete])
        XCTAssertEqual(ArticleSwipeAction.favorite(for: article()).accessibilityLabel, "Favorite")
        XCTAssertEqual(ArticleSwipeAction.favorite(for: article(favorite: true)).accessibilityLabel, "Remove from Favorites")
        XCTAssertEqual(ArticleSwipeAction.archive(for: article()).accessibilityLabel, "Archive")
        XCTAssertEqual(ArticleSwipeAction.archive(for: article(archived: true)).accessibilityLabel, "Back to Queue")
        XCTAssertTrue(ArticleSwipeAction.delete.isDestructive)
    }

    func testFavoritesAndSearchIncludeArchivedArticlesRegardlessOfLegacyReadFlag() {
        let queued = article(read: true, favorite: true)
        let archived = article(favorite: true, archived: true)
        XCTAssertTrue(ArticleLibraryFilter.queue.includes(queued))
        XCTAssertFalse(ArticleLibraryFilter.queue.includes(archived))
        XCTAssertTrue(ArticleLibraryFilter.favorites.includes(queued))
        XCTAssertTrue(ArticleLibraryFilter.favorites.includes(archived))
        XCTAssertTrue(ArticleLibraryFilter.archive.includes(archived))
        XCTAssertTrue(ArticleLibraryFilter.search.includes(queued))
        XCTAssertTrue(ArticleLibraryFilter.search.includes(archived))
    }

    @MainActor func testPositionsAndTagsSurviveArchiveUndoAndRelaunch() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: path) }
        let library = try Library(path: path.path)
        let first = try library.saveURL("https://example.com/first")
        let second = try library.saveURL("https://example.com/second")
        let top = try library.saveURL("https://example.com/top", destination: .queueTop)
        let reference = try library.saveURL("https://example.com/reference", destination: .archive)
        func queue(_ library: Library) throws -> [String] {
            ArticleQueue.inReadingOrder(try library.articles().filter { !$0.isArchived }).map(\.id)
        }
        XCTAssertEqual(try queue(library), [top.id, first.id, second.id])
        XCTAssertTrue(reference.isArchived)
        XCTAssertEqual(try library.saveURL(first.url, destination: .queueTop).id, first.id)
        XCTAssertEqual(try queue(library), [top.id, first.id, second.id])

        try library.moveInQueue(id: second.id, toTop: true)
        try library.moveInQueue(id: top.id, toTop: false)
        try library.setTags(id: second.id, tags: [" Design ", "", "design", "SwiftUI"])
        try library.toggleFavorite(id: second.id)
        try library.setArchived(id: second.id, archived: true)
        XCTAssertEqual(try queue(library), [first.id, top.id])
        try library.setArchived(id: second.id, archived: false, keepQueuePosition: true)
        XCTAssertEqual(try queue(library), [second.id, first.id, top.id])
        try library.setArchived(id: second.id, archived: true)
        try library.setArchived(id: second.id, archived: false)
        let reopened = try Library(path: path.path)
        XCTAssertEqual(try queue(reopened), [first.id, top.id, second.id])
        let row = try XCTUnwrap(reopened.articles().first { $0.id == second.id })
        XCTAssertEqual(row.tags, ["Design", "SwiftUI"])
        XCTAssertTrue(row.isFavorite)
        XCTAssertFalse(row.isRead)
    }

    func testContinueReadingRequiresProgressAndDisappearsAtTheEnd() {
        XCTAssertFalse(ArticleQueue.showsContinueReading(at: nil))
        XCTAssertFalse(ArticleQueue.showsContinueReading(at: 0.01))
        XCTAssertTrue(ArticleQueue.showsContinueReading(at: 0.5))
        XCTAssertFalse(ArticleQueue.showsContinueReading(at: 1))
    }
}
