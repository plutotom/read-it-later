import CoreTransferable
import SwiftUI
import ReadingCore

struct SaveArticleSheet: View {
    private enum Source: String, CaseIterable {
        case link = "Link"
        case text = "Text"
    }

    let model: LibraryModel
    var onSaved: (Article, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var source = Source.link
    @State private var title = ""
    @State private var articleText = ""
    @State private var detent = PresentationDetent.medium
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
                Picker("Article source", selection: $source) {
                    ForEach(Source.allCases, id: \.self) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)

                if source == .text {
                    textEditor
                } else {
                    linkEditor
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
            .navigationTitle("Add article")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled((source == .link ? input : articleText).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .alert(source == .link ? "Could not save link" : "Could not save article", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
        .presentationDetents([.medium, .large], selection: $detent)
        .onChange(of: source) { _, value in
            if value == .text { detent = .large }
        }
    }

    private var linkEditor: some View {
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
    }

    private var textEditor: some View {
        Section {
            TextField("Title (optional)", text: $title, axis: .vertical)
                .font(.system(.title2, design: .serif, weight: .semibold))
                .lineLimit(1...3)
                .accessibilityIdentifier("pastedArticleTitle")
            TextEditor(text: $articleText)
                .font(.system(.body, design: .serif))
                .scrollContentBackground(.hidden)
                .frame(minHeight: 200)
                .padding(.horizontal, -5)
                .overlay(alignment: .topLeading) {
                    if articleText.isEmpty {
                        Text("Paste or type your article here")
                            .font(.system(.body, design: .serif))
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("Article text")
                .accessibilityIdentifier("pastedArticleBody")
        } header: {
            HStack {
                Text("Article text")
                Spacer()
                PasteButton(payloadType: String.self) { values in
                    if let text = values.first {
                        if !articleText.isEmpty { articleText += "\n\n" }
                        articleText += text
                    }
                }
                .buttonBorderShape(.capsule)
                .accessibilityLabel("Paste article text")
            }
        }
    }

    private func save() {
        if source == .link {
            save(input)
        } else if let article = model.addText(title: title, text: articleText, destination: destination) {
            onSaved(article, false)
            dismiss()
        } else {
            error = model.error ?? "Could not save your text. Please try again."
            model.error = nil
        }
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
