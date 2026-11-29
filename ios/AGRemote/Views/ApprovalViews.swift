import SwiftUI

/// 一張核准卡片：顯示 agy 想執行的動作，附「允許／拒絕」
struct ApprovalCard: View {
    @Environment(AppStore.self) private var store
    let approval: Approval
    let sessionTitle: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s3) {
            HStack(spacing: Theme.s2) {
                Image(systemName: "hand.raised.fill").foregroundStyle(Theme.warning).accessibilityHidden(true)
                Text(approval.tool == "run_command" ? "agy 想執行指令" : "agy 想使用 \(approval.tool)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.foreground)
                Spacer()
                Text(Date(timeIntervalSince1970: approval.createdAt), style: .relative)
                    .font(.caption)
                    .foregroundStyle(Theme.mutedForeground)
            }
            if let sessionTitle {
                Text(sessionTitle).font(.caption).foregroundStyle(Theme.mutedForeground)
            }
            Text(approval.summary)
                .font(.code)
                .foregroundStyle(Theme.foreground)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.s2)
                .background(Theme.background, in: RoundedRectangle(cornerRadius: 8))
            if !approval.cwd.isEmpty {
                Label(approval.cwd, systemImage: "folder")
                    .font(.caption)
                    .foregroundStyle(Theme.mutedForeground)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            HStack(spacing: Theme.s3) {
                Button(role: .destructive) { decide(false) } label: {
                    Text("拒絕").frame(maxWidth: .infinity, minHeight: Theme.minTap)
                }
                .buttonStyle(.bordered)
                .tint(Theme.destructive)

                Button { decide(true) } label: {
                    Text("允許")
                }
                .buttonStyle(PrimaryButtonStyle())
            }
            .disabled(busy)
        }
        .padding(Theme.s3)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.warning.opacity(0.6), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("核准請求：\(approval.summary)")
    }

    private func decide(_ allow: Bool) {
        busy = true
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        Task {
            await store.resolve(approval.id, allow: allow)
            busy = false
        }
    }
}

struct ApprovalsView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ConnectionBanner()
                ScrollView {
                    LazyVStack(spacing: Theme.s3) {
                        ForEach(store.sortedApprovals) { a in
                            ApprovalCard(approval: a, sessionTitle: store.sessions[a.sessionId]?.title)
                        }
                    }
                    .padding(Theme.s4)
                }
                .overlay {
                    if store.approvals.isEmpty {
                        ContentUnavailableView("沒有待核准的動作", systemImage: "checkmark.shield",
                                               description: Text("agy 需要執行指令時，會在這裡和通知中心出現。"))
                    }
                }
                .refreshable { await store.refreshAll() }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("待核准")
            .errorAlert()
        }
    }
}
