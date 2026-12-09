import SwiftUI
import UniformTypeIdentifiers
import ReadingCore

struct LibraryExport: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct LibraryView: View {
    @Bindable var model: LibraryModel
    @Environment(ListeningPlayer.self) private var player
    @Environment(AccountAuth.self) private var auth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingPlayer = false
    @Environment(\.scenePhase) private var phase
    @State private var search = ""
    @State private var filter = ArticleLibraryFilter.queue
    @State private var selectedTag: String?
    @State private var tagTarget: Article?
    @State private var archivedToUndo: String?
    @State private var openReaderID: String?
    @State private var adding = false
    @State private var settings = false
    @State private var savedFeedback: SavedArticleFeedback?
    @State private var pendingSavedFeedback: SavedArticleFeedback?
    @State private var deleteTarget: Article?
    @State private var exportDocument = LibraryExport(data: Data())
    @State private var exporting = false

    private var allTags: [String] {
        var seen = Set<String>()
        return model.articles.flatMap { $0.tags ?? [] }
            .filter { seen.insert($0.lowercased()).inserted }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private var filtered: [Article] {
        let matches = model.articles.filter { article in
            guard filter.includes(article) else { return false }
            guard filter == .search else { return true }
            let tags = article.tags ?? []
            if let selectedTag, !tags.contains(where: { $0.caseInsensitiveCompare(selectedTag) == .orderedSame }) {
                return false
            }
            let notes = model.annotationSyncEnabled ? model.noteSearchText[article.id] ?? "" : article.note
            return search.isEmpty || ([article.title, article.url, article.text, notes] + tags)
                .contains { $0.localizedCaseInsensitiveContains(search) }
        }
        return filter == .queue ? ArticleQueue.inReadingOrder(matches) : matches
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if model.syncEnabled {
                        if model.pendingChanges > 0 {
                            HStack(spacing: 6) {
                                if model.syncing { ProgressView().controlSize(.small) }
                                Text(model.syncing ? "Syncing…" : "\(model.pendingChanges) changes waiting to sync")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if let message = model.syncError { Text(message).font(.caption).foregroundStyle(.orange) }
                    }
                    Picker("Library", selection: $filter) {
                        ForEach(ArticleLibraryFilter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)

                    if filter == .search, !allTags.isEmpty {
                        Picker("Filter by tag", selection: $selectedTag) {
                            Text("All tags").tag(nil as String?)
                            ForEach(allTags, id: \.self) { Text($0).tag(Optional($0)) }
                        }
                    }
                }

                if filtered.isEmpty {
                    switch filter {
                    case .queue:
                        ContentUnavailableView("Queue is empty", systemImage: "text.line.first.and.arrowtriangle.forward",
                                               description: Text("Save a link with + or share one from Safari."))
                    case .favorites:
                        ContentUnavailableView("No favorites yet", systemImage: "star",
                                               description: Text("Star an article to find it here."))
                    case .archive:
                        ContentUnavailableView("Archive is empty", systemImage: "archivebox")
                    case .search:
                        ContentUnavailableView.search(text: search)
                    }
                }

                ForEach(filtered) { article in
                    articleRow(article)
                }
            }
            .listStyle(.plain)
            .navigationDestination(item: $openReaderID) { readerView(for: $0) }
            .safeAreaInset(edge: .top) {
                if let feedback = savedFeedback,
                   let article = model.articles.first(where: { $0.id == feedback.articleID }) {
                    SavedArticleNotice(article: article, wasAlreadySaved: feedback.wasAlreadySaved,
                                       isDownloading: model.downloading.contains(article.id), onRead: {
                        savedFeedback = nil
                        openReaderID = article.id
                    }) {
                        withAnimation(saveFeedbackAnimation) { savedFeedback = nil }
                    }
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottom) {
                ZStack {
                    if let archivedID = archivedToUndo {
                        undoBanner("Archived", systemImage: "archivebox") {
                            if model.mutate({ try $0.setArchived(id: archivedID, archived: false, keepQueuePosition: true) }) {
                                archivedToUndo = nil
                            }
                        }
                        .task(id: archivedID) {
                            AccessibilityNotification.Announcement("Archived. Undo is available.").post()
                            do { try await Task.sleep(for: .seconds(7)) } catch { return }
                            archivedToUndo = nil
                        }
                        .transition(.opacity)
                    } else if let deletion = model.pendingDeletion {
                        undoBanner("Deleted", systemImage: "trash") {
                            model.undoDeletion(id: deletion.articleID)
                        }
                        .task(id: deletion.articleID) {
                            AccessibilityNotification.Announcement("Deleted. Undo is available.").post()
                        }
                        .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: archivedToUndo != nil || model.pendingDeletion != nil)
            }
            .safeAreaInset(edge: .bottom) {
                if player.document != nil { MiniListeningPlayer(player: player) { showingPlayer = true } }
            }
            .navigationTitle("Paper Drive")
            .searchable(text: $search, prompt: "Search your library")
            .onChange(of: search) { _, value in
                if !value.isEmpty { filter = .search }
            }
            .sheet(item: $tagTarget) { article in
                ArticleTagsSheet(article: article, model: model)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button { settings = true } label: { Image(systemName: "gearshape") }.accessibilityLabel("Settings") }
                ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Save a link").disabled(!model.available) }
            }
            .refreshable { await model.resume() }
        }
        .sensoryFeedback(.success, trigger: savedFeedback?.id) { _, value in value != nil }
        .sheet(isPresented: $showingPlayer) { ListeningPlayerView(player: player) }
        .task { await model.resume() }
        .onChange(of: phase) { _, value in
            if value == .active { Task { await model.resume() } }
        }
        .onChange(of: model.inboxFeedback?.id) { _, _ in
            if let feedback = model.inboxFeedback { presentSavedFeedback(feedback) }
        }
        .sheet(isPresented: $adding, onDismiss: showSavedFeedback) {
            SaveArticleSheet(model: model) { article, wasAlreadySaved in
                pendingSavedFeedback = SavedArticleFeedback(articleID: article.id, wasAlreadySaved: wasAlreadySaved)
                Task { await model.download(article) }
            }
        }
        .sheet(isPresented: $settings) {
            NavigationStack {
                Form {
                    Section("Account") {
                        if let session = auth.session {
                            Text(session.user.name)
                            Text(session.user.email).foregroundStyle(.secondary).accessibilityIdentifier("accountEmail")
                        }
                        if auth.offline { Text("Offline · downloaded articles are available.").foregroundStyle(.secondary) }
                        Button("Sign out", role: .destructive) { Task { await auth.signOut() } }.accessibilityIdentifier("accountSignOut")
                    }
                    if model.syncEnabled {
                        Section("Library sync") {
                            LabeledContent("Waiting changes", value: String(model.pendingChanges)).accessibilityIdentifier("syncPending")
                            if let date = model.lastSync { LabeledContent("Last synced") { Text(date, style: .relative) } }
                            if let message = model.syncError { Text(message).foregroundStyle(.orange) }
                            Button(model.syncing ? "Syncing…" : "Sync now") { Task { await model.synchronize() } }.disabled(model.syncing).accessibilityIdentifier("syncNow")
                            Text("Articles, favorites, archive, notes, highlights and deletions sync with your web account. Queue order and tags are stored on this device. Offline edits stay queued for this account. Saved quotes remain available when their original position cannot be verified.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Section("Native reader") {
                        Text("Your account library is available offline. Downloads contact the original website directly. Web sync requires the matching backend release.")
                        Text("Deleting the app can remove your library. Export a backup before testing upgrades.")
                    }
                    SpeechSettings()
                    Section("Storage") {
                        NavigationLink {
                            ManageStorageView(model: model)
                        } label: { Label("Manage storage", systemImage: "internaldrive") }
                    }
                    Section("Backup") {
                        Button("Export library as JSON") {
                            if let data = model.export() {
                                exportDocument = LibraryExport(data: data)
                                settings = false
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { exporting = true }
                            }
                        }
                    }
                    Section("Coming later") { Text("Annotation sync, rich HTML/images, folders, and PDFs are coming later. Account listening uses the voices configured on your backend.") }
                }.navigationTitle("Settings")
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { settings = false } } }
            }
        }
        .fileExporter(isPresented: $exporting, document: exportDocument, contentType: .json, defaultFilename: "paper-drive-backup") { result in
            if case .failure(let error) = result { model.error = error.localizedDescription }
        }
        .alert("Something needs attention", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
            Button("OK") { model.error = nil }
        } message: { Text(model.error ?? "") }
        .confirmationDialog(model.syncEnabled ? "Delete this article from your account?" : "Delete article and its note from this iPhone?", isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let article = deleteTarget, model.stageDeletion(id: article.id) {
                    archivedToUndo = nil
                    if player.document?.articleID == article.id { player.close() }
                }
                deleteTarget = nil
            }
            .accessibilityIdentifier("confirmArticleDelete")
            Button("Cancel", role: .cancel) { deleteTarget = nil }
        }
    }

    private func undoBanner(_ title: LocalizedStringKey, systemImage: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.medium))
            Spacer(minLength: 8)
            Button(action: action) {
                Text("Undo")
                    .font(.subheadline.weight(.semibold))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentColor)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 2)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(.separator, lineWidth: 0.5)
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func readerView(for id: String) -> some View {
        ReaderView(model: model, id: id, expandPlayer: { showingPlayer = true }, onArchived: {
            filter = .queue
            archivedToUndo = id
        }, onDeleted: { archivedToUndo = nil })
    }

    private func articleRow(_ article: Article) -> some View {
        let favorite = ArticleSwipeAction.favorite(for: article)
        let archive = ArticleSwipeAction.archive(for: article)
        return HStack(spacing: 8) {
            NavigationLink {
                readerView(for: article.id)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "doc.plaintext")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(width: 36, height: 36)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(article.title).font(.headline).lineLimit(3)
                        HStack(spacing: 6) {
                            Text(URL(string: article.url)?.host ?? article.url).lineLimit(1)
                            if ArticleQueue.showsContinueReading(at: model.readingProgress[article.id]) {
                                Text("· Continue reading").layoutPriority(1)
                            }
                            if model.downloading.contains(article.id) { ProgressView().controlSize(.small) }
                            if article.error != nil {
                                Image(systemName: "exclamationmark.circle")
                                    .foregroundStyle(.orange)
                                    .accessibilityLabel("Download needs attention")
                            }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                    if article.isFavorite {
                        Image(systemName: "star.fill").font(.caption).foregroundStyle(.orange)
                            .accessibilityLabel("Favorite")
                    }
                }
            }
            Menu {
                organizationActions(article)
            } label: {
                Image(systemName: "ellipsis").frame(minWidth: 44, minHeight: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Article actions")
            .accessibilityIdentifier("queueArticleActions")
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { model.mutate { try $0.toggleFavorite(id: article.id) } } label: {
                Label(favorite.title, systemImage: favorite.systemImage)
            }.tint(.orange).accessibilityLabel(favorite.accessibilityLabel)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button { changeArchive(article) } label: {
                Label(archive.title, systemImage: archive.systemImage)
            }.tint(.gray).accessibilityLabel(archive.accessibilityLabel)
            Button(role: .destructive) { deleteTarget = article } label: {
                Label("Delete", systemImage: "trash")
            }.accessibilityLabel("Delete article")
        }
        .contextMenu { organizationActions(article) }
    }

    @ViewBuilder private func organizationActions(_ article: Article) -> some View {
        if !article.isArchived {
            Button { model.mutate { try $0.moveInQueue(id: article.id, toTop: true) } } label: {
                Label("Send to Top", systemImage: "arrow.up.to.line")
            }
            Button { model.mutate { try $0.moveInQueue(id: article.id, toTop: false) } } label: {
                Label("Send to Bottom", systemImage: "arrow.down.to.line")
            }
        }
        let favorite = ArticleSwipeAction.favorite(for: article)
        Button { model.mutate { try $0.toggleFavorite(id: article.id) } } label: {
            Label(favorite.accessibilityLabel, systemImage: favorite.systemImage)
        }
        Button { tagTarget = article } label: { Label("Edit tags", systemImage: "tag") }
        let archive = ArticleSwipeAction.archive(for: article)
        Button { changeArchive(article) } label: { Label(archive.accessibilityLabel, systemImage: archive.systemImage) }
        Divider()
        ArticleLinkActions(article: article)
        Button(role: .destructive) { deleteTarget = article } label: { Label("Delete", systemImage: "trash") }
            .accessibilityLabel("Delete article")
            .accessibilityIdentifier("articleContextDelete")
    }

    private func changeArchive(_ article: Article) {
        if model.mutate({ try $0.setArchived(id: article.id, archived: !article.isArchived) }) {
            archivedToUndo = article.isArchived ? nil : article.id
        }
    }

    private var saveFeedbackAnimation: Animation? {
        reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85)
    }

    private func showSavedFeedback() {
        guard let feedback = pendingSavedFeedback else { return }
        pendingSavedFeedback = nil
        presentSavedFeedback(feedback)
    }

    private func presentSavedFeedback(_ feedback: SavedArticleFeedback) {
        guard let article = model.articles.first(where: { $0.id == feedback.articleID }) else { return }
        search = ""
        filter = article.isArchived ? .archive : .queue
        withAnimation(saveFeedbackAnimation) { savedFeedback = feedback }
    }
}
