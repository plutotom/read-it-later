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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showingPlayer = false
    @Environment(\.scenePhase) private var phase
    @State private var search = ""
    @State private var searching = false
    @State private var destination = ArticleLibraryFilter.queue
    @State private var selectedTagKey: String?
    @State private var tagTarget: Article?
    @State private var archivedToUndo: String?
    @State private var openReaderID: String?
    @State private var adding = false
    @State private var settings = false
    @State private var savedFeedback: SavedArticleFeedback?
    @State private var pendingSavedFeedback: SavedArticleFeedback?
    @State private var deleteTarget: Article?
    @State private var exportDocument = LibraryExport(data: Data())
    @State private var exportRequested = false
    @State private var exporting = false

    private var filter: ArticleLibraryFilter { searching ? .search : destination }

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
            if let selectedTagKey, !tags.contains(where: { $0.lowercased() == selectedTagKey }) {
                return false
            }
            let notes = model.annotationSyncEnabled ? model.noteSearchText[article.id] ?? "" : article.note
            return search.isEmpty || ([article.title, article.url, article.text, notes] + tags)
                .contains { $0.localizedCaseInsensitiveContains(search) }
        }
        return filter == .queue ? ArticleQueue.inReadingOrder(matches) : matches
    }

    var body: some View {
        let tags = searching ? allTags : []
        let articles = filtered
        NavigationStack {
            List {
                if articles.isEmpty {
                    switch filter {
                    case .queue:
                        ContentUnavailableView("Queue is empty", systemImage: "text.line.first.and.arrowtriangle.forward",
                                               description: Text("Add a link or paste article text with +."))
                    case .favorites:
                        ContentUnavailableView("No favorites yet", systemImage: "star",
                                               description: Text("Star an article to find it here."))
                    case .archive:
                        ContentUnavailableView("Archive is empty", systemImage: "archivebox")
                    case .search:
                        if search.isEmpty {
                            ContentUnavailableView("No articles found", systemImage: "magnifyingglass")
                        } else {
                            ContentUnavailableView.search(text: search)
                        }
                    }
                }

                ForEach(articles) { article in
                    articleRow(article)
                }
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.interactively)
            .libraryBar {
                libraryControls(tags: tags, count: articles.count)
            }
            .navigationDestination(isPresented: $settings) {
                LibrarySettingsView(model: model) { data in
                    exportDocument = LibraryExport(data: data)
                    exportRequested = true
                    settings = false
                }
            }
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
                    .task(id: feedback.id) {
                        guard !UIAccessibility.isVoiceOverRunning else { return }
                        do { try await Task.sleep(for: .seconds(8)) } catch { return }
                        if savedFeedback?.id == feedback.id {
                            withAnimation(saveFeedbackAnimation) { savedFeedback = nil }
                        }
                    }
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
            }
            .overlay(alignment: .bottom) { libraryFeedback }
            .safeAreaInset(edge: .bottom) {
                if player.document != nil { MiniListeningPlayer(player: player) { showingPlayer = true } }
            }
            .navigationTitle("Paper Drive")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, isPresented: $searching,
                        placement: searchPlacement,
                        prompt: "Search all articles and tags")
            .onChange(of: searching) { _, active in
                if !active { clearSearch() }
            }
            .onChange(of: tags) { _, availableTags in
                if let selectedTagKey, !availableTags.contains(where: { $0.lowercased() == selectedTagKey }) {
                    self.selectedTagKey = nil
                }
            }
            .onChange(of: model.pendingDeletions) { _, deletions in
                if deletions.contains(where: { $0.articleID == archivedToUndo }) {
                    archivedToUndo = nil
                }
            }
            .modifier(XteinkFeedback(model: model, active: openReaderID == nil))
            .sheet(item: $tagTarget) { article in
                ArticleTagsSheet(article: article, model: model)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gearshape") { settings = true }
                }
                if model.syncEnabled {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Xteink list", systemImage: "book.closed") { model.xteink.showList = true }
                            .accessibilityIdentifier("xteinkList")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if #available(iOS 26, *) {
                        saveLinkButton.buttonStyle(.glassProminent)
                    } else {
                        saveLinkButton
                    }
                }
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
            SaveArticleSheet(model: model, destination: LibraryPreferences.saveDestination) { article, wasAlreadySaved in
                pendingSavedFeedback = SavedArticleFeedback(articleID: article.id, wasAlreadySaved: wasAlreadySaved)
                if !article.isTextArticle {
                    Task { await model.download(article, refreshContent: wasAlreadySaved) }
                }
            }
        }
        .onChange(of: settings) { _, presented in
            if !presented && exportRequested {
                exportRequested = false
                exporting = true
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
                    if player.document?.articleID == article.id { player.close() }
                }
                deleteTarget = nil
            }
            .accessibilityIdentifier("confirmArticleDelete")
            Button("Cancel", role: .cancel) { deleteTarget = nil }
        }
    }

    private var saveLinkButton: some View {
        Button("Add article", systemImage: "plus") { adding = true }
            .labelStyle(.iconOnly)
            .disabled(!model.available)
    }

    private var searchPlacement: SearchFieldPlacement {
        if #available(iOS 26, *) { return .automatic }
        return .navigationBarDrawer(displayMode: .always)
    }

    private func clearSearch() {
        searching = false
        search = ""
        selectedTagKey = nil
    }

    private func libraryControls(tags: [String], count: Int) -> some View {
        VStack(spacing: 0) {
            if searching {
                HStack {
                    Text(count == 1 ? "1 result" : "\(count) results")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !tags.isEmpty {
                        Menu {
                            Picker("Filter by tag", selection: $selectedTagKey) {
                                Text("All tags").tag(nil as String?)
                                ForEach(tags, id: \.self) { Text($0).tag(Optional($0.lowercased())) }
                            }
                            .pickerStyle(.inline)
                        } label: {
                            let current = tags.first { $0.lowercased() == selectedTagKey }
                            Label(current ?? "All tags", systemImage: current == nil ? "tag" : "tag.fill")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("articleTagFilter")
                    }
                }
                .frame(minHeight: 44)
                .padding(.horizontal)
            } else {
                Picker("Library", selection: $destination) {
                    Text("Queue").tag(ArticleLibraryFilter.queue)
                    Text("Favorites").tag(ArticleLibraryFilter.favorites)
                    Text("Archive").tag(ArticleLibraryFilter.archive)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 10)
            }
        }
    }

    private var libraryFeedback: some View {
        VStack(spacing: 6) {
            if model.syncEnabled, model.pendingChanges > 0 || model.syncError != nil {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        if model.pendingChanges > 0 || model.syncing {
                            HStack(spacing: 6) {
                                if model.syncing { ProgressView().controlSize(.small) }
                                Text(model.syncing ? "Syncing…" : model.pendingChanges == 1 ? "1 change waiting to sync" : "\(model.pendingChanges) changes waiting to sync")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if !model.syncing, let message = model.syncError { Text(message).foregroundStyle(.orange) }
                    }
                    if !model.syncing {
                        Button("Sync now") { Task { await model.synchronize() } }
                            .buttonStyle(.bordered).font(.subheadline.weight(.semibold))
                            .fixedSize().frame(minHeight: 44)
                            .accessibilityIdentifier("librarySyncNow")
                    }
                }
                .font(.caption)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding(.horizontal, 16)
            }
            XteinkNotice(model: model)
            if let archivedID = archivedToUndo {
                UndoNotice(title: "Archived", systemImage: "archivebox.fill", detail: model.articles.first { $0.id == archivedID }?.title, actionID: "undoArticleArchive") {
                    if model.mutate({ try $0.setArchived(id: archivedID, archived: false, keepQueuePosition: true) }) {
                        archivedToUndo = nil
                    }
                }
                .task(id: archivedID) {
                    AccessibilityNotification.Announcement("Archived. Undo is available.").post()
                    do { try await Task.sleep(for: .seconds(7)) } catch { return }
                    if archivedToUndo == archivedID { archivedToUndo = nil }
                }
                .transition(.opacity)
            }
            ForEach(model.pendingDeletions, id: \.articleID) { deletion in
                UndoNotice(
                    title: "Deleted",
                    systemImage: "trash",
                    detail: deletion.articleTitle,
                    actionID: "undoArticleDeletion"
                ) {
                    model.undoDeletion(id: deletion.articleID)
                }
                .task(id: deletion.articleID) {
                    AccessibilityNotification.Announcement("Deleted \(deletion.articleTitle). Undo is available.").post()
                }
                .transition(.opacity)
            }
        }
        .padding(.bottom, 8)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: archivedToUndo)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: model.pendingDeletions.map(\.articleID))
    }

    private func readerView(for id: String) -> some View {
        ReaderView(model: model, id: id, expandPlayer: { showingPlayer = true }, onArchived: {
            clearSearch()
            destination = .queue
            archivedToUndo = id
        })
    }

    private func articleRow(_ article: Article) -> some View {
        let favorite = ArticleSwipeAction.favorite(for: article)
        let archive = ArticleSwipeAction.archive(for: article)
        return HStack(alignment: .top, spacing: 8) {
            Button { openReaderID = article.id } label: {
                articleSummary(article)
            }
            .buttonStyle(.plain)
            Menu {
                organizationActions(article)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title2)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Article actions")
            .accessibilityHint(article.title)
            .accessibilityIdentifier("queueArticleActions")
        }
        .listRowInsets(EdgeInsets(top: 14, leading: 20, bottom: 14, trailing: 10))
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

    private func articleSummary(_ article: Article) -> some View {
        let host = article.isTextArticle ? "Pasted text" : URL(string: article.url)?.host ?? article.url
        let progress = model.readingProgress[article.id]
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if model.xteink.contains(model.remoteID(article.id)) {
                    Image(systemName: "book.closed.fill")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityLabel("On Xteink list")
                        .accessibilityIdentifier("xteinkMembership")
                }
                if article.isFavorite {
                    Image(systemName: "star.fill").foregroundStyle(.orange).accessibilityLabel("Favorite")
                }
                if article.isArchived {
                    Image(systemName: "archivebox.fill").accessibilityLabel("Archived")
                }
                Text(host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)
                    .lineLimit(1).truncationMode(.middle)
                if !typeSize.isAccessibilitySize {
                    Text("·").accessibilityHidden(true)
                    Text(article.createdAt, style: .date).lineLimit(1).layoutPriority(1)
                }
                if let minutes = article.estimatedReadingMinutes {
                    let duration = Duration.seconds(minutes * 60)
                        .formatted(.units(allowed: [.minutes], width: .wide))
                    Text("·").accessibilityHidden(true)
                    Text("\(minutes) min read")
                        .accessibilityLabel("Estimated reading time: \(duration)")
                        .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                        .layoutPriority(2)
                }
                if model.downloading.contains(article.id) {
                    ProgressView().controlSize(.small).accessibilityLabel("Downloading")
                } else if article.error != nil {
                    Image(systemName: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Download needs attention")
                }
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)

            Text(article.title)
                .font(.system(.title3, design: .serif, weight: .semibold))
                .lineLimit(typeSize.isAccessibilitySize ? nil : 3)

            if let tags = article.tags, !tags.isEmpty {
                Label(tags.joined(separator: " · "), systemImage: "tag")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            }
            if let progress, ArticleQueue.showsContinueReading(at: progress) {
                HStack {
                    ProgressView(value: progress)
                        .frame(width: 56)
                        .accessibilityHidden(true)
                    Text("Continue reading · \(Int(progress * 100))%")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.tint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder private func organizationActions(_ article: Article) -> some View {
        let favorite = ArticleSwipeAction.favorite(for: article)
        Button { model.mutate { try $0.toggleFavorite(id: article.id) } } label: {
            Label(favorite.accessibilityLabel, systemImage: favorite.systemImage)
        }
        if model.syncEnabled {
            Button { Task { await model.xteink.toggle(localID: article.id, model: model) } } label: {
                Label(model.xteink.title(model.remoteID(article.id)), systemImage: "book.closed")
            }.disabled(model.xteink.writing || model.xteink.syncingArticle)
        }
        Button { tagTarget = article } label: { Label("Edit tags", systemImage: "tag") }
        let archive = ArticleSwipeAction.archive(for: article)
        Button { changeArchive(article) } label: { Label(archive.accessibilityLabel, systemImage: archive.systemImage) }
            .accessibilityIdentifier("articleContextArchive")
        if !article.isArchived {
            Divider()
            Button { model.mutate { try $0.moveInQueue(id: article.id, toTop: true) } } label: {
                Label("Send to Top", systemImage: "arrow.up.to.line")
            }
            Button { model.mutate { try $0.moveInQueue(id: article.id, toTop: false) } } label: {
                Label("Send to Bottom", systemImage: "arrow.down.to.line")
            }
        }
        Divider()
        ArticleLinkActions(article: article)
        Divider()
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
        clearSearch()
        destination = article.isArchived ? .archive : .queue
        withAnimation(saveFeedbackAnimation) { savedFeedback = feedback }
    }
}

extension View {
    @ViewBuilder fileprivate func libraryBar<Controls: View>(@ViewBuilder controls: () -> Controls) -> some View {
        if #available(iOS 26, *) {
            safeAreaBar(edge: .top, spacing: 0, content: controls)
        } else {
            safeAreaInset(edge: .top, spacing: 0) {
                controls().background(.bar).overlay(alignment: .bottom) { Divider() }
            }
        }
    }

    @ViewBuilder func libraryFloatingSurface(radius: CGFloat) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular, in: .rect(cornerRadius: radius))
        } else {
            background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius))
                .overlay {
                    RoundedRectangle(cornerRadius: radius)
                        .strokeBorder(.separator, lineWidth: 0.5)
                        .allowsHitTesting(false)
                }
        }
    }
}

// Keep system interactive pop in charge. A horizontal pan starting in the first
// 22 points can also go back when a scrollable child took the edge gesture.
private struct BackSwipeHost: UIViewControllerRepresentable {
    @Environment(\.dismiss) var dismiss

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var goBack: (() -> Void)?
        private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(finish(_:)))
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let host = navigationController?.topViewController else { return }
            pan.delegate = self
            pan.cancelsTouchesInView = false
            host.view.addGestureRecognizer(pan)
            if let pop = navigationController?.interactivePopGestureRecognizer { pan.require(toFail: pop) }
        }
        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            pan.view?.removeGestureRecognizer(pan)
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            touch.location(in: pan.view).x <= 22
        }
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            let velocity = pan.velocity(in: pan.view)
            return velocity.x > abs(velocity.y) * 1.5
        }
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
        @objc private func finish(_ gesture: UIPanGestureRecognizer) {
            guard gesture.state == .ended, gesture.translation(in: gesture.view).x > 75,
                  let nav = navigationController, nav.transitionCoordinator == nil,
                  nav.topViewController?.view === gesture.view, nav.viewControllers.count > 1 else { return }
            goBack?()
        }
    }
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.goBack = { dismiss() }
    }
}

extension View {
    func libraryBackSwipe() -> some View {
        background(BackSwipeHost().frame(width: 0, height: 0).allowsHitTesting(false))
    }
}
