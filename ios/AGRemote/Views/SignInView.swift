import SwiftUI

struct SignInView: View {
    @Environment(AppStore.self) private var store
    @State private var busy = false
    @FocusState private var urlFocused: Bool

    var body: some View {
        @Bindable var store = store
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.s6) {
                VStack(alignment: .leading, spacing: Theme.s2) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.largeTitle)
                        .foregroundStyle(Theme.accent)
                        .accessibilityHidden(true)
                    Text("AG 遙控")
                        .font(.largeTitle.bold())
                        .foregroundStyle(Theme.foreground)
                    Text("用手機操作電腦上的 Google Antigravity。")
                        .foregroundStyle(Theme.mutedForeground)
                }
                .padding(.top, 48)

                VStack(alignment: .leading, spacing: Theme.s2) {
                    Text("橋接伺服器網址")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.foreground)
                    TextField("例如 my-mac.tail1234.ts.net", text: $store.serverURLString)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .submitLabel(.done)
                        .focused($urlFocused)
                        .padding(Theme.s3)
                        .frame(minHeight: Theme.minTap)
                        .background(Theme.muted, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityLabel("橋接伺服器網址")
                    Text("在電腦上執行 ag-bridge 後，用 Tailscale Serve 提供的 https 網址。沒寫 https:// 會自動補上。")
                        .font(.footnote)
                        .foregroundStyle(Theme.mutedForeground)
                }

                Button {
                    urlFocused = false
                    busy = true
                    Task {
                        await store.signInWithGoogle()
                        busy = false
                    }
                } label: {
                    HStack(spacing: Theme.s2) {
                        if busy {
                            ProgressView().tint(Theme.onAccent)
                        } else {
                            Image(systemName: "person.crop.circle.badge.checkmark").accessibilityHidden(true)
                        }
                        Text(busy ? "登入中…" : "使用 Google 帳號登入")
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(busy || store.serverURL == nil)

                if let err = store.lastError {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(Theme.destructive)
                        .accessibilityLabel("錯誤：\(err)")
                }
            }
            .padding(.horizontal, Theme.s6)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background.ignoresSafeArea())
    }
}
