import SwiftUI
import ReadingCore

struct SavedArticleFeedback {
    let id = UUID()
    let articleID: String
    let wasAlreadySaved: Bool
}

struct SavedArticleNotice: View {
    let article: Article
    let wasAlreadySaved: Bool
    let isDownloading: Bool
    var onRead: () -> Void
    var onDismiss: () -> Void

    private var status: String {
        if isDownloading { return "Downloading text for offline reading…" }
        if article.isDownloaded { return "Text is ready to read offline." }
        if article.error != nil { return "Link saved. Text download failed; open the article to retry." }
        return "Link saved on this iPhone. Text will download when available."
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2).foregroundStyle(.green)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(wasAlreadySaved ? "Already in your library" : article.isArchived ? "Saved to Archive" : "Saved to Queue")
                    .font(.headline)
                Text(article.title).font(.subheadline).lineLimit(2)
                HStack(alignment: .top, spacing: 6) {
                    if isDownloading { ProgressView().controlSize(.mini) }
                    Text(status).font(.footnote).foregroundStyle(.secondary)
                }
                Button("Read now", action: onRead).buttonStyle(.borderless)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            Button(action: onDismiss) {
                Image(systemName: "xmark").foregroundStyle(.secondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss save confirmation")
        }
        .padding(16)
        .libraryFloatingSurface(radius: 20)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .accessibilityIdentifier("articleSaveConfirmation")
    }
}

struct UndoNotice: View {
    let title: String
    let systemImage: String
    let detail: String?
    let actionID: String
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 10) {
                Image(systemName: systemImage)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 32, height: 32)
                    .background(Color.accentColor.opacity(0.11), in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold))
                    if let detail { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(size.isAccessibilitySize ? 2 : 1) }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            Button(action: action) {
                Label("Undo", systemImage: "arrow.uturn.backward")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 11).padding(.vertical, 7)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Color.accentColor)
            .accessibilityIdentifier(actionID).accessibilityHint(detail ?? "")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .libraryFloatingSurface(radius: 20)
        .shadow(color: .black.opacity(0.09), radius: 9, y: 4)
        .padding(.horizontal, 16)
    }
}

struct XteinkNotice: View {
    let model: LibraryModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        let store = model.xteink
        VStack(spacing: 0) {
            if let notice = store.notice {
                let title = notice.added ? "Added to Xteink" : "Removed from Xteink list"
                UndoNotice(title: title, systemImage: notice.added ? "book.closed.fill" : "book.closed",
                           detail: notice.title, actionID: "undoXteink") {
                    store.notice = nil
                    Task { await store.change(notice.articleID, add: !notice.added, account: model.account, notify: false) }
                }
                .disabled(store.writing)
                .padding(.bottom, 6)
                .id(notice.id)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .onAppear { AccessibilityNotification.Announcement("\(title). Undo is available.").post() }
            }
        }
        .sensoryFeedback(.success, trigger: store.notice?.id) { _, id in id != nil }
        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: store.notice?.id)
    }
}
