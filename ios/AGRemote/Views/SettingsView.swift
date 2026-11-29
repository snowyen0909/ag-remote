import SwiftUI
import UserNotifications

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var notificationsAllowed: Bool?
    @State private var confirmSignOut = false

    var body: some View {
        NavigationStack {
            List {
                Section("帳號") {
                    LabeledContent("Google 帳號", value: store.email.isEmpty ? "—" : store.email)
                    Button("登出", role: .destructive) { confirmSignOut = true }
                        .frame(minHeight: Theme.minTap)
                }
                Section {
                    LabeledContent("網址", value: store.serverURL?.absoluteString ?? "—")
                    LabeledContent("狀態") {
                        Text(store.connection.label)
                            .foregroundStyle(store.connection == .connected ? Theme.accent : Theme.warning)
                    }
                    Button("重新連線") { Task { await store.start() } }
                        .frame(minHeight: Theme.minTap)
                } header: {
                    Text("橋接伺服器")
                } footer: {
                    Text("要換伺服器，請先登出再輸入新網址。")
                }
                Section {
                    LabeledContent("通知") {
                        switch notificationsAllowed {
                        case .some(true): Text("已開啟").foregroundStyle(Theme.accent)
                        case .some(false): Text("已關閉").foregroundStyle(Theme.warning)
                        case .none: ProgressView()
                        }
                    }
                    if notificationsAllowed == false {
                        Button("到系統設定開啟通知") {
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        }
                        .frame(minHeight: Theme.minTap)
                    }
                } header: {
                    Text("推播")
                } footer: {
                    Text("App 在背景時，核准請求和完成通知要靠推播。伺服器端需要設定 Apple 推播金鑰（見 README）。")
                }
                Section("關於") {
                    LabeledContent("版本", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    Link("說明文件", destination: URL(string: "https://antigravity.google/docs/cli/headless")!)
                        .frame(minHeight: Theme.minTap)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("設定")
            .task {
                let s = await UNUserNotificationCenter.current().notificationSettings()
                notificationsAllowed = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
            }
            .confirmationDialog("確定要登出？", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("登出", role: .destructive) { store.signOut() }
            }
        }
    }
}
