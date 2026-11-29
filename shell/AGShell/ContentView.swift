import SwiftUI
import WebKit

struct ContentView: View {
    @EnvironmentObject private var model: ShellModel
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ZStack(alignment: .top) {
                WebViewHost(webView: model.webView)
                    .ignoresSafeArea(.container, edges: .bottom)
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
        .background(Palette.background.ignoresSafeArea())
        .sheet(isPresented: $showSettings) { SettingsView().environmentObject(model) }
        .fullScreenCover(isPresented: Binding(
            get: { model.popup != nil },
            set: { if !$0 { model.closePopup() } }
        )) {
            if let popup = model.popup {
                PopupView(webView: popup) { model.closePopup() }
            }
        }
    }

    private var topBar: some View {
        HStack(spacing: 4) {
            barButton("chevron.backward", label: "上一頁") { model.goBack() }
                .disabled(!model.canGoBack)
                .opacity(model.canGoBack ? 1 : 0.35)
            barButton("house", label: "回首頁") { model.goHome() }
            Spacer()
            VStack(spacing: 0) {
                Text("AG 遙控").font(.subheadline.weight(.semibold)).foregroundStyle(Palette.foreground)
                if !model.currentHost.isEmpty && model.currentHost != ShellModel.home.host {
                    Text(model.currentHost).font(.caption2).foregroundStyle(Palette.muted).lineLimit(1)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer()
            barButton("arrow.clockwise", label: "重新整理") { model.reload() }
            barButton("gearshape", label: "設定") { showSettings = true }
        }
        .padding(.horizontal, 4)
        .background(Palette.bar.ignoresSafeArea(edges: .top))
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.border.opacity(0.6)).frame(height: 0.5) }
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
