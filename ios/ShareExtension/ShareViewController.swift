import ReadingCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@MainActor final class ShareViewController: UIViewController {
    private let share = ShareCapture()
    private var started = false

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareCaptureView(share: share) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        })
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true

        let destination: ShareDestination
        do {
            guard let active = try ShareInbox.destination() else { throw NativeInboxError.signedOut }
            destination = active
        } catch {
            share.state = .unavailable(error.localizedDescription)
            return
        }

        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        guard let item = items.first(where: { item in
            item.attachments?.contains(where: { $0.hasItemConformingToTypeIdentifier(UTType.url.identifier) }) == true
        }), let provider = item.attachments?.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.url.identifier) }) else {
            share.state = .unavailable("Share a webpage to save its link in Paper Drive.")
            return
        }
        let title = item.attributedTitle?.string.trimmingCharacters(in: .whitespacesAndNewlines)
        provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { [weak self] item, _ in
            let urlString = (item as? URL)?.absoluteString ?? (item as? String)
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard let urlString, let url = URL(string: urlString),
                      let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
                      let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else {
                    self.share.state = .unavailable("Paper Drive can save HTTP and HTTPS webpage links.")
                    return
                }
                self.share.state = .ready(ShareCapture.Link(url: url, host: host, title: title ?? "", destination: destination))
            }
        }
    }
}

@MainActor @Observable private final class ShareCapture {
    struct Link {
        let url: URL
        let host: String
        let title: String
        let destination: ShareDestination
    }

    enum State {
        case loading
        case ready(Link)
        case saved(Link)
        case openQueued(Link)
        case unavailable(String)
    }

    var state = State.loading
    var saveError: String?
    var location = ShareInbox.preferredLocation
    var tags = ""

    func save(_ link: Link) {
        guard case .ready = state else { return }
        do {
            let url = try ArticleURL.parse(link.url.absoluteString)
            let names = try ArticleQueue.normalizedTags(tags.components(separatedBy: ","))
            let payload = SharedArticleLink(url: url.absoluteString, destination: location, tags: names)
            try ShareInbox.save(payload, destination: link.destination)
            saveError = nil
            state = .saved(link)
            AccessibilityNotification.Announcement("Link saved.").post()
        } catch {
            saveError = error.localizedDescription
        }
    }
    func queueReader(_ link: Link) {
        guard case .saved = state else { return }
        do {
            try ShareInbox.requestOpen(link.url.absoluteString, destination: link.destination)
            saveError = nil
            state = .openQueued(link)
            AccessibilityNotification.Announcement("Switch to Paper Drive to read this article.").post()
        } catch {
            saveError = error.localizedDescription
        }
    }

}

private struct ShareCaptureView: View {
    @Bindable var share: ShareCapture
    let close: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                switch share.state {
                case .loading:
                    ProgressView("Loading link…")
                case .ready(let link):
                    Section {
                        preview(link)
                    }
                    Section("Organize") {
                        Picker("Save to", selection: $share.location) {
                            ForEach(ArticleSaveDestination.allCases, id: \.self) { location in
                                Text(location.rawValue).tag(location)
                            }
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("shareSaveLocation")
                        TextField("Tags", text: $share.tags, prompt: Text("Optional, separated by commas"))
                            .accessibilityIdentifier("shareTags")
                    }
                case .saved(let link):
                    Section {
                        Label("Link saved", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                            .accessibilityIdentifier("shareLinkSaved")
                        preview(link)
                        Button("Read in Paper Drive", systemImage: "book") { share.queueReader(link) }
                            .accessibilityIdentifier("shareOpenArticle")
                    } footer: {
                        Text("Paper Drive downloads the article when you open the app.")
                    }
                case .openQueued(let link):
                    Section {
                        Label("Ready to open", systemImage: "book")
                            .font(.headline)
                            .accessibilityIdentifier("shareReaderQueued")
                        preview(link)
                    } footer: {
                        Text("Switch to Paper Drive to open this article.")
                    }
                case .unavailable(let message):
                    Section {
                        Label("Couldn’t open link", systemImage: "link")
                            .font(.headline)
                        Text(message).foregroundStyle(.secondary)
                    }
                }
                if let error = share.saveError {
                    Section { Label(error, systemImage: "exclamationmark.circle").foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Paper Drive")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                switch share.state {
                case .ready(let link):
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { share.save(link) }
                            .accessibilityIdentifier("shareSaveLink")
                    }
                case .loading:
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: close) }
                case .saved, .openQueued, .unavailable:
                    ToolbarItem(placement: .confirmationAction) { Button("Done", action: close) }
                }
            }
        }
    }

    private func preview(_ link: ShareCapture.Link) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(link.title.isEmpty ? link.host : link.title)
                .font(.headline)
            Text(link.title.isEmpty ? link.url.absoluteString : link.host)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
