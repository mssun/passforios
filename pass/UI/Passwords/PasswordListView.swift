import passKit
import SwiftUI
import UserNotifications

/// One directory level of the password store. The root list owns the navigation destinations of the stack.
@MainActor
struct PasswordListView: View {
    @Binding var path: [PasswordTableEntry]
    var parent: PasswordTableEntry?
    var focusSearchOnAppear = false

    @Environment(\.openPassword) private var openPassword
    private let model = PassModel.shared
    @State private var isSearchPresented = false
    @State private var editorFolder: EditorRequest?
    @State private var keyRequest: KeyChoiceRequest?

    // The entity can be deleted while this list is on screen, so keep what the title needs.
    private let parentPath: String?
    private let parentTitle: String?

    private let prompts = PromptCenter.shared
    private let toasts = ToastCenter.shared

    private struct EditorRequest: Identifiable {
        let id = UUID()
        let folder: String
    }

    init(path: Binding<[PasswordTableEntry]>, parent: PasswordTableEntry? = nil, focusSearchOnAppear: Bool = false) {
        _path = path
        self.parent = parent
        self.focusSearchOnAppear = focusSearchOnAppear
        parentPath = parent?.passwordEntity.path
        parentTitle = parent?.title
    }

    var body: some View {
        @Bindable var model = model
        let sections = model.sections(parentPath: parentPath)
        let showTitles = PasswordTree.showSectionTitles(sectionCount: sections.count, isSearching: model.isSearching)
        List {
            ForEach(sections) { section in
                Section {
                    ForEach(section.entries, id: \.passwordEntity.path) { entry in
                        row(for: entry)
                    }
                } header: {
                    if showTitles {
                        Text(section.title)
                    }
                }
            }
            if parent == nil, !sections.isEmpty {
                Section {} footer: {
                    Text("LastSynced".localize() + ": " + model.lastSyncedText)
                }
            }
        }
        .overlay {
            if sections.isEmpty {
                emptyState
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(parent == nil ? .large : .inline)
        .searchable(text: $model.searchText, isPresented: $isSearchPresented, placement: .navigationBarDrawer(displayMode: .always))
        .searchScopes($model.searchScope) {
            if model.showFolders {
                ForEach(SearchBarScope.allCases, id: \.self) { scope in
                    Text(scope.localizedName).tag(scope)
                }
            }
        }
        .toolbar { toolbar }
        .modifier(RootDestinations(isRoot: parent == nil, path: $path))
        .sheet(item: $editorFolder) { request in
            PasswordEditorView(mode: .add, folder: request.folder)
        }
        .keyChoiceDialog($keyRequest)
        .onChange(of: isSearchPresented) { _, presented in
            if presented {
                model.beginSearch()
            }
        }
        .onChange(of: model.searchRequestToken) {
            if parent == nil || path.isEmpty {
                isSearchPresented = true
            }
        }
        // Like the old controller, leaving search behind once an entry is opened.
        .onChange(of: path.count) {
            model.searchText = ""
        }
        .onChange(of: model.revision) {
            if let parentPath, !model.folderExists(path: parentPath) {
                path.removeAll()
            }
        }
        .onAppear {
            if focusSearchOnAppear, parent == nil {
                isSearchPresented = true
            }
        }
        .task {
            if parent == nil {
                await Self.requestNotificationPermission()
            }
        }
    }

    private var title: String {
        if model.filter == .unsynced {
            return "Unsynced"
        }
        return parentTitle ?? "PasswordStore".localize()
    }

    // MARK: - Rows

    @ViewBuilder
    private func row(for entry: PasswordTableEntry) -> some View {
        if entry.isDir {
            NavigationLink(value: entry) {
                PasswordRow(entry: entry, hideImages: model.hideImages, subtitleMode: model.rowSubtitle)
            }
        } else {
            Button {
                open(entry)
            } label: {
                PasswordRow(entry: entry, hideImages: model.hideImages, subtitleMode: model.rowSubtitle)
            }
            .tint(.primary)
            .swipeActions(edge: .leading) {
                Button("CopyToPasteboard".localize(), systemImage: "doc.on.doc") {
                    Task { await copyPassword(of: entry) }
                }
                .tint(.blue)
            }
            .swipeActions(edge: .trailing) {
                Button("Delete".localize(), systemImage: "trash", role: .destructive) {
                    Task { await delete(entry) }
                }
            }
            .contextMenu {
                Button("CopyToPasteboard".localize(), systemImage: "doc.on.doc") {
                    Task { await copyPassword(of: entry) }
                }
            }
        }
    }

    private func open(_ entry: PasswordTableEntry) {
        guard Defaults.isYubiKeyEnabled || PGPAgent.shared.isPrepared else {
            Task { await prompts.present(.error("PgpKeyNotSet.".localize(), title: "CannotShowPassword".localize())) }
            return
        }
        if let openPassword {
            openPassword(entry)
        } else {
            path.append(entry)
        }
    }

    private func copyPassword(of entry: PasswordTableEntry, keyID: String? = nil) async {
        do {
            let password = try await model.decrypt(path: entry.passwordEntity.path, keyID: keyID)
            SecurePasteboard.shared.copy(textToCopy: password.password)
            toasts.success("PasswordCopiedToPasteboard.".localize())
        } catch {
            let result = await prompts.presentFailure(error, title: "CannotShowPassword".localize())
            if result == .selectKey {
                keyRequest = KeyChoiceRequest.make(onPick: { keyID in
                    Task { await copyPassword(of: entry, keyID: keyID) }
                }, onCancel: {})
            }
        }
    }

    private func delete(_ entry: PasswordTableEntry) async {
        let answer = await prompts.present(.confirm(title: "DeletePassword?".localize(), confirmTitle: "Delete".localize(), destructive: true))
        guard answer == .confirmed else {
            return
        }
        do {
            try model.delete(entry)
        } catch {
            await prompts.present(.error(error.localizedDescription))
        }
    }

    // MARK: - Chrome

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if (model.numberOfLocalCommits ?? 0) > 0 || model.filter == .unsynced {
                Menu {
                    Picker("Filter", selection: Binding(get: { model.filter }, set: { model.filter = $0 })) {
                        Text("All Passwords").tag(ListFilter.all)
                        Text("Unsynced Passwords").tag(ListFilter.unsynced)
                    }
                } label: {
                    Image(systemName: model.filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
            }
            if parent == nil {
                Button("ShowFolders".localize(), systemImage: model.showFolders ? "folder" : "list.bullet") {
                    Defaults.isShowFolderOn.toggle()
                    NotificationCenter.default.post(name: .passwordDisplaySettingChanged, object: nil)
                }
            }
        }
        if #available(iOS 26, *) {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            SyncButton(model: model)
            Button("CannotAddPassword".localize(), systemImage: "plus") {
                add()
            }
        }
    }

    private func add() {
        guard PGPAgent.shared.isPrepared, model.store.gitRepository != nil else {
            Task { await prompts.present(.error("MakeSurePgpAndGitProperlySet.".localize(), title: "CannotAddPassword".localize())) }
            return
        }
        editorFolder = EditorRequest(folder: parentPath ?? "")
    }

    @ViewBuilder
    private var emptyState: some View {
        if model.isSearching {
            ContentUnavailableView.search(text: model.searchText)
        } else if model.filter == .all {
            ContentUnavailableView {
                Label("PasswordStore".localize(), systemImage: "lock.rectangle.stack")
            } description: {
                Text("NoPasswordStore.".localize())
            } actions: {
                Button("Settings".localize()) {
                    SettingsModel.shared.open(.gitRepository)
                    model.selectedTab = .settings
                }
            }
        }
    }

    // Matches the old controller: ask for banner permission and register the OTP copy action.
    private static func requestNotificationPermission() async {
        let center = UNUserNotificationCenter.current()
        _ = try? await center.requestAuthorization(options: [.alert])
        let copyAction = UNNotificationAction(identifier: Globals.otpNotificationCopyAction, title: "CopyToPasteboard".localize(), options: [])
        let category = UNNotificationCategory(
            identifier: Globals.otpNotificationCategory,
            actions: [copyAction],
            intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: "",
            options: []
        )
        center.setNotificationCategories([category])
    }
}

private struct RootDestinations: ViewModifier {
    let isRoot: Bool
    @Binding var path: [PasswordTableEntry]

    func body(content: Content) -> some View {
        if isRoot {
            content.navigationDestination(for: PasswordTableEntry.self) { entry in
                if entry.isDir {
                    PasswordListView(path: $path, parent: entry)
                } else {
                    PasswordDetailView(entry: entry)
                }
            }
        } else {
            content
        }
    }
}
