import XCTest
@testable import ReadingCore

final class ArticleImageTests: XCTestCase {
    func testSubstackFiguresPreservePlainTextAndUTF16Positions() throws {
        let first = "📊 The percentage has stayed level over the last decade."
        let second = "The share of students varies across fields of education."
        let html = """
        <article>
          <img width="36" height="36" src="https://example.com/avatar">
          <p>\(first)</p>
          <figure><a><picture><source srcset="other.png"><img width="907" height="655"
              src="https://substackcdn.com/image/fetch/chart.png"></picture></a></figure>
          <p>\(second)</p>
          <figure><img src="data:image/png;base64,AA" data-src="/second.png"></figure>
          <img src="https://localhost/private"><img src="http://example.com/insecure">
          <img src="https://127.0.0.1/private">
        </article>
        """
        let result = try Extractor.parse(html: html, baseURL: URL(string: "https://example.com/p/story"))
        XCTAssertEqual(result.text, first + "\n\n" + second)
        XCTAssertEqual(result.sources.map(\.offset), [first.utf16.count, result.text.utf16.count])
        XCTAssertEqual(result.sources.map(\.url.absoluteString), [
            "https://substackcdn.com/image/fetch/chart.png", "https://example.com/second.png"
        ])
    }

    @MainActor func testImagesFollowDownloadedTextAcrossReopenAndCleanup() async throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let images = [ArticleImage(offset: 3, data: Data([1])), ArticleImage(offset: 3, data: Data([2]))]
        let id: String
        do {
            let library = try Library(path: path)
            id = try library.saveURL("https://example.com/post").id
            try library.saveContent(id: id, title: "Post", text: "One\n\nTwo", images: images)
        }
        let reopened = try Library(path: path)
        XCTAssertEqual(try reopened.images(articleId: id), images)
        try reopened.saveContent(id: id, title: "Post", text: "Changed")
        XCTAssertTrue(try reopened.images(articleId: id).isEmpty)
        try reopened.saveContent(id: id, title: "Post", text: "One\n\nTwo", images: images)
        try reopened.removeDownloads()
        XCTAssertTrue(try reopened.images(articleId: id).isEmpty)
    }
}
