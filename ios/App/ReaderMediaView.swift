import AVKit
import SafariServices
import SwiftUI

enum ReaderMedia: Identifiable {
    case image(UIImage)
    case table([[String]])
    case stream(URL, audio: Bool)
    case embed(URL)

    var id: String {
        switch self {
        case .image: "Image"
        case .table: "Table"
        case .stream(_, let audio): audio ? "Audio" : "Video"
        case .embed: "Embedded player"
        }
    }
}

struct ReaderMediaView: View {
    let media: ReaderMedia
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        switch media {
        case .embed(let url):
            EmbeddedPlayer(url: url).ignoresSafeArea()
        default:
            NavigationStack {
                content
                    .navigationTitle(media.id)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }
                        }
                    }
            }
        }
    }

    @ViewBuilder private var content: some View {
        switch media {
        case .image(let image):
            ZoomableImage(image: image)
        case .table(let rows):
            ScrollView([.horizontal, .vertical]) {
                Grid(alignment: .topLeading, horizontalSpacing: 0, verticalSpacing: 0) {
                    ForEach(rows.indices, id: \.self) { row in
                        GridRow {
                            ForEach(rows[row].indices, id: \.self) { column in
                                Text(rows[row][column])
                                    .font(row == 0 ? .headline : .body)
                                    .textSelection(.enabled)
                                    .frame(width: 148, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(12)
                            }
                        }
                        .background(row.isMultiple(of: 2) ? Color.secondary.opacity(0.1) : .clear)
                    }
                }.padding()
            }
        case .stream(let url, _):
            StreamPlayer(url: url)
        case .embed: EmptyView()
        }
    }
}

// Only open third-party players after the reader explicitly requests playback.
private struct EmbeddedPlayer: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        // YouTube's embed endpoint expects a referring site. Use its standalone
        // player for the Safari sheet so playback does not rely on a WebView referrer.
        if let host = url.host, ["youtube.com", "www.youtube.com", "www.youtube-nocookie.com"].contains(host),
           url.pathComponents.count == 3, url.pathComponents[1] == "embed",
           var page = URLComponents(string: "https://www.youtube.com/watch") {
            page.queryItems = [URLQueryItem(name: "v", value: url.lastPathComponent)]
            if let watch = page.url { return SFSafariViewController(url: watch) }
        }
        return SFSafariViewController(url: url)
    }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

private struct StreamPlayer: View {
    let url: URL
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 18) {
            if failed {
                ContentUnavailableView("Playback unavailable", systemImage: "wifi.slash",
                                       description: Text("Check your connection or open the media in your browser."))
            } else {
                VideoPlayer(player: player)
            }
            Link("Open media in browser", destination: url).padding()
        }
        .task {
            do {
                let asset = AVURLAsset(url: url)
                guard try await asset.load(.isPlayable) else { failed = true; return }
                try Task.checkCancellation()
                let next = AVPlayer(playerItem: AVPlayerItem(asset: asset))
                player = next
                next.play()
            } catch { if !Task.isCancelled { failed = true } }
        }
        .onDisappear { player?.pause() }
    }
}

private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let imageView = UIImageView()
        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIScrollView {
        let scroll = UIScrollView()
        scroll.delegate = context.coordinator
        scroll.maximumZoomScale = 8
        let view = context.coordinator.imageView
        view.image = image
        view.contentMode = .scaleAspectFit
        view.frame = scroll.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scroll.addSubview(view)
        return scroll
    }
    func updateUIView(_ view: UIScrollView, context: Context) {}
}
