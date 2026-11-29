import SwiftUI

struct SessionListView: View {
    @Environment(AppStore.self) private var store
    @State private var showNew = false
    @State private var path: [String] = []
    @State private var pendingDelete: SessionSummary?

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                ConnectionBanner()
                List {
                    if !store.approvals.isEmpty {
                        Section {
                            ForEach(store.sortedApprovals) { a in
                                ApprovalCard(approval: a, sessionTitle: store.sessions[a.sessionId]?.title)
                                    .listRowBackground(Color.clear)
                                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                            }
                        } header: {
                            Text("等你核准").foregroundStyle(Theme.warning)
                        }
                    }
                    Section {
                        ForEach(store.sortedSessions) { s in
                            NavigationLink(value: s.id) { SessionRow(session: s) }
                                .listRowBackground(Theme.card)
                                .swipeActions {
                                    Button("刪除", role: .destructive) { pendingDelete = s }
                                }
                                .contextMenu {
                                    Button("刪除", systemImage: "trash", role: .destructive) { pendingDelete = s }
                                }
                        }
                    }
                }
                .scrollContentBackground(.hidden)
                .overlay {
                    if store.sessions.isEmpty && store.approvals.isEmpty {
                        ContentUnavailableView {
                            Label("還沒有工作階段", systemImage: "rectangle.stack.badge.plus")
                        } description: {
                            Text("點右上角的 ＋，選一個工作區，交代 agy 要做什麼。")
                        } actions: {
                            Button("新增工作階段") { showNew = true }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                }
                .refreshable { await store.refreshAll() }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("工作階段")
            .navigationDestination(for: String.self) { SessionDetailView(sessionId: $0) }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showNew = true } label: { Image(systemName: "plus") }
                        .accessibilityLabel("新增工作階段")
                }
            }
            .sheet(isPresented: $showNew) {
                NewSessionSheet { created in path.append(created.id) }
            }
            .confirmationDialog("刪除這個工作階段？", isPresented: Binding(
                get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
            ), titleVisibility: .visible, presenting: pendingDelete) { s in
                Button("刪除「\(s.title)」", role: .destructive) { Task { await store.delete(s.id) } }
            } message: { _ in
                Text("只會刪除手機上的紀錄與執行中的 agy，不會動到你的程式碼。")
            }
            .errorAlert()
        }
    }
}

struct SessionRow: View {
    let session: SessionSummary

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s1) {
            HStack(alignment: .firstTextBaseline) {
                Text(session.title)
                    .font(.headline)
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                Spacer(minLength: Theme.s2)
                StatusBadge(status: session.status)
            }
            HStack(spacing: Theme.s1) {
                Image(systemName: "folder").accessibilityHidden(true)
                Text(session.workspace)
                Text("·").accessibilityHidden(true)
                Text(session.updatedDate, format: .relative(presentation: .named))
            }
            .font(.caption)
            .foregroundStyle(Theme.mutedForeground)
            if !session.preview.isEmpty {
                Text(session.preview)
                    .font(.subheadline)
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, Theme.s1)
        .frame(minHeight: Theme.minTap)
    }
}

struct NewSessionSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var onCreated: (SessionSummary) -> Void

    @State private var workspace = ""
    @State private var title = ""
    @State private var model = ""
    @State private var prompt = ""
    @State private var busy = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if store.workspaces.isEmpty {
                        Text("伺服器設定檔裡沒有工作區，請在 config.toml 加上 [[workspaces]]。")
                            .foregroundStyle(Theme.mutedForeground)
                    } else {
                        Picker("工作區", selection: $workspace) {
                            ForEach(store.workspaces) { w in
                                Text(w.name).tag(w.name)
                            }
                        }
                    }
                } footer: {
                    if let w = store.workspaces.first(where: { $0.name == workspace }) {
                        Text(w.path).font(.code)
                    }
                }
                Section("要交代的事") {
                    TextField("例如：幫我把登入頁改成支援深色模式", text: $prompt, axis: .vertical)
                        .lineLimit(4...10)
                        .accessibilityLabel("第一個指令")
                }
                Section {
                    TextField("名稱（選填）", text: $title)
                    TextField("模型（選填，例如 gemini-3.1-pro）", text: $model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("進階")
                } footer: {
                    Text("模型留空會用電腦上 agy 的預設設定。")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("新增工作階段")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy {
                        ProgressView()
                    } else {
                        Button("開始") {
                            busy = true
                            Task {
                                let s = await store.createSession(workspace: workspace, title: title,
                                                                  model: model, prompt: prompt)
                                busy = false
                                if let s {
                                    dismiss()
                                    onCreated(s)
                                }
                            }
                        }
                        .disabled(workspace.isEmpty)
                    }
                }
            }
            .task {
                if store.workspaces.isEmpty { await store.refreshAll() }
                if workspace.isEmpty { workspace = store.workspaces.first?.name ?? "" }
            }
        }
        .presentationDetents([.large])
    }
}
