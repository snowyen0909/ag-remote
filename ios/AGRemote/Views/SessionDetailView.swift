import SwiftUI

struct SessionDetailView: View {
    @Environment(AppStore.self) private var store
    let sessionId: String

    @State private var draft = ""
    @State private var sending = false
    @FocusState private var inputFocused: Bool

    private var session: SessionSummary? { store.sessions[sessionId] }
    private var items: [SessionItem] { store.items[sessionId] ?? [] }
    private var busy: Bool { session?.status.isBusy ?? false }

    var body: some View {
        VStack(spacing: 0) {
            ConnectionBanner()
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: Theme.s3) {
                        ForEach(items) { item in
                            ItemView(item: item).id(item.id)
                        }
                        ForEach(store.approvals(for: sessionId)) { a in
                            ApprovalCard(approval: a, sessionTitle: nil).id("approval-\(a.id)")
                        }
                        if busy {
                            HStack(spacing: Theme.s2) {
                                ProgressView().controlSize(.small)
                                Text(session?.status == .waitingApproval ? "等你核准中…" : "agy 正在工作…")
                                    .font(.footnote)
                                    .foregroundStyle(Theme.mutedForeground)
                            }
                            .id("busy")
                            .accessibilityElement(children: .combine)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }
                    .padding(Theme.s4)
                }
                .scrollDismissesKeyboard(.interactively)
                .defaultScrollAnchor(.bottom)
                .onChange(of: items.last?.seq) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
                .onChange(of: store.approvals(for: sessionId).count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            composer
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(session?.title ?? "工作階段")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(session?.title ?? "").font(.headline).lineLimit(1)
                    if let s = session {
                        Text("\(s.workspace) · \(s.status.label)")
                            .font(.caption2)
                            .foregroundStyle(Theme.color(for: s.status))
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .task { await store.loadItems(sessionId) }
        .errorAlert()
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: Theme.s2) {
            TextField(busy ? "agy 執行中，可以先中斷…" : "交代 agy 下一步…", text: $draft, axis: .vertical)
                .lineLimit(1...6)
                .focused($inputFocused)
                .padding(.horizontal, Theme.s3)
                .padding(.vertical, 10)
                .frame(minHeight: Theme.minTap)
                .background(Theme.muted, in: RoundedRectangle(cornerRadius: 22))
                .disabled(busy)
                .accessibilityLabel("訊息")

            if busy {
                Button {
                    Task { await store.interrupt(sessionId) }
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.body.weight(.bold))
                        .foregroundStyle(Theme.foreground)
                        .frame(width: Theme.minTap, height: Theme.minTap)
                        .background(Theme.destructive, in: Circle())
                }
                .accessibilityLabel("中斷 agy")
            } else {
                Button(action: send) {
                    Group {
                        if sending {
                            ProgressView().tint(Theme.onAccent)
                        } else {
                            Image(systemName: "arrow.up").font(.body.weight(.bold))
                        }
                    }
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: Theme.minTap, height: Theme.minTap)
                    .background(Theme.accent.opacity(canSend ? 1 : 0.35), in: Circle())
                }
                .disabled(!canSend)
                .accessibilityLabel("送出")
            }
        }
        .padding(.horizontal, Theme.s3)
        .padding(.vertical, Theme.s2)
        .background(Theme.primary.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Divider().overlay(Theme.border) }
    }

    private var canSend: Bool {
        !sending && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        sending = true
        Task {
            if await store.send(sessionId, text: text) { draft = "" }
            sending = false
        }
    }
}

// MARK: - 各種項目

struct ItemView: View {
    let item: SessionItem

    var body: some View {
        switch item.kind {
        case .user: UserBubble(text: item.text)
        case .agent: AgentMessage(item: item)
        case .tool: ToolCard(item: item)
        case .error: ErrorRow(text: item.text)
        case .unknown: EmptyView()
        }
    }
}

struct UserBubble: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: 48)
            Text(text)
                .foregroundStyle(Theme.onAccent)
                .padding(.horizontal, Theme.s3)
                .padding(.vertical, 10)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 18))
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("你說：\(text)")
    }
}

struct AgentMessage: View {
    let item: SessionItem

    private var rendered: AttributedString {
        (try? AttributedString(markdown: item.text,
                               options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(item.text)
    }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.s2) {
            Image(systemName: "sparkles")
                .foregroundStyle(Theme.accent)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.s1) {
                if item.text.isEmpty && item.isActive {
                    Text("思考中…").foregroundStyle(Theme.mutedForeground)
                } else {
                    Text(rendered)
                        .foregroundStyle(Theme.foreground)
                        .textSelection(.enabled)
                        .lineSpacing(4)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("agy：\(item.text)")
    }
}

struct ToolCard: View {
    let item: SessionItem
    @State private var expanded = false

    private var title: String {
        switch item.toolName ?? "" {
        case "run_command": return "執行指令"
        case "view_file", "read_file": return "讀取檔案"
        case "write_to_file", "write_file": return "寫入檔案"
        case "replace_file_content", "edit_file": return "修改檔案"
        case "list_dir": return "列出資料夾"
        case "grep_search", "find_by_name": return "搜尋"
        case "read_url_content", "search_web": return "上網查詢"
        default: return item.toolName ?? "工具"
        }
    }

    private var command: String? {
        if case .object(let o) = item.params {
            for k in ["CommandLine", "command", "TargetFile", "AbsolutePath", "path", "Query"] {
                if case .string(let v) = o[k] { return v }
            }
        }
        return nil
    }

    private var stateIcon: (String, Color) {
        if item.error != nil { return ("xmark.octagon.fill", Theme.destructive) }
        if item.isActive { return ("circle.dotted", Theme.warning) }
        return ("checkmark.circle.fill", Theme.accent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s2) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack(spacing: Theme.s2) {
                    Image(systemName: stateIcon.0).foregroundStyle(stateIcon.1).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.foreground)
                        if let command {
                            Text(command).font(.code).foregroundStyle(Theme.mutedForeground)
                                .lineLimit(expanded ? nil : 1)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.down")
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                        .foregroundStyle(Theme.mutedForeground)
                        .accessibilityHidden(true)
                }
                .frame(minHeight: Theme.minTap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title)\(command.map { "：\($0)" } ?? "")")
            .accessibilityValue(item.error != nil ? "失敗" : (item.isActive ? "執行中" : "完成"))
            .accessibilityHint(expanded ? "收合細節" : "展開細節")

            if let err = item.error {
                Text(err).font(.code).foregroundStyle(Theme.destructive).textSelection(.enabled)
            }
            if expanded {
                if let p = item.params {
                    CodeBlock(title: "參數", text: p.pretty)
                }
                if let out = item.output, !out.isEmpty {
                    CodeBlock(title: "輸出", text: out)
                }
            }
        }
        .card()
    }
}

struct CodeBlock: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s1) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Theme.mutedForeground)
            ScrollView(.horizontal) {
                Text(text)
                    .font(.code)
                    .foregroundStyle(Theme.foreground)
                    .textSelection(.enabled)
                    .padding(Theme.s2)
            }
            .frame(maxHeight: 280)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

struct ErrorRow: View {
    let text: String

    var body: some View {
        Label {
            Text(text).font(.footnote).textSelection(.enabled)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
        }
        .foregroundStyle(Theme.destructive)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.s3)
        .background(Theme.destructive.opacity(0.12), in: RoundedRectangle(cornerRadius: Theme.radius))
        .accessibilityLabel("錯誤：\(text)")
    }
}
