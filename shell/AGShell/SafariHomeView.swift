import SwiftUI

/// 主要用法：在真正的 Safari 開啟官方網頁，由 AG 遙控 的 Safari 延伸功能翻譯、排版。
/// 這樣可以直接沿用你在 Safari 已經登入的 Google 帳號。
struct SafariHomeView: View {
    @AppStorage("safariSetupDone") private var setupDone = false
    @State private var showSteps = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "safari")
                        .font(.system(size: 44))
                        .foregroundStyle(Palette.accent)
                        .accessibilityHidden(true)
                    Text("用 Safari 操作 Antigravity")
                        .font(.title2.bold())
                        .foregroundStyle(Palette.foreground)
                    Text("在 Safari 開啟官方遠端控制，沿用你已經登入的 Google 帳號。AG 遙控 的延伸功能會把介面翻成中文、改成手機排版，核准請求會變成底部的大按鈕。")
                        .foregroundStyle(Palette.muted)
                }
                .padding(.top, 24)

                Button(action: openInSafari) {
                    Label("在 Safari 開啟 Antigravity", systemImage: "arrow.up.forward.app")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Palette.background)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Palette.accent, in: RoundedRectangle(cornerRadius: 14))
                }

                if !setupDone || showSteps {
                    setupCard
                } else {
                    Button("重新看一次延伸功能設定步驟") { showSteps = true }
                        .font(.subheadline)
                        .frame(minHeight: Palette.minTap)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("小提醒").font(.headline).foregroundStyle(Palette.foreground)
                    tip("bell.slash", "從主畫面打開的網頁 App 不會載入 Safari 延伸功能。要中文介面請用 Safari 分頁開啟；要官方推播則用 Safari 的「加入主畫面」。")
                    tip("character.bubble", "在 Safari 點網址列的「大小」按鈕 → AG 遙控，可以暫時關掉翻譯或核准面板。")
                    tip("iphone", "下方的「App 內」分頁是另一種用法：用 App 自己的瀏覽器開，需要在 App 裡另外登入一次。")
                }
                .padding(16)
                .background(Palette.bar, in: RoundedRectangle(cornerRadius: 16))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Palette.background)
    }

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("第一次使用：開啟 Safari 延伸功能")
                .font(.headline)
                .foregroundStyle(Palette.foreground)
            step(1, "打開 iPhone 的「設定」App → App → Safari → 延伸功能。")
            step(2, "點「AG 遙控」，把開關打開。")
            step(3, "在「權限」裡，把 antigravity.google.com 和 antigravity.static.usercontent.goog 設成「允許」。")
            step(4, "回到這裡，按「在 Safari 開啟 Antigravity」。第一次 Safari 可能會再問一次權限，選「一律允許」。")
            HStack(spacing: 10) {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: {
                    Text("打開設定").frame(maxWidth: .infinity, minHeight: Palette.minTap)
                }
                .buttonStyle(.bordered)
                Button {
                    setupDone = true
                    showSteps = false
                } label: {
                    Text("我設定好了").frame(maxWidth: .infinity, minHeight: Palette.minTap)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.accent)
            }
        }
        .padding(16)
        .background(Palette.bar, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Palette.accent.opacity(0.5), lineWidth: 1))
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.subheadline.bold())
                .foregroundStyle(Palette.background)
                .frame(width: 26, height: 26)
                .background(Palette.accent, in: Circle())
                .accessibilityHidden(true)
            Text(text).foregroundStyle(Palette.foreground)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("第 \(n) 步：\(text)")
    }

    private func tip(_ icon: String, _ text: String) -> some View {
        Label {
            Text(text).font(.subheadline).foregroundStyle(Palette.muted)
        } icon: {
            Image(systemName: icon).foregroundStyle(Palette.accent)
        }
    }

    /// 一定用 Safari 開（就算預設瀏覽器是 Chrome），延伸功能才會作用
    private func openInSafari() {
        let forced = URL(string: "x-safari-https://antigravity.google.com")!
        UIApplication.shared.open(forced) { ok in
            if !ok { UIApplication.shared.open(ShellModel.home) }
        }
    }
}
