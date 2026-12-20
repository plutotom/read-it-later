import CoreTransferable
import SwiftUI
import ReadingCore

struct SaveArticleSheet: View {
    let model: LibraryModel
    var onSaved: (Article, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var destination: ArticleSaveDestination
    @State private var error: String?

    init(model: LibraryModel, destination: ArticleSaveDestination, onSaved: @escaping (Article, Bool) -> Void) {
        self.model = model
        self.onSaved = onSaved
        _destination = State(initialValue: destination)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Article URL", text: $input, prompt: Text("https://example.com/article"))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .onSubmit(save)
                        .accessibilityIdentifier("articleURLInput")
                    HStack {
                        PasteButton(payloadType: PastedArticleLink.self) { links in
                            guard let link = links.first else { return }
                            save(link.value)
                        }
                        .buttonBorderShape(.capsule)
                        .labelStyle(.titleAndIcon)
                        .accessibilityLabel("Paste and save article link")
                        .accessibilityHint("Saves the copied link immediately.")
                        .accessibilityIdentifier("pasteArticleLink")
                        Spacer()
                    }
                } header: {
                    Text("Article link")
                } footer: {
                    Text("Tap Paste to save your copied link immediately, or type a link and tap Save.")
                }
                Picker("Save to", selection: $destination) {
                    ForEach(ArticleSaveDestination.allCases, id: \.self) { place in
                        Text(place.rawValue).tag(place)
                    }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("articleSaveDestination")
                .accessibilityValue(destination.rawValue)
            }
            .navigationTitle("Save a link")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .alert("Could not save link", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        save(input)
    }

    private func save(_ value: String) {
        input = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        let existingIDs = Set(model.articles.map(\.id))
        if let article = model.add(input, destination: destination) {
            onSaved(article, existingIDs.contains(article.id))
            dismiss()
        } else {
            error = model.error ?? "Could not save your link. Please try again."
            model.error = nil
        }
    }
}

/// Accept Safari's URL payloads and links copied as plain text, without reading the clipboard on open.
private struct PastedArticleLink: Transferable, Sendable {
    let value: String

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (url: URL) in Self(value: url.absoluteString) })
        ProxyRepresentation(importing: { (text: String) in Self(value: text) })
    }
}
