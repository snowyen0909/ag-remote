import SwiftUI

/// 原生介面：由介面源從官方網頁抽出的資料畫成
struct NativeView: View {
    @EnvironmentObject private var model: ShellModel
    @State private var draft = ""
    @State private var sending = false
    @State private var showConversations = false
    @FocusState private var focused: Bool

    private var snap: SourceSnapshot { model.snapshot }

    var body: some View {
        VStack(spacing: 0) {
            header
            if let problem = model.sourceProblem, !snap.ready {
                IncompatibleBanner(lines: problem)
            }
            if !snap.ready {
                connecting
            } else {
                messages
                approvals
                composer
            }
        }
        .background(Palette.background)
        .sheet(isPresented: $showConversations) {
            ConversationsSheet().environmentObject(model)
        }
    }

    // MARK: 頂端

    private var header: some View {
        HStack(spacing: 8) {
            Button { showConversations = true } label: {
                Image(systemName: "list.bullet")
                    .frame(width: Palette.minTap, height: Palette.minTap)
            }
            .accessibilityLabel("對話列表")
            VStack(alignment: .leading, spacing: 1) {
                Text(activeTitle).font(.headline).foregroundStyle(Palette.foreground).lineLimit(1)
                HStack(spacing: 4) {
                    Circle().fill(statusColor).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(statusText).font(.caption).foregroundStyle(Palette.muted)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer()
            Button { model.globalAction("newConversation") } label: {
                Image(systemName: "square.and.pencil")
                    .frame(width: Palette.minTap, height: Palette.minTap)
            }
            .accessibilityLabel("新對話")
        }
        .foregroundStyle(Palette.foreground)
        .padding(.horizontal, 6)
        .background(Palette.bar)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border.opacity(0.5)).frame(height: 0.5) }
    }

    private var activeTitle: String {
        if let c = snap.conversations.first(where: { $0.flag("active") }), !c["title"].isEmpty { return c["title"] }
        return snap.state["instance"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? "Antigravity"
    }

    private var statusText: String {
        if !model.sourceConnected { return "連線中" }
        if !snap.approvals.isEmpty { return "等你核准" }
        if snap.isBusy { return "代理工作中" }
        return snap.ready ? "待命" : "載入中"
    }

    private var statusColor: Color {
        if !snap.approvals.isEmpty { return Palette.warning }
        if snap.isBusy { return Palette.accent }
        return Palette.muted
    }

    private var connecting: some View {
        VStack(spacing: 14) {
            Spacer()
            ProgressView().tint(Palette.accent)
            Text(model.sourceConnected ? "正在讀取官方介面…" : "正在連線到你的電腦…")
                .foregroundStyle(Palette.muted)
            Text("第一次使用請先到「網頁」分頁登入 Google 帳號。")
                .font(.footnote)
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }

    // MARK: 訊息

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if snap.messages.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "sparkles").font(.largeTitle).foregroundStyle(Palette.accent)
                                .accessibilityHidden(true)
                            Text(snap.state["greeting"]?.string.flatMap { $0.isEmpty ? nil : $0 } ?? "想讓代理做什麼？")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(Palette.foreground)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                    }
                    ForEach(snap.messages) { m in
                        MessageRow(item: m).id(m.id)
                    }
                    if snap.isBusy {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("代理工作中…").font(.footnote).foregroundStyle(Palette.muted)
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: snap.messages.count) { _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    // MARK: 核准

    @ViewBuilder private var approvals: some View {
        if !snap.approvals.isEmpty {
            VStack(spacing: 8) {
                ForEach(snap.approvals) { a in
                    ApprovalRow(item: a) { action in model.perform(action, on: a, in: "approvals") }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    // MARK: 輸入列

    private var composer: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("交代代理下一步…", text: $draft, axis: .vertical)
                .lineLimit(1...6)
                .focused($focused)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(minHeight: Palette.minTap)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 22))
                .accessibilityLabel("訊息")
            if snap.isBusy && snap.composer.canStop {
                Button { model.stopAgent() } label: {
                    Image(systemName: "stop.fill")
                        .foregroundStyle(Palette.foreground)
                        .frame(width: Palette.minTap, height: Palette.minTap)
                        .background(Palette.destructive, in: Circle())
                }
                .accessibilityLabel("停止代理")
            }
            Button(action: send) {
                Group {
                    if sending { ProgressView().tint(Palette.background) }
                    else { Image(systemName: "arrow.up").font(.body.weight(.bold)) }
                }
                .foregroundStyle(Palette.background)
                .frame(width: Palette.minTap, height: Palette.minTap)
                .background(Palette.accent.opacity(canSend ? 1 : 0.35), in: Circle())
            }
            .disabled(!canSend)
            .accessibilityLabel("傳送")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Palette.bar)
    }

    private var canSend: Bool {
        !sending && snap.composer.present && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        sending = true
        Task {
            if await model.send(text) { draft = "" }
            sending = false
        }
    }
}

// MARK: - 元件

struct MessageRow: View {
    let item: SourceItem

    private var role: String {
        let r = (item["role"] + " " + item["kind"]).lowercased()
        if r.contains("user") || r.contains("human") { return "user" }
        if r.contains("tool") || !item["tool"].isEmpty { return "tool" }
        return "agent"
    }

    var body: some View {
        switch role {
        case "user":
            HStack {
                Spacer(minLength: 48)
                Text(item["text"])
                    .foregroundStyle(Palette.background)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(Palette.accent, in: RoundedRectangle(cornerRadius: 18))
                    .textSelection(.enabled)
            }
            .accessibilityLabel("你：\(item["text"])")
        case "tool":
            VStack(alignment: .leading, spacing: 4) {
                Label(item["tool"].isEmpty ? "工具" : item["tool"], systemImage: "terminal")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Palette.muted)
                Text(item["text"])
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(Palette.foreground)
                    .lineLimit(8)
                    .textSelection(.enabled)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.border.opacity(0.5), lineWidth: 0.5))
        default:
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "sparkles").foregroundStyle(Palette.accent).frame(width: 22)
                    .accessibilityHidden(true)
                Text(markdown(item["text"]))
                    .foregroundStyle(Palette.foreground)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func markdown(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
    }
}

struct ApprovalRow: View {
    let item: SourceItem
    let act: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(item["title"].isEmpty ? "代理需要你核准" : item["title"], systemImage: "hand.raised.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Palette.warning)
            let detail = item["text"]
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(Palette.foreground)
                    .lineLimit(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                    .textSelection(.enabled)
            }
            HStack(spacing: 10) {
                if item.can("deny") {
                    Button { act("deny") } label: {
                        Text("拒絕").frame(maxWidth: .infinity, minHeight: Palette.minTap)
                    }
                    .buttonStyle(.bordered)
                    .tint(Palette.destructive)
                }
                if item.can("allow") {
                    Button { act("allow") } label: {
                        Text("允許").font(.body.weight(.semibold))
                            .foregroundStyle(Palette.background)
                            .frame(maxWidth: .infinity, minHeight: Palette.minTap)
                            .background(Palette.accent, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
        }
        .padding(12)
        .background(Palette.bar, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.warning.opacity(0.6), lineWidth: 1))
        .accessibilityElement(children: .contain)
    }
}

struct ConversationsSheet: View {
    @EnvironmentObject private var model: ShellModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if model.snapshot.conversations.isEmpty {
                    Text("介面源目前抓不到對話列表。官方網頁的側邊欄可能是收起來的：可以按下面的「打開側邊欄」，或到「網頁」分頁切換對話。")
                        .font(.footnote)
                        .foregroundStyle(Palette.muted)
                    Button("打開側邊欄") { model.globalAction("toggleSidebar") }
                        .frame(minHeight: Palette.minTap)
                }
                ForEach(model.snapshot.conversations) { c in
                    Button {
                        model.perform("open", on: c, in: "conversations")
                        dismiss()
                    } label: {
                        HStack {
                            Text(c["title"].isEmpty ? "（未命名）" : c["title"])
                                .foregroundStyle(Palette.foreground)
                                .lineLimit(2)
                            Spacer()
                            if c.flag("active") {
                                Image(systemName: "checkmark").foregroundStyle(Palette.accent)
                                    .accessibilityLabel("目前的對話")
                            }
                        }
                        .frame(minHeight: Palette.minTap)
                    }
                    .disabled(!c.can("open"))
                }
            }
            .navigationTitle("對話")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("關閉") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        model.globalAction("newConversation")
                        dismiss()
                    } label: { Image(systemName: "square.and.pencil") }
                    .accessibilityLabel("新對話")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct IncompatibleBanner: View {
    let lines: [String]
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { expanded.toggle() } label: {
                HStack {
                    Label("介面源和官方網頁對不上，建議先用「網頁」分頁", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote.weight(.semibold))
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").accessibilityHidden(true)
                }
                .foregroundStyle(Palette.warning)
                .frame(minHeight: Palette.minTap)
            }
            if expanded {
                ForEach(lines, id: \.self) { Text($0).font(.caption.monospaced()).foregroundStyle(Palette.muted) }
                Text("到「設定 → 介面源除錯」擷取網頁結構，或更新介面源。")
                    .font(.caption)
                    .foregroundStyle(Palette.muted)
            }
        }
        .padding(.horizontal, 14)
        .background(Palette.warning.opacity(0.12))
    }
}
