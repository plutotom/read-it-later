import XCTest
@testable import ReadingCore

final class ReaderBlockTests: XCTestCase {
    func testRichBlocksPreserveTextAnchors() throws {
        let html = """
        <article>
        <p>🧪 Run <code>demo()</code> and <code>demo()</code> again. This long introduction explains the table below.</p>
        <pre><code>func demo() {
            return 42
        }</code></pre>
        <table><tr><th>Item</th><th>Value</th></tr><tr><td>Trial</td><td>42</td></tr></table>
        <video><source src="/clip.mp4"></video><audio src="voice.mp3"></audio>
        <iframe src="https://www.youtube.com/embed/test">ignored</iframe>
        <iframe src="https://www.youtube.com.example.org/embed/test">unknown</iframe>
        <video src="http://localhost/private"></video>
        </article>
        """
        let article = try Extractor.parse(html: html, baseURL: URL(string: "https://example.org/posts/test"))
        let text = article.text as NSString
        let ranges = article.blocks.compactMap { block -> NSRange? in
            if case .inlineCode(let range) = block.kind { return range }
            return nil
        }
        XCTAssertEqual(ranges.map { text.substring(with: $0) }, ["demo()", "demo()"])
        XCTAssertEqual(Set(ranges).count, 2)
        guard ranges.count == 2 else { return }
        XCTAssertFalse(article.text.contains("ignored"))
        XCTAssertFalse(article.text.contains("unknown"))
        let code = "func demo() {\n    return 42\n}"
        XCTAssertEqual(article.blocks.map(\.kind), [
            .inlineCode(ranges[0]), .inlineCode(ranges[1]), .code(text.range(of: code)),
            .table([["Item", "Value"], ["Trial", "42"]]),
            .video(try XCTUnwrap(URL(string: "https://example.org/clip.mp4"))),
            .audio(try XCTUnwrap(URL(string: "https://example.org/posts/voice.mp3"))),
            .embed(try XCTUnwrap(URL(string: "https://www.youtube.com/embed/test")))
        ])
        let encoded = try JSONEncoder().encode(article.blocks)
        XCTAssertEqual(try JSONDecoder().decode([ReaderBlock].self, from: encoded), article.blocks)
    }

    func testPublisherControlsAndMediaAlternatives() throws {
        let html = """
        <article><p>Use the following sample to compare these results with the figures in the table below.</p>
        <button class="copybutton">Copy</button><pre>let count = 2</pre>
        <aside>Unrelated promotion</aside>
        <aside><table><tr><th>Count</th></tr><tr><td>2</td></tr></table></aside>
        <audio><source src="sound.ogg"><source src="sound.mp3">Unsupported audio</audio>
        <video><source src="clip.webm"><source src="clip.mp4">Unsupported video</video>
        <p>After both players.</p></article>
        """
        let result = try Extractor.parse(html: html, baseURL: URL(string: "https://example.org/story"))
        XCTAssertEqual(result.text, """
        Use the following sample to compare these results with the figures in the table below.

        let count = 2

        Count

        2

        After both players.
        """)
        XCTAssertEqual(result.blocks.map(\.kind), [
            .code((result.text as NSString).range(of: "let count = 2")),
            .table([["Count"], ["2"]]),
            .audio(try XCTUnwrap(URL(string: "https://example.org/sound.mp3"))),
            .video(try XCTUnwrap(URL(string: "https://example.org/clip.mp4")))
        ])
    }

    @MainActor func testCleanup() async throws {
        let library = try Library()
        let id = try library.saveURL("https://example.org/post").id
        let blocks = [ReaderBlock(offset: 0, kind: .table([["Saved"]]))]
        try library.saveContent(id: id, title: "Post", text: "Saved", blocks: blocks)
        XCTAssertEqual(try library.blocks(articleId: id), blocks)
        try library.removeDownloads()
        XCTAssertTrue(try library.blocks(articleId: id).isEmpty)
    }
}
