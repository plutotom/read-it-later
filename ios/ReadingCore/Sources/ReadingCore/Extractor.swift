import Foundation
import SwiftSoup
import ImageIO
import UniformTypeIdentifiers

struct ImageSource: Sendable {
    let url: URL
    let offset: Int
}

public struct ArticleImage: Equatable, Sendable {
    public let offset: Int
    public let data: Data
}

public struct ExtractedArticle: Sendable {
    public let title: String
    public let text: String
    var sources: [ImageSource] = []
    public internal(set) var images: [ArticleImage] = []
}

/// Collect image locations separately so text anchors stay stable: no HTML is rendered and publisher scripts are never executed.
public enum Extractor {
    public static func parse(html: String, baseURL: URL? = nil) throws -> ExtractedArticle {
        let doc = try SwiftSoup.parse(html)
        try doc.select("script, style, nav, header, footer, aside, form, iframe, noscript, svg").remove()
        let root = try doc.select("article").first() ?? doc.select("main").first() ?? doc.body()
        guard let root else { throw LibraryError.noContent }
        let visitor = ArticleTextVisitor(baseURL: baseURL)
        try NodeTraversor(visitor).traverse(root)
        let text = visitor.finish()
        guard text.count >= 80 else { throw LibraryError.noContent }
        let title = try doc.title()
        return ExtractedArticle(title: title.isEmpty ? String(text.prefix(70)) : title, text: text, sources: visitor.sources)
    }
}

/// Visit every text node once, including legacy font/table text surrounding semantic blocks.
private final class ArticleTextVisitor: NodeVisitor {
    private var paragraphs: [String] = []
    private var fragments: [String] = []
    private var preformattedDepth = 0

    private let baseURL: URL?
    private var length = 0
    private(set) var sources: [ImageSource] = []

    init(baseURL: URL?) { self.baseURL = baseURL }

    private func collectImage(_ element: Element) throws {
        guard sources.count < 12 else { return }
        for dimension in ["width", "height"] {
            if let size = Int(try element.attr(dimension)), size < 64 { return }
        }
        for attribute in ["data-src", "data-original", "src"] {
            let value = try element.attr(attribute).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, let resolved = URL(string: value, relativeTo: baseURL)?.absoluteURL,
                  resolved.scheme == "https", let url = try? ArticleURL.parse(resolved.absoluteString) else { continue }
            sources.append(ImageSource(url: url, offset: length))
            return
        }
    }

    func head(_ node: Node, _ depth: Int) throws {
        if let text = node as? TextNode {
            fragments.append(text.getWholeText())
        } else if let element = node as? Element {
            if element.tagName() == "img" { try collectImage(element) }
            if element.tagName() == "br", preformattedDepth > 0 {
                fragments.append("\n")
                return
            }
            if element.isBlock() || element.tagName() == "br" { flush() }
            if element.tagName() == "pre" { preformattedDepth += 1 }
        }
    }

    func tail(_ node: Node, _ depth: Int) throws {
        guard let element = node as? Element else { return }
        if element.isBlock() { flush() }
        if element.tagName() == "pre" { preformattedDepth -= 1 }
    }

    func finish() -> String {
        flush()
        return paragraphs.joined(separator: "\n\n")
    }

    private func flush() {
        let raw = fragments.joined()
        let text = preformattedDepth > 0
            ? raw.trimmingCharacters(in: .whitespacesAndNewlines)
            : raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if !text.isEmpty {
            length += (paragraphs.isEmpty ? 0 : 2) + text.utf16.count
            paragraphs.append(text)
        }
        fragments.removeAll(keepingCapacity: true)
    }
}

private final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        guard let url = request.url, (try? ArticleURL.parse(url.absoluteString)) != nil,
              response.url?.scheme != "https" || url.scheme == "https" else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}

public enum ArticleDownloader {
    public static func download(url: URL) async throws -> ExtractedArticle {
        _ = try ArticleURL.parse(url.absoluteString)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 40
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        let session = URLSession(configuration: configuration, delegate: RedirectGuard(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let response = response as? HTTPURLResponse else { throw LibraryError.unsupported }
        guard (200..<300).contains(response.statusCode) else { throw LibraryError.http(response.statusCode) }
        guard ["text/html", "application/xhtml+xml"].contains(response.mimeType ?? "") else { throw LibraryError.unsupported }
        let limit = 5 * 1_024 * 1_024
        guard response.expectedContentLength <= limit else { throw LibraryError.tooLarge }
        var data = Data()
        for try await byte in bytes {
            try Task.checkCancellation()
            guard data.count < limit else { throw LibraryError.tooLarge }
            data.append(byte)
        }
        guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { throw LibraryError.noContent }
        var article = try Extractor.parse(html: html, baseURL: response.url ?? url)
        // Images are optional. Bound both the total transfer and time spent on slow publishers.
        var remaining = 10 * 1_024 * 1_024
        var storageRemaining = 16 * 1_024 * 1_024
        let deadline = ContinuousClock.now + .seconds(15)
        for source in article.sources {
            let seconds = ContinuousClock.now.duration(to: deadline).components.seconds
            guard seconds > 0, remaining > 0 else { break }
            var imageRequest = URLRequest(url: source.url, timeoutInterval: Double(min(seconds, 5)))
            imageRequest.setValue("image/png,image/jpeg,image/webp", forHTTPHeaderField: "Accept")
            do {
                let (stream, result) = try await session.bytes(for: imageRequest)
                guard let http = result as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      http.mimeType?.hasPrefix("image/") == true, http.expectedContentLength <= remaining else {
                    stream.task.cancel()
                    continue
                }
                var bytes = Data()
                for try await byte in stream {
                    guard remaining > 0, bytes.count % 16384 != 0 || ContinuousClock.now < deadline else {
                        stream.task.cancel()
                        throw LibraryError.tooLarge
                    }
                    bytes.append(byte)
                    remaining -= 1
                }
                if let image = normalizedImage(bytes), image.count <= storageRemaining {
                    storageRemaining -= image.count
                    article.images.append(ArticleImage(offset: source.offset, data: image))
                }
            } catch { try Task.checkCancellation() }
        }
        try Task.checkCancellation()
        return article
    }

    // Decode only the first frame and limit the stored pixel dimensions.
    private static func normalizedImage(_ data: Data) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600
        ]
        let output = NSMutableData()
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              image.width >= 64, image.height >= 64,
              let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
