import SwiftUI

struct RootView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        Group {
            if store.isSignedIn {
                MainTabView()
            } else {
                SignInView()
            }
        }
        .background(Theme.background.ignoresSafeArea())
    }
}

struct MainTabView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        TabView {
            SessionListView()
                .tabItem { Label("工作階段", systemImage: "rectangle.stack") }
            ApprovalsView()
                .tabItem { Label("待核准", systemImage: "hand.raised") }
                .badge(store.approvals.count)
            SettingsView()
                .tabItem { Label("設定", systemImage: "gearshape") }
        }
    }
}

/// 頁面頂端的連線狀態列，只有在沒連上時顯示
struct ConnectionBanner: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        if store.connection != .connected {
            HStack(spacing: Theme.s2) {
                if store.connection == .connecting {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "wifi.exclamationmark").accessibilityHidden(true)
                }
                Text(store.connection.label).font(.footnote)
                Spacer()
                Button("重新連線") { Task { await store.start() } }
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: Theme.minTap)
            }
            .foregroundStyle(Theme.warning)
            .padding(.horizontal, Theme.s4)
            .background(Theme.warning.opacity(0.12))
        }
    }
}

/// 錯誤訊息提示
struct ErrorAlert: ViewModifier {
    @Environment(AppStore.self) private var store

    func body(content: Content) -> some View {
        content.alert("發生問題", isPresented: Binding(
            get: { store.lastError != nil },
            set: { if !$0 { store.lastError = nil } }
        )) {
            Button("好", role: .cancel) {}
        } message: {
            Text(store.lastError ?? "")
        }
    }
}

extension View {
    func errorAlert() -> some View { modifier(ErrorAlert()) }
}
