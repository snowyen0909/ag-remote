import SwiftUI
import WebKit

enum ShellMode: String { case safari, native, web }

struct ContentView: View {
    @EnvironmentObject private var model: ShellModel
    @State private var showSettings = false
    @AppStorage("shellMode2") private var mode: ShellMode = .safari

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                // 官方網頁一直留在畫面上（原生模式時被蓋住），這樣網頁裡的程式不會被系統暫停
                VStack(spacing: 0) {
                    webTopBar
                    ZStack(alignment: .top) {
                        WebViewHost(webView: model.webView)
                        if model.isLoading && model.progress < 1 {
                            ProgressView(value: model.progress)
                                .progressViewStyle(.linear)
                                .tint(Palette.accent)
                                .accessibilityLabel("載入中")
                        }
                        if let err = model.loadError {
                            ErrorOverlay(message: err) { model.reload() }
                        }
                    }
                }
                if mode == .native {
                    NativeView()
                        .transition(.opacity)
                }
                if mode == .safari {
                    SafariHomeView()
                        .transition(.opacity)
                }
            }
            modeBar
        }
        .background(Palette.background.ignoresSafeArea())
        .animation(.easeOut(duration: 0.2), value: mode)
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(model) }
        .fullScreenCover(isPresented: Binding(
            get: { model.popup != nil },
            set: { if !$0 { model.closePopup() } }
        )) {
            if let popup = model.popup {
                PopupView(webView: popup) { model.closePopup() }
            }
        }
        // 第一次還沒登入時，原生畫面沒東西可看，自動切到網頁讓使用者登入
        .onChange(of: model.currentHost) { host in
            if host.hasPrefix("accounts.") && mode == .native { mode = .web }
        }
    }

    private var webTopBar: some View {
        HStack(spacing: 4) {
            barButton("chevron.backward", label: "上一頁") { model.goBack() }
                .disabled(!model.canGoBack)
                .opacity(model.canGoBack ? 1 : 0.35)
            barButton("house", label: "回首頁") { model.goHome() }
            Spacer()
            Text("官方網頁").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.foreground)
            Spacer()
            barButton("arrow.clockwise", label: "重新整理") { model.reload() }
            Color.clear.frame(width: Palette.minTap, height: Palette.minTap)
        }
        .padding(.horizontal, 4)
        .background(Palette.bar)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border.opacity(0.6)).frame(height: 0.5) }
    }

    private var modeBar: some View {
        HStack(spacing: 0) {
            modeButton("Safari", icon: "safari", selected: mode == .safari, badge: 0) { mode = .safari }
            modeButton("App 內", icon: "bubble.left.and.text.bubble.right", selected: mode == .native,
                       badge: model.snapshot.approvals.count) { mode = .native }
            modeButton("網頁", icon: "globe", selected: mode == .web, badge: 0) { mode = .web }
            modeButton("設定", icon: "gearshape", selected: false, badge: 0) { showSettings = true }
        }
        .padding(.top, 4)
        .background(Palette.bar.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Palette.border.opacity(0.6)).frame(height: 0.5) }
    }

    private func modeButton(_ title: String, icon: String, selected: Bool, badge: Int,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: icon).font(.system(size: 19))
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text("\(badge)").font(.caption2.bold()).foregroundStyle(.white)
                                .padding(.horizontal, 5).background(Palette.destructive, in: Capsule())
                                .offset(x: 10, y: -6)
                        }
                    }
                Text(title).font(.caption2)
            }
            .foregroundStyle(selected ? Palette.accent : Palette.muted)
            .frame(maxWidth: .infinity, minHeight: Palette.minTap)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(badge > 0 ? "\(title)，\(badge) 個待核准" : title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func barButton(_ icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.body.weight(.medium))
                .foregroundStyle(Palette.foreground)
                .frame(width: Palette.minTap, height: Palette.minTap)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }
}

struct WebViewHost: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Google 登入等彈出視窗
struct PopupView: View {
    let webView: WKWebView
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            WebViewHost(webView: webView)
                .ignoresSafeArea(.container, edges: .bottom)
                .navigationTitle("登入")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("關閉", action: onClose)
                    }
                }
        }
    }
}

struct ErrorOverlay: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 44))
                .foregroundStyle(Palette.warning)
                .accessibilityHidden(true)
            Text("無法載入 Antigravity")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.foreground)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Palette.muted)
                .multilineTextAlignment(.center)
            Button(action: retry) {
                Text("重試")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Palette.background)
                    .frame(maxWidth: 240, minHeight: Palette.minTap)
                    .background(Palette.accent, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.background)
    }
}
