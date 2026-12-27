import SwiftUI
import ReadingCore

enum LibraryPreferences {
    static let saveDestinationKey = "librarySaveDestination"
    static let initialSaveDestination = ArticleSaveDestination.queueTop

    static var saveDestination: ArticleSaveDestination {
        UserDefaults.standard.string(forKey: saveDestinationKey)
            .flatMap(ArticleSaveDestination.init(rawValue:)) ?? initialSaveDestination
    }
}

struct LibrarySettingsView: View {
    let model: LibraryModel
    let onExport: (Data) -> Void
    @Environment(AccountAuth.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @AppStorage(LibraryPreferences.saveDestinationKey)
    private var saveDestination = LibraryPreferences.initialSaveDestination

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(selection: $saveDestination) {
                        ForEach(ArticleSaveDestination.allCases, id: \.self) { destination in
                            Text(destination.rawValue).tag(destination)
                        }
                    } label: {
                        Label("Default save location", systemImage: "bookmark")
                    }
                    .pickerStyle(.menu)
                    .accessibilityIdentifier("defaultSaveDestination")
                } header: {
                    Text("Saving")
                } footer: {
                    Text("Applies to new links saved here or shared from Safari. You can choose a different location when saving a link in Paper Drive.")
                }

                Section("Library") {
                    NavigationLink {
                        Form { SpeechSettings() }
                            .navigationTitle("Listening")
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        Label("Listening", systemImage: "headphones")
                    }
                    NavigationLink {
                        ManageStorageView(model: model)
                    } label: {
                        Label("Manage storage", systemImage: "internaldrive")
                    }
                    Button {
                        if let data = model.export() { onExport(data) }
                    } label: {
                        Label("Export library", systemImage: "square.and.arrow.up")
                    }
                }

                if model.syncEnabled {
                    Section("E-readers") {
                        NavigationLink { XteinkList(model: model) } label: {
                            Label("Xteink", systemImage: "book.closed")
                        }
                    }
                    Section("Sync") {
                        LabeledContent("Pending changes", value: String(model.pendingChanges))
                            .accessibilityIdentifier("syncPending")
                        if let date = model.lastSync {
                            LabeledContent("Last synced") { Text(date, style: .relative) }
                        }
                        if let message = model.syncError {
                            Text(message).font(.footnote).foregroundStyle(.secondary)
                        }
                        Button(model.syncing ? "Syncing…" : "Sync now", systemImage: "arrow.clockwise") {
                            Task { await model.synchronize() }
                        }
                        .disabled(model.syncing)
                        .accessibilityIdentifier("syncNow")
                    }
                }

                Section("Account") {
                    if let session = auth.session {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(session.user.name).font(.headline)
                            Text(session.user.email).font(.subheadline).foregroundStyle(.secondary)
                                .accessibilityIdentifier("accountEmail")
                        }
                    }
                    if auth.offline {
                        Label("Offline", systemImage: "wifi.slash").foregroundStyle(.secondary)
                    }
                    Button("Sign out", role: .destructive) { Task { await auth.signOut() } }
                        .accessibilityIdentifier("accountSignOut")
                }
            }
            .onChange(of: saveDestination) { _, location in ShareInbox.preferredLocation = location }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
