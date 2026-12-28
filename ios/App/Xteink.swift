import SwiftUI
import ReadingCore

@MainActor @Observable final class XteinkStore {
    private(set) var list: ReaderList? {
        didSet { members = Set(list?.items.map(\.id) ?? []) }
    }
    private var members = Set<String>()
    func contains(_ id: String?) -> Bool { id.map(members.contains) ?? false }

    struct Notice: Identifiable {
        let id = UUID()
        let articleID: String
        let added: Bool
        let title: String?
    }
    var notice: Notice?
    private var expiry: Task<Void, Never>?

    private(set) var writing = false
    private var revision = 0
    private(set) var syncingArticle = false
    var retryArticle: String?
    var showList = false
    var showSetup = false
    private var api: NativeAuthClient?
    func client(for account: NativeAuthSession) -> NativeAuthClient {
        if let api, api.server == account.server { return api }
        let value = NativeAuthClient(server: account.server)
        api = value
        return value
    }
    var message: String?
    var problem: String?
    var undo: (id: String, add: Bool)?

    func title(_ id: String?) -> String {
        contains(id) ? "Remove from Xteink list" : "Add to Xteink"
    }

    func refresh(_ account: NativeAuthSession) async {
        guard !writing else { return }
        revision += 1
        let ticket = revision
        do {
            let value = try await client(for: account).readerRequest(ReaderList.self, account: account)
            guard ticket == revision else { return }
            list = value
            problem = nil
        } catch {
            if ticket == revision && !Task.isCancelled { problem = error.localizedDescription }
        }
    }

    func toggle(localID: String, model: LibraryModel) async {
        guard !writing, !syncingArticle else { return }
        if let id = model.remoteID(localID) {
            await change(id, add: !contains(id), account: model.account)
        } else {
            await syncAndAdd(localID: localID, model: model)
        }
    }

    func syncAndAdd(localID: String, model: LibraryModel) async {
        guard !syncingArticle, !writing else { return }
        syncingArticle = true
        defer { syncingArticle = false }
        undo = nil
        retryArticle = nil
        if model.remoteID(localID) == nil {
            await model.synchronize(waitForCompletion: true)
            if model.available, model.transientSyncFailure, model.remoteID(localID) == nil {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                await model.synchronize(waitForCompletion: true)
            }
        }
        guard model.available, !Task.isCancelled else { return }
        guard let id = model.remoteID(localID) else {
            retryArticle = localID
            message = model.transientSyncFailure
                ? "Your article is saved on this iPhone. Check your connection, then retry to sync and add it to Xteink."
                : model.syncError ?? "Your article hasn’t finished syncing. Retry to sync and add it to Xteink."
            return
        }
        // Preserve the original add intent if another client queued it during sync.
        await change(id, add: true, account: model.account)
    }

    func change(_ id: String, add: Bool, account: NativeAuthSession, notify: Bool = true) async {
        guard !writing else { return }
        retryArticle = nil
        writing = true
        revision += 1
        undo = nil
        let previous = list?.items.first { $0.id == id }
        defer { writing = false }
        do {
            let updated = try await client(for: account).readerRequest(
                ReaderList.self, account: account, action: add ? .add : .remove, id: id)
            list = updated
            problem = nil
            expiry?.cancel()
            notice = nil
            let key = "xteink.firstAddition." + account.namespace
            if notify && add && !UserDefaults.standard.bool(forKey: key) {
                UserDefaults.standard.set(true, forKey: key)
                undo = (id, false)
                message = updated.devices.isEmpty
                    ? "Added to your Xteink list. Set up your reader to download over Wi-Fi."
                    : "Added to your Xteink list. Open the catalog on your reader to download."
            } else if notify {
                let item = updated.items.first { $0.id == id } ?? previous
                notice = Notice(articleID: id, added: add, title: item?.title)
                expiry = Task { [weak self] in
                    do { try await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 15 : 7)) }
                    catch { return }
                    self?.notice = nil
                }
            }
        } catch {
            if notify || !showList { message = error.localizedDescription }
            problem = error.localizedDescription
        }
    }
}

struct XteinkFeedback: ViewModifier {
    let model: LibraryModel
    var active = true
    func body(content: Content) -> some View {
        let store = model.xteink
        content
            .navigationDestination(isPresented: Binding(get: { active && store.showList }, set: { if active { store.showList = $0 } })) {
                XteinkList(model: model)
            }
            .navigationDestination(isPresented: Binding(get: { active && store.showSetup }, set: { if active { store.showSetup = $0 } })) {
                XteinkSetup(model: model, fromList: false)
            }
            .overlay(alignment: .top) {
                if active && store.syncingArticle {
                    HStack {
                        ProgressView()
                        Text("Syncing for Xteink…").font(.subheadline.weight(.medium))
                    }
                    .padding(12).libraryFloatingSurface(radius: 18).padding(.top, 6)
                    .allowsHitTesting(false)
                }
            }
            .alert(store.retryArticle == nil ? "Xteink" : "Couldn’t add to Xteink", isPresented: Binding(get: { active && store.message != nil }, set: { if !$0 { store.message = nil } })) {
                if let localID = store.retryArticle {
                    Button("Sync and add") {
                        Task { await store.syncAndAdd(localID: localID, model: model) }
                    }
                } else if store.list?.devices.isEmpty == true && store.undo?.add == false {
                    Button("Set up reader") { store.showSetup = true }
                } else {
                    Button("View list") { store.showList = true }
                }
                if let undo = store.undo {
                    Button("Undo") { Task { await store.change(undo.id, add: undo.add, account: model.account, notify: false) } }
                }
                Button("Close", role: .cancel) {}
            } message: { Text(store.message ?? "") }
    }
}

struct XteinkList: View {
    let model: LibraryModel
    private var store: XteinkStore { model.xteink }
    @State private var manage = false
    @State private var deviceSettings = false

    var body: some View {
        List {
            if let problem = store.problem {
                Section {
                    Text(problem).foregroundStyle(.secondary)
                    Button("Try again") { Task { await store.refresh(model.account) } }
                }
            }
            if let list = store.list {
                Section {
                    if list.devices.isEmpty || list.devices.contains(where: { $0.lastUsedAt == nil }) {
                        Button { manage = true } label: {
                            Label(list.devices.isEmpty ? "Set up your reader" : "Continue setup", systemImage: "book.closed")
                        }
                    }
                    if !list.devices.isEmpty {
                        Button { deviceSettings = true } label: {
                            Label("Manage device", systemImage: "gearshape")
                        }
                    }
                    if let last = list.devices.compactMap({ $0.lastUsedAt }).max() {
                        LastAccess(value: last)
                    } else if !list.devices.isEmpty {
                        Text("Open Paper Drive on your Xteink to finish setup.").foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("On your reader, open Paper Drive over Wi-Fi. Choose an article or download the collection as one book. Removing an article here keeps downloaded copies.")
                }
                if let problem = list.problem {
                    Section { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                }
                Section {
                    if list.items.isEmpty {
                        ContentUnavailableView("Your list is empty", systemImage: "book.closed",
                            description: Text("Choose Add to Xteink from an article’s menu."))
                    }
                    ForEach(list.items) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.title).font(.headline)
                                if item.missing {
                                    Text("No readable text. Remove this item or re-extract it on the web.").foregroundStyle(.orange).font(.footnote)
                                } else if let minutes = item.minutes {
                                    Text("\(minutes) min").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("Remove from list", systemImage: "minus.circle") {
                                Task { await store.change(item.id, add: false, account: model.account) }
                            }
                                .labelStyle(.iconOnly).buttonStyle(.borderless).disabled(store.writing)
                        }
                    }
                } header: {
                    let minutes = list.items.compactMap(\.minutes).reduce(0, +)
                    Text("\(list.items.count) \(list.items.count == 1 ? "article" : "articles")" + (minutes > 0 ? " · \(minutes) min" : ""))
                } footer: {
                    Text("The collection contains text only, with one chapter per article. PDFs use extracted text.")
                }
            } else if store.problem == nil { ProgressView("Loading your list…") }
        }
        .navigationTitle("Xteink")
        .libraryBackSwipe()
        .navigationDestination(isPresented: $manage) { XteinkSetup(model: model, fromList: true) }
        .navigationDestination(isPresented: $deviceSettings) { XteinkSetup(model: model, fromList: true, managing: true) }
        .task { await store.refresh(model.account) }
        .refreshable { await store.refresh(model.account) }
        .safeAreaInset(edge: .bottom) { XteinkNotice(model: model) }
    }
}

private struct LastAccess: View {
    let value: String
    var body: some View {
        if let date = try? Date(value, strategy: .iso8601.time(includingFractionalSeconds: true)) {
            LabeledContent("Last accessed") { Text(date, style: .relative) }
        }
    }
}

private struct XteinkSetup: View {
    let model: LibraryModel
    let fromList: Bool
    var managing = false
    @Environment(\.dismiss) private var dismiss
    @State private var timedOut = false
    @State private var help = false
    @State private var retry = 0
    @State private var credential: DeviceCredential?
    @State private var busy = false
    @State private var issue: String?
    @State private var selected: ReaderList.Device?
    @State private var reveal = false
    @State private var copied: String?
    @Environment(\.scenePhase) private var phase
    private var store: XteinkStore { model.xteink }
    private var devices: [ReaderList.Device] { store.list?.devices ?? [] }

    private var target: ReaderList.Device? {
        if let credential { return devices.first { $0.id == credential.id } }
        return devices.first { $0.lastUsedAt == nil } ?? devices.first
    }
    private var verified: Bool { target?.lastUsedAt != nil }
    private var settingsOnly: Bool { managing && credential == nil }
    private var pollID: String? {
        guard phase == .active, !settingsOnly, !verified, !busy,
              let id = credential?.id ?? target?.id else { return nil }
        return id + "-\(retry)"
    }

    var body: some View {
        Form {
            if settingsOnly {
                management
            } else if verified {
                success
            } else {
                instructions
                if credential != nil || target != nil { verification }
            }
            if busy { ProgressView("Updating reader…") }
            if let issue { Text(issue).foregroundStyle(.red) }
        }
        .navigationTitle(settingsOnly ? "Manage device" : "Reader setup")
        .navigationBarTitleDisplayMode(.inline)
        .libraryBackSwipe()
        .onChange(of: phase) { _, state in if state != .active { reveal = false } }
        .sensoryFeedback(.success, trigger: verified) { _, value in value && !settingsOnly }
        .task(id: pollID) {
            guard pollID != nil else { return }
            timedOut = false
            for attempt in 0...30 {
                if attempt > 0 {
                    do { try await Task.sleep(for: .seconds(6)) } catch { return }
                }
                guard !Task.isCancelled else { return }
                await store.refresh(model.account)
                if verified || Task.isCancelled { return }
                if store.problem != nil { break }
            }
            timedOut = true
        }
        .confirmationDialog("The current password will stop working immediately.", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), titleVisibility: .visible, presenting: selected) { device in
            Button("Replace password", role: .destructive) { run(.replace, id: device.id) }
            Button("Disconnect reader", role: .destructive) { run(.disconnect, id: device.id) }
        }
    }

    @ViewBuilder private var management: some View {
        ForEach(devices) { device in
            Section(device.label) {
                if let last = device.lastUsedAt { LastAccess(value: last) }
                else { Text("Setup incomplete").foregroundStyle(.secondary) }
                Button("Manage password") { selected = device }.disabled(busy)
            }
        }
        Section {
            Text("Replace a lost password or disconnect a reader you no longer use. Neither action removes your list or downloaded books.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var instructions: some View {
        #if DEBUG
        if model.account.server.scheme == "http" {
            Section { Label("Local demo. This address only works on the simulator and Mac.", systemImage: "info.circle") }
        }
        #endif
        Section("1. On your Xteink") {
            Text("Connect to Wi-Fi. Open OPDS Servers and choose Add server. If your current firmware has this option, use it as is.")
            DisclosureGroup("Using CrossPoint?") {
                Text("Go to Settings → Connectivity → OPDS Servers.")
            }
        }
        Section {
            field("Name", "Paper Drive")
            field("Server address", model.account.server.appendingPathComponent("api/opds").absoluteString)
            field("Account", "xteink")
            if let credential {
                field("Device password", credential.password, secret: true)
                Button(reveal ? "Hide password" : "Show password") { reveal.toggle() }
                Text("Enter this password on your reader now. It can’t be shown again after you leave setup.").font(.footnote)
            } else if devices.isEmpty {
                Button("Create device password") { run(.create) }.disabled(busy)
            } else {
                Text("Use the password you saved earlier. If you lost it, go back to your Xteink list and choose Manage device.").font(.footnote)
            }
        } header: { Text("2. Enter these details") } footer: {
            Text("This password only allows access to your Xteink list. Use a trusted network.")
        }
    }

    private var verification: some View {
        Section("3. Verify your connection") {
            if timedOut {
                Label(store.problem == nil ? "Still waiting for your reader?" : "Couldn’t check your connection", systemImage: "wifi.exclamationmark")
                    .font(.headline)
                checklist
                Button("Check again") { retry += 1 }
            } else {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Waiting for your Xteink…").font(.headline)
                }
                Text("On your Xteink, save the server. Then open Paper Drive from your OPDS library.")
                Text("Keep this screen open. We’ll confirm automatically when your reader connects.")
                    .font(.subheadline).foregroundStyle(.secondary)
                DisclosureGroup("Having trouble connecting?", isExpanded: $help) { checklist }
            }
        }
    }

    @ViewBuilder private var checklist: some View {
        Text("Check that your Xteink is connected to Wi-Fi and your iPhone is online.")
        Text("Check the server address, account and device password against step 2.")
        Text("On your Xteink, reopen Paper Drive from OPDS Servers.")
    }

    private var success: some View {
        Section {
            VStack(spacing: 14) {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 46)).foregroundStyle(.green)
                    .accessibilityHidden(true)
                Text("Your Xteink is connected!").font(.title2.bold())
                if let items = store.list?.items, !items.isEmpty {
                    Text("Choose an article on your reader to download it.")
                    let minutes = items.compactMap(\.minutes).reduce(0, +)
                    Text("\(items.count) \(items.count == 1 ? "article" : "articles")" + (minutes > 0 ? " · \(minutes) min" : ""))
                        .font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text("Choose Add to Xteink in an article’s menu to start your reading list.")
                }
                Button("View reading list") {
                    if fromList { dismiss() }
                    else { store.showSetup = false; store.showList = true }
                }.buttonStyle(.borderedProminent)
                Button("Done") { dismiss() }.buttonStyle(.borderless)
            }
            .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 16)
        }
    }

    private func field(_ label: String, _ value: String, secret: Bool = false) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(secret && !reveal ? "••••••••••••" : value).font(.body.monospaced()).fixedSize(horizontal: false, vertical: true).privacySensitive(secret)
            }
            Spacer()
            Button("Copy \(label)", systemImage: copied == label ? "checkmark" : "doc.on.doc") {
                UIPasteboard.general.setItems([["public.utf8-plain-text": value]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
                copied = label
            }.labelStyle(.iconOnly).buttonStyle(.borderless)
        }
    }

    private func run(_ action: ReaderCommand, id: String? = nil) {
        guard !busy else { return }
        busy = true
        issue = nil
        Task {
            defer { busy = false }
            do {
                let client = store.client(for: model.account)
                if action == .disconnect {
                    _ = try await client.readerRequest([String: Bool].self, account: model.account, action: action, id: id)
                    if credential?.id == id { credential = nil }
                } else {
                    credential = try await client.readerRequest(DeviceCredential.self, account: model.account, action: action, id: id)
                }
                copied = nil
                reveal = false
                await store.refresh(model.account)
                if action == .disconnect && devices.isEmpty { dismiss() }
            } catch { issue = error.localizedDescription }
        }
    }
}
