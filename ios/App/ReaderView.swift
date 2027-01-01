import SwiftUI
import UIKit
import ReadingCore
import OSLog

struct ReaderView: View {
    @Bindable var model: LibraryModel
    @Environment(ListeningPlayer.self) private var player
    @Environment(SpeechSetup.self) private var speech
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let id: String
    let expandPlayer: () -> Void
    let onArchived: () -> Void
    @AppStorage("readerSize") private var readerSize = 19.0
    @State private var preparationTask: Task<Void, Never>?
    @State private var preparationID: UUID?
    @State private var preparingAudio = false
    @State private var audioError: String?
    @State private var showingSnapshots = false
    @State private var snapshots: [NativeLibraryTextSnapshot] = []
    @State private var editingNote = false
    @State private var note = ""
    @State private var editingNoteID: String?
    @State private var notes: [LibraryNote] = []
    @State private var noteError: String?
    @State private var blocks: [ReaderBlock] = []
    @State private var presentedMedia: ReaderMedia?
    @State private var images: [ArticleImage] = []
    @State private var highlights: [Highlight] = []
    @AppStorage("readerHighlightColor") private var defaultColor = HighlightColor.yellow
    @AppStorage("readerHighlightPatterns") private var underlinePatterns = true
    @State private var editingHighlight: Highlight?
    @State private var editingListedHighlight: Highlight?
    @State private var showingHighlights = false
    @State private var highlightError: String?
    @State private var followVisibility: SpokenTextFollowVisibility = .hidden
    @State private var followToken = 0
    @State private var showingOriginalWebsite = false
    @State private var showWebViewHint = false
    @State private var loadedPositionArticleID: String?
    @State private var latestPosition: ReadingPosition?
    @State private var lastPersisted: ReadingPosition?
    @State private var lastWriteAttempt: Date?
    @State private var positionSaveTask: Task<Void, Never>?
    @State private var progressHint = 0.0
    @State private var readerVisible = false
    @State private var showingMenu = false
    @State private var showingDelete = false
    @State private var tagTarget: Article?
    @State private var chromeHeight: CGFloat = 76
    private var article: Article? { model.articles.first { $0.id == id } }
    private var originalWebsiteURL: URL? { article.flatMap { ArticleWebURL.parse($0.url) } }
    private var isWebView: Bool { showingOriginalWebsite && originalWebsiteURL != nil }
    private static let readingPositionLog = Logger(subsystem: "com.isaiahproctor.readitlater", category: "reading-position")

    private func playingTextMatches(_ article: Article) -> Bool {
        guard let document = player.document, document.articleID == id else { return false }
        return ReadingProgress.matchesText(document.text, article.text)
    }

    var body: some View {
        let article = article
        let textMatches = article.map(playingTextMatches) == true
        let showSpokenFollowButton = SpokenTextScroll.shouldShowButton(
            sessionAllows: textMatches && player.spokenTextAnchor(forArticleID: id) != nil,
            visibility: followVisibility
        )
        Group {
            if let article {
                ZStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        Text(article.isTextArticle ? "Pasted text" : URL(string: article.url)?.host ?? "Article")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text(article.title).font(.largeTitle.bold())
                        if article.isDownloaded || !highlights.isEmpty {
                            Button { showingHighlights = true; showingMenu = false } label: {
                                Label("Highlights (\(highlights.count))", systemImage: "highlighter")
                            }.accessibilityIdentifier("showHighlights")
                        }
                        if article.isDownloaded {
                            Text("\(player.isSilentPreview ? "Silent preview · " : "")Tap a paragraph to play from there. Long-press to select and highlight text.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let error = article.error {
                            Label(error, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
                        }
                        if article.isDownloaded {
                            HighlightTextView(articleID: id, text: article.text, images: images, blocks: blocks, presentMedia: { presentedMedia = $0 }, highlights: highlights, underlinePatterns: underlinePatterns, editHighlight: { editingHighlight = $0 }, fontSize: readerSize,
                                              activeRange: textMatches ? player.currentChunk?.range : nil,
                                              wordRange: textMatches ? player.wordRange : nil,
                                              followToken: followToken,
                                              readingEnabled: readerVisible && !isWebView && scenePhase == .active,
                                              positionLoaded: loadedPositionArticleID == id,
                                              restorePosition: latestPosition,
                                              onFollowVisibilityChange: { followVisibility = $0 },
                                              onReadingProgressChange: { progressHint = $0 },
                                              onReadingPositionChange: { position in
                                guard readerVisible, !isWebView, loadedPositionArticleID == position.articleId else { return }
                                latestPosition = position
                                persistReadingPosition(for: position.articleId)
                            },
                                              play: { offset in
                                preparationTask = Task { await listen(offset: offset) }
                            }) { range in
                                let saved = model.mutate { _ = try $0.addHighlight(articleId: id, content: article.text, range: range, color: defaultColor) }
                                loadHighlights()
                                return saved
                            }
                        } else {
                            ContentUnavailableView("Your link is safe", systemImage: "arrow.down.circle", description: Text("Download the text while online, then read it anywhere."))
                        }
                        if !article.isDownloaded, model.serverArticleID(id) != nil {
                            Button { Task { await model.restoreDownloadedText(id) } } label: { Label("Restore saved text", systemImage: "arrow.down.doc") }
                                .buttonStyle(.bordered).accessibilityIdentifier("restoreSavedText")
                        }
                        if (!article.isDownloaded || article.error != nil), ArticleOriginalSite.url(from: article.url) != nil {
                            Button { Task { await model.download(article) } } label: {
                                if model.downloading.contains(id) { ProgressView() } else { Label("Download text", systemImage: "arrow.down.circle") }
                            }.buttonStyle(.borderedProminent).disabled(model.downloading.contains(id))
                        }
                        if model.annotationSyncEnabled, !notes.isEmpty {
                            Divider()
                            Text("Your notes").font(.headline)
                            ForEach(notes) { saved in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(saved.content).textSelection(.enabled)
                                    HStack {
                                        Button { editingNoteID = saved.id; note = saved.content; editingNote = true } label: { Text("Edit").frame(minWidth: 44, minHeight: 44) }.accessibilityIdentifier("editNote-\(saved.id)")
                                        Button(role: .destructive) {
                                            if !model.mutate({ try $0.deleteNote(id: saved.id) }) { noteError = model.error; model.error = nil }
                                            loadAnnotations()
                                        } label: { Text("Delete").frame(minWidth: 44, minHeight: 44) }.accessibilityIdentifier("deleteNote-\(saved.id)")
                                    }.buttonStyle(.borderless)
                                }.padding(.vertical, 6)
                            }
                        } else if !model.annotationSyncEnabled, !article.note.isEmpty {
                            Divider()
                            Text("Your note").font(.headline)
                            Text(article.note).textSelection(.enabled)
                        }
                        if let url = ArticleWebURL.parse(article.url) { Link("Open original website", destination: url) }
                        if article.isDownloaded {
                            Divider()
                            HStack(spacing: 12) {
                                Button {
                                    changeArchive(article)
                                } label: {
                                    Label(article.isArchived ? "Back to Queue" : "Archive",
                                          systemImage: article.isArchived ? "tray" : "archivebox")
                                }.buttonStyle(.borderedProminent).accessibilityIdentifier("articleEndArchive")

                                Button(role: .destructive) { showingDelete = true } label: {
                                    Label("Delete", systemImage: "trash")
                                }.buttonStyle(.bordered).accessibilityIdentifier("articleEndDelete")
                            }
                        }
                    }.padding(24).frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(id)
                .opacity(isWebView ? 0 : 1)
                .overlay(alignment: .top) {
                    if article.isDownloaded && !isWebView {
                        GeometryReader { geo in
                            HStack(spacing: 0) {
                                Rectangle()
                                    .fill(Color.accentColor)
                                    .frame(width: max(0, geo.size.width * progressHint), height: 2)
                                Spacer(minLength: 0)
                            }
                        }
                        .frame(height: 2)
                        .transaction { $0.animation = nil }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .accessibilityIdentifier("readingProgress")
                    }
                }
                .allowsHitTesting(!isWebView)
                .accessibilityHidden(isWebView)
                if isWebView, let url = originalWebsiteURL {
                    ArticleWebsiteView(
                        url: url,
                        title: article.title,
                        showEmbeddingHint: showWebViewHint,
                        onDismissEmbeddingHint: { showWebViewHint = false }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.background)
                }
                }
            } else { ContentUnavailableView("Article not found", systemImage: "doc") }
        }
        .safeAreaInset(edge: .bottom, spacing: 8) {
            VStack(spacing: 8) {
                if !isWebView {
                    if showSpokenFollowButton {
                        Button { followToken += 1 } label: {
                            Label("Spoken text", systemImage: followVisibility == .visible(direction: .up) ? "arrow.up.to.line" : "arrow.down.to.line")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(.regularMaterial, in: Capsule())
                                .overlay(Capsule().stroke(.primary.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Show spoken text")
                        .accessibilityHint("Scrolls to the words currently being spoken")
                        .accessibilityIdentifier("jumpToSpokenText")
                        .frame(maxWidth: .infinity)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    if player.document != nil { MiniListeningPlayer(player: player, expand: expandPlayer) }
                }
                if article != nil {
                    ReaderActionBar(
                        context: chromeContext,
                        shareURL: originalWebsiteURL,
                        menuOpen: showingMenu,
                        onToggleMenu: {
                            withAnimation(menuAnimation) { showingMenu.toggle() }
                        },
                        onAction: handleChromeAction
                    )
                }
            }
            .background(
                GeometryReader { proxy in
                    Color.clear.preference(key: ReaderChromeHeightKey.self, value: proxy.size.height)
                }
            )
        }
        .onPreferenceChange(ReaderChromeHeightKey.self) { chromeHeight = $0 }
        .overlay {
            if showingMenu {
                VStack(spacing: 0) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(menuAnimation) { showingMenu = false }
                        }
                        .accessibilityLabel("Dismiss reading options")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityIdentifier("dismissReadingOptions")
                    Color.clear.frame(height: chromeHeight)
                }
            }
        }
        .overlay(alignment: .bottom) {
            if showingMenu, article != nil {
                VStack(spacing: 10) {
                    HStack(spacing: 0) {
                        Spacer(minLength: 0)
                        ReaderOverflowMenu(
                            context: chromeContext,
                            underlinePatterns: $underlinePatterns,
                            shareURL: originalWebsiteURL,
                            onDismiss: {
                                withAnimation(menuAnimation) { showingMenu = false }
                            },
                            onAction: handleChromeAction
                        )
                    }
                    Color.clear.frame(height: chromeHeight)
                }
                .allowsHitTesting(true)
            }
        }
        .animation(.snappy, value: showSpokenFollowButton)
        .animation(menuAnimation, value: showingMenu)
        .navigationBarTitleDisplayMode(.inline)
        .libraryBackSwipe()
        .alert("Could not start listening", isPresented: Binding(get: { audioError != nil }, set: { if !$0 { audioError = nil } })) {
            Button("OK") { audioError = nil }
        } message: { Text(audioError ?? "") }
        .confirmationDialog(model.syncEnabled ? "Delete this article from your account?" : "Delete article and its note from this iPhone?", isPresented: $showingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { deleteArticle() }
                .accessibilityIdentifier("confirmArticleDelete")
            Button("Cancel", role: .cancel) { showingDelete = false }
        }
        .alert("Could not update note", isPresented: Binding(get: { noteError != nil && !editingNote }, set: { if !$0 { noteError = nil } })) {
            Button("OK") { noteError = nil }
        } message: { Text(noteError ?? "") }
        .safeAreaInset(edge: .bottom) { XteinkNotice(model: model) }
        .modifier(XteinkFeedback(model: model))
        .sheet(item: $tagTarget) { article in
            ArticleTagsSheet(article: article, model: model)
        }
        .sheet(isPresented: $showingSnapshots) {
            NavigationStack {
                List(Array(snapshots.enumerated()), id: \.offset) { _, snapshot in
                    DisclosureGroup {
                        Text(snapshot.text).textSelection(.enabled)
                    } label: {
                        VStack(alignment: .leading) { Text(snapshot.title); Text(snapshot.capturedAt, style: .date).font(.caption).foregroundStyle(.secondary) }
                    }
                }.navigationTitle("Saved text versions")
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingSnapshots = false } } }
            }
        }
        .sheet(item: $presentedMedia) { media in
            ReaderMediaView(media: media)
        }
        .onAppear {
            readerVisible = true
            loadReadingPosition()
            persistReadingPosition(for: id)
        }
        .task(id: id) {
            loadAnnotations()
        }
        .onChange(of: id) { previousID, _ in
            persistReadingPosition(for: previousID, force: true)
            loadedPositionArticleID = nil
            latestPosition = nil
            lastPersisted = nil
            lastWriteAttempt = nil
            progressHint = 0
            followVisibility = .hidden
            showingOriginalWebsite = false
            showWebViewHint = false
            showingMenu = false
            loadReadingPosition()
        }
        .onChange(of: model.contentRevision) { _, _ in
            loadAnnotations()
            loadReadingPosition()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                loadReadingPosition()
                persistReadingPosition(for: id)
            } else {
                persistReadingPosition(for: id, force: true)
            }
        }
        .onDisappear {
            readerVisible = false
            persistReadingPosition(for: id, force: true)
            preparationTask?.cancel()
            if let preparationID { player.cancelPreparation(preparationID) }
        }
        .sheet(item: $editingHighlight, content: colorEditor)
        .sheet(isPresented: $showingHighlights) {
            NavigationStack {
                List {
                    if highlights.isEmpty {
                        ContentUnavailableView("No highlights yet", systemImage: "highlighter", description: Text("Select text in the article and choose Highlight."))
                    }
                    ForEach(highlights) { highlight in
                        VStack(alignment: .leading, spacing: 12) {
                            Text(highlight.text).textSelection(.enabled)
                                .padding(8).background(Color(uiColor: highlight.color.uiColor).opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
                            if let article, highlight.range(in: article.text) == nil {
                                Text("Saved quote — article text has changed. This highlight is not painted in the reader.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Button("Color · \(highlight.color.rawValue.capitalized)") { editingListedHighlight = highlight }
                                .buttonStyle(.borderless)
                            .accessibilityIdentifier("highlightColor")
                            Button("Remove highlight", role: .destructive) {
                                if !model.mutate({ try $0.deleteHighlight(id: highlight.id) }) { highlightError = model.error; model.error = nil }
                                loadHighlights()
                            }.buttonStyle(.borderless)
                        }.padding(.vertical, 6)
                    }
                }.navigationTitle("Highlights")
                    .sheet(item: $editingListedHighlight, content: colorEditor)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingHighlights = false } } }
                    .alert("Could not update highlight", isPresented: Binding(get: { highlightError != nil }, set: { if !$0 { highlightError = nil } })) {
                        Button("OK") { highlightError = nil }
                    } message: { Text(highlightError ?? "") }
            }
        }
        .sheet(isPresented: $editingNote) {
            NavigationStack {
                TextEditor(text: $note)
                    .padding()
                    .accessibilityLabel("Article note")
                    .scrollDismissesKeyboard(.interactively)
                    .navigationTitle("Your note")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editingNote = false } }
                        ToolbarItemGroup(placement: .keyboard) {
                            Spacer()
                            Button("Done") {
                                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                            }
                        }
                        ToolbarItem(placement: .confirmationAction) { Button("Save") {
                            if model.mutate({ library in
                                if model.annotationSyncEnabled {
                                    if let editingNoteID { try library.updateNote(id: editingNoteID, content: note) }
                                    else { _ = try library.createNote(articleId: id, content: note) }
                                } else { try library.saveNote(id: id, text: note) }
                            }) {
                                loadAnnotations()
                                editingNote = false
                            } else {
                                noteError = model.error ?? "Could not save your note. Your draft is still here."
                                model.error = nil
                            }
                        } }
                    }
                    .alert("Note was not saved", isPresented: Binding(get: { noteError != nil }, set: { if !$0 { noteError = nil } })) {
                        Button("OK") { noteError = nil }
                    } message: { Text(noteError ?? "") }
            }
        }
    }

    private var menuAnimation: Animation? { reduceMotion ? nil : .snappy }

    private var listenTitle: String {
        if preparingAudio { return "Preparing…" }
        if speech.accountMode && !speech.usingAccountPreview { return "Listen" }
        return player.isSilentPreview ? "Try listening preview" : "Listen"
    }

    private var chromeContext: ReaderActionCatalog.Context {
        let article = article
        var context = ReaderActionCatalog.Context(
            isWebView: isWebView,
            canSwitchView: originalWebsiteURL != nil,
            isFavorite: article?.isFavorite ?? false,
            isArchived: article?.isArchived ?? false,
            annotationSyncEnabled: model.annotationSyncEnabled,
            canListen: article?.isDownloaded == true,
            listenTitle: listenTitle,
            highlightCount: highlights.count,
            showHighlights: article?.isDownloaded == true || !highlights.isEmpty,
            canViewOriginalSite: article.flatMap { ArticleOriginalSite.url(from: $0.url) } != nil,
            canShare: originalWebsiteURL != nil,
            showSavedVersions: model.syncEnabled,
            preparingAudio: preparingAudio
        )
        if model.syncEnabled { context.xteinkTitle = model.xteink.title(model.remoteID(id)) }
        return context
    }

    private func handleChromeAction(_ kind: ReaderActionCatalog.Kind) {
        switch kind {
        case .listen:
            preparationTask = Task { await listen(offset: nil) }
        case .notes:
            if let article { beginNote(article: article) }
        case .highlights:
            showingHighlights = true
        case .favorite:
            model.mutate { try $0.toggleFavorite(id: id) }
        case .xteink:
            Task { await model.xteink.toggle(localID: id, model: model) }
        case .tags:
            tagTarget = article
        case .archive:
            if let article { changeArchive(article) }
        case .delete:
            showingDelete = true
        case .switchView:
            if isWebView {
                showWebViewHint = false
                showingOriginalWebsite = false
            } else {
                showOriginalWebsite()
            }
        case .viewOriginalSite:
            if let article, let url = ArticleOriginalSite.url(from: article.url) { openURL(url) }
        case .largerText:
            readerSize = min(30, readerSize + 2)
        case .smallerText:
            readerSize = max(15, readerSize - 2)
        case .savedVersions:
            snapshots = model.textSnapshots(id)
            showingSnapshots = true
        case .share, .more:
            break
        }
        dismissOverflowMenu(after: kind)
    }

    /// Keep Larger/Smaller text on the card so the size can be stepped while the
    /// article reflows behind it. Other overflow actions still close the menu.
    private func dismissOverflowMenu(after kind: ReaderActionCatalog.Kind) {
        guard kind != .more, kind != .largerText, kind != .smallerText else { return }
        withAnimation(menuAnimation) { showingMenu = false }
    }

    private func changeArchive(_ article: Article) {
        guard model.mutate({ try $0.setArchived(id: id, archived: !article.isArchived) }) else { return }
        if !article.isArchived {
            onArchived()
            dismiss()
        }
    }

    private func deleteArticle() {
        let playing = player.document?.articleID == id
        if model.stageDeletion(id: id) {
            if playing { player.close() }
            dismiss()
        }
    }

    @MainActor private func listen(offset: Int?) async {
        guard !preparingAudio, let initial = article else { return }
        let intent = player.beginPreparation(); preparationID = intent
        preparingAudio = true; defer { preparingAudio = false; preparationID = nil }
        do {
            let document: ListeningDocument
            if speech.accountMode && !speech.usingAccountPreview {
                if model.serverArticleID(id) == nil { await model.synchronize() }
                guard let serverID = model.serverArticleID(id), let current = article else { throw SpeechError.backend("This article is waiting to sync. Connect to the internet and try again.") }
                document = try await speech.accountDocument(serverID: serverID, localID: id, text: current.text, player: player, expectedIntent: intent)
                guard model.available else { return }
            } else { document = ListeningDocument(articleID: id, title: initial.title, text: initial.text) }
            let paragraph = offset.flatMap { document.chunk(atUTF16Offset: $0) }.map { document.chunks[$0].paragraph }
            try Task.checkCancellation()
            player.start(document, paragraph: paragraph, expectedIntent: intent)
        } catch is CancellationError { }
        catch { if player.intentToken == intent { audioError = error.localizedDescription } }
    }

    @MainActor private func showOriginalWebsite() {
        persistReadingPosition(for: id, force: true)
        player.pause()
        if !showingOriginalWebsite {
            showWebViewHint = ArticleWebViewHintStore.consumeFirstVisit(articleID: id)
        }
        showingOriginalWebsite = true
    }

    private func beginNote(article: Article) {
        editingNoteID = nil
        note = model.annotationSyncEnabled ? "" : article.note
        editingNote = true
    }

    private func loadAnnotations() {
        loadHighlights()
        do {
            blocks = try model.blocks(articleId: id)
            images = try model.images(articleId: id)
            notes = try model.notes(articleId: id)
        }
        catch { model.error = error.localizedDescription }
    }

    private func colorEditor(_ item: Highlight) -> some View {
        Group {
            if let highlight = highlights.first(where: { $0.id == item.id }) {
                HighlightColorSheet(color: highlight.color, defaultColor: $defaultColor, patterns: $underlinePatterns) { color in
                    if !model.mutate({ try $0.setHighlightColor(id: item.id, color: color) }) {
                        highlightError = model.error ?? "Please try again."
                        model.error = nil
                    }
                    loadHighlights()
                }
            } else {
                ContentUnavailableView("Highlight unavailable", systemImage: "highlighter")
            }
        }
        .alert("Could not update highlight", isPresented: Binding(get: { highlightError != nil }, set: { if !$0 { highlightError = nil } })) {
            Button("OK") { highlightError = nil }
        } message: { Text(highlightError ?? "") }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func loadHighlights() {
        do { highlights = try model.highlights(articleId: id) }
        catch { model.error = error.localizedDescription }
    }

    private func loadReadingPosition() {
        guard loadedPositionArticleID != id, article != nil else { return }
        do {
            let saved = try model.readingPosition(for: id)
            latestPosition = saved
            lastPersisted = saved
            loadedPositionArticleID = id
        } catch {
            Self.readingPositionLog.error("Could not load reading position: \(error.localizedDescription, privacy: .private)")
        }
    }

    private func persistReadingPosition(for articleID: String, force: Bool = false) {
        if force {
            positionSaveTask?.cancel()
            positionSaveTask = nil
        }
        guard let position = latestPosition, position.articleId == articleID,
              ReadingProgress.isMeaningfulChange(position, from: lastPersisted) else { return }
        let now = Date()
        if !ReadingProgress.shouldPersist(previous: lastWriteAttempt, now: now, force: force),
           let lastWriteAttempt {
            guard positionSaveTask == nil else { return }
            let remaining = lastWriteAttempt.addingTimeInterval(ReadingProgress.persistInterval).timeIntervalSince(now)
            positionSaveTask = Task { @MainActor in
                do { try await Task.sleep(for: .seconds(remaining)) }
                catch { return }
                guard !Task.isCancelled else { return }
                positionSaveTask = nil
                persistReadingPosition(for: articleID)
            }
            return
        }
        lastWriteAttempt = now
        do {
            guard try model.saveReadingPosition(position) else { return }
            lastPersisted = position
        } catch {
            Self.readingPositionLog.error("Could not save reading position: \(error.localizedDescription, privacy: .private)")
        }
    }
}

private struct ReaderChromeHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 76
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
