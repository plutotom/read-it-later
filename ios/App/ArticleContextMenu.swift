import SwiftUI
import UIKit
import ReadingCore

enum ArticleLinkPasteboard {
    static func copy(_ article: Article) {
        if let url = ArticleContextAction.shareURL(for: article) {
            UIPasteboard.general.url = url
        } else {
            UIPasteboard.general.string = ArticleContextAction.copyLinkValue(for: article)
        }
    }
}

struct ArticleLinkActions: View {
    let article: Article

    var body: some View {
        if let url = ArticleContextAction.shareURL(for: article) {
            ShareLink(item: url) {
                Label(ArticleContextAction.share.title, systemImage: ArticleContextAction.share.systemImage)
            }
            .accessibilityLabel(ArticleContextAction.share.accessibilityLabel)
            .accessibilityIdentifier("articleContextShare")

            Button { ArticleLinkPasteboard.copy(article) } label: {
                Label(ArticleContextAction.copyLink.title, systemImage: ArticleContextAction.copyLink.systemImage)
            }
            .accessibilityLabel(ArticleContextAction.copyLink.accessibilityLabel)
            .accessibilityIdentifier("articleContextCopyLink")
        }
    }
}

struct ArticleTagsSheet: View {
    let article: Article
    @Bindable var model: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Tags", text: $input)
                        .submitLabel(.done)
                        .onSubmit(save)
                        .accessibilityIdentifier("articleTags")
                    if let error { Text(error).foregroundStyle(.red) }
                } footer: {
                    Text("Separate tags with commas.")
                }
            }
            .navigationTitle("Edit tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
            }
        }
        .onAppear { input = (article.tags ?? []).joined(separator: ", ") }
        .presentationDetents([.medium])
    }

    private func save() {
        let names = input.components(separatedBy: ",")
        if model.mutate({ try $0.setTags(id: article.id, tags: names) }) {
            dismiss()
        } else {
            error = model.error
            model.error = nil
        }
    }
}
