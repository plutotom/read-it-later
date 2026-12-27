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
        undo = nil
        if model.remoteID(localID) == nil { await model.synchronize() }
        guard let id = model.remoteID(localID) else {
            message = "This article needs to sync first. Check Settings → Sync and try again."
            return
        }
        let add = !contains(id)
        await change(id, add: add, account: model.account)
    }

    func change(_ id: String, add: Bool, account: NativeAuthSession, notify: Bool = true) async {
        guard !writing else { return }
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
                XteinkSetup(model: model)
            }
            .alert("Xteink", isPresented: Binding(get: { active && store.message != nil }, set: { if !$0 { store.message = nil } })) {
                if store.list?.devices.isEmpty == true && store.undo?.add == false {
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
                    Button { manage = true } label: {
                        Label(list.devices.isEmpty ? "Set up your reader" : "Manage reader", systemImage: "book.closed")
                    }
                    if let last = list.devices.compactMap({ $0.lastUsedAt }).max() {
                        LastAccess(value: last)
                    } else if !list.devices.isEmpty {
                        Text("Waiting for first catalog access").foregroundStyle(.secondary)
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
        .navigationDestination(isPresented: $manage) { XteinkSetup(model: model) }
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
    @State private var credential: DeviceCredential?
    @State private var busy = false
    @State private var issue: String?
    @State private var selected: ReaderList.Device?
    @State private var reveal = false
    @State private var copied: String?
    @Environment(\.scenePhase) private var phase
    private var store: XteinkStore { model.xteink }
    private var devices: [ReaderList.Device] { store.list?.devices ?? [] }

    var body: some View {
        Form {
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
                    Text("Use the password you saved earlier, or replace it below.").font(.footnote)
                }
            } header: { Text("2. Enter these details") } footer: {
                Text("This password only allows access to your Xteink list. Use a trusted network.")
            }
            Section("3. Open Paper Drive on your reader") {
                if devices.isEmpty { Text("Create your device password first.") }
                ForEach(devices) { device in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(device.label).font(.headline)
                        if let last = device.lastUsedAt {
                            Label("Catalog accessed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            LastAccess(value: last)
                        } else { Text("Waiting for first catalog access…").foregroundStyle(.secondary) }
                        Button("Manage password") { selected = device }.disabled(busy)
                    }
                }
                Button("Refresh access status") { Task { await store.refresh(model.account) } }
                if busy { ProgressView() }
                if let problem = issue ?? store.problem { Text(problem).foregroundStyle(.red) }
            }
        }
        .navigationTitle("Reader setup").navigationBarTitleDisplayMode(.inline)
        .libraryBackSwipe()
        .onChange(of: phase) { _, state in if state != .active { reveal = false } }
        .task {
            for _ in 0..<30 {
                do { try await Task.sleep(for: .seconds(6)) } catch { return }
                if phase == .active && !busy && store.problem == nil && devices.contains(where: { $0.lastUsedAt == nil }) {
                    await store.refresh(model.account)
                }
            }
        }
        .confirmationDialog("The current password will stop working immediately.", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), titleVisibility: .visible, presenting: selected) { device in
            Button("Replace password", role: .destructive) { run(.replace, id: device.id) }
            Button("Disconnect reader", role: .destructive) { run(.disconnect, id: device.id) }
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
            } catch { issue = error.localizedDescription }
        }
    }
}
