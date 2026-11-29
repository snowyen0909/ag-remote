import Combine
import Foundation
import UIKit
import WebKit

/// 管理 WKWebView、翻譯設定與未翻譯字串
@MainActor
final class ShellModel: NSObject, ObservableObject {
    static let home = URL(string: "https://antigravity.google.com")!

    /// 這些網域在 App 內開啟（Antigravity 與 Google 登入），其他連結交給 Safari
    /// 實際的操作介面在 antigravity.static.usercontent.goog 的 iframe 裡
    static let inAppHosts = ["antigravity.google.com", "google.com", "gstatic.com",
                             "googleusercontent.com", "googleapis.com", "antigravity.google",
                             "usercontent.goog"]

    @Published var progress: Double = 0
    @Published var isLoading = false
    @Published var canGoBack = false
    @Published var currentHost = ""
    @Published var loadError: String?
    @Published var popup: WKWebView?
    @Published var missing: [String] = []

    // 介面源
    let sources = SourceStore()
    @Published var snapshot: SourceSnapshot = .empty
    @Published var sourceProblem: [String]?      // 介面源和網頁對不上時的說明
    @Published var inspectDump: String?          // 介面源除錯：網頁結構
    @Published var sourceConnected = false       // 引擎已在官方框架內啟動
    private var sourceFrame: WKFrameInfo?
    private var sourceSub: AnyCancellable?
    private let sourceWorld = WKContentWorld.world(name: "agsource")

    @Published var translationEnabled: Bool {
        didSet {
            UserDefaults.standard.set(translationEnabled, forKey: Keys.translate)
            webView.evaluateJavaScript("window.__agshellSetEnabled && window.__agshellSetEnabled(\(translationEnabled))")
        }
    }

    /// 使用者自己加的翻譯（JSON 物件：{"English": "中文"}）
    @Published var customDictJSON: String {
        didSet { UserDefaults.standard.set(customDictJSON, forKey: Keys.custom) }
    }

    private enum Keys {
        static let translate = "translationEnabled"
        static let missing = "missingStrings"
        static let custom = "customDict"
    }

    private(set) var webView: WKWebView!
    private var observations: [NSKeyValueObservation] = []

    override init() {
        translationEnabled = UserDefaults.standard.object(forKey: Keys.translate) as? Bool ?? true
        customDictJSON = UserDefaults.standard.string(forKey: Keys.custom) ?? "{\n  \n}"
        missing = UserDefaults.standard.stringArray(forKey: Keys.missing) ?? []
        super.init()
        // 介面源資訊變更時，讓畫面跟著更新
        sourceSub = sources.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
        webView = makeWebView()
        webView.load(URLRequest(url: Self.home))
        Task {
            if await sources.autoUpdate() { reloadSource() }
        }
    }

    // MARK: - WebView

    private func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()  // 登入狀態會保留
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        installScripts(into: config.userContentController)
        config.userContentController.add(WeakScriptHandler(self), name: "agshell")
        config.userContentController.add(WeakScriptHandler(self), contentWorld: sourceWorld, name: "agsource")

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.allowsBackForwardNavigationGestures = true
        wv.isOpaque = false
        wv.backgroundColor = UIColor(red: 15 / 255, green: 23 / 255, blue: 42 / 255, alpha: 1)
        wv.scrollView.backgroundColor = wv.backgroundColor
        wv.scrollView.keyboardDismissMode = .interactive
        if #available(iOS 16.4, *) { wv.isInspectable = true }  // 可用 Mac 的 Safari 網頁檢閱器除錯

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(pullToRefresh(_:)), for: .valueChanged)
        wv.scrollView.refreshControl = refresh

        observations = [
            wv.observe(\.estimatedProgress) { [weak self] v, _ in
                Task { @MainActor in self?.progress = v.estimatedProgress }
            },
            wv.observe(\.isLoading) { [weak self] v, _ in
                Task { @MainActor in self?.isLoading = v.isLoading }
            },
            wv.observe(\.canGoBack) { [weak self] v, _ in
                Task { @MainActor in self?.canGoBack = v.canGoBack }
            },
            wv.observe(\.url) { [weak self] v, _ in
                Task { @MainActor in self?.currentHost = v.url?.host ?? "" }
            },
        ]
        return wv
    }

    private func installScripts(into ucc: WKUserContentController) {
        ucc.removeAllUserScripts()
        let bootstrap = "window.__AGSHELL = \(configJSON());"
        ucc.addUserScript(WKUserScript(source: bootstrap, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        for name in ["translate", "mobile"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "js"),
               let src = try? String(contentsOf: url, encoding: .utf8) {
                ucc.addUserScript(WKUserScript(source: src, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
            }
        }
        // 介面源引擎跑在獨立的 content world，不會和官方網頁自己的程式互相干擾
        ucc.addUserScript(WKUserScript(source: "window.__AGSOURCE_RULES = \(sources.json);",
                                       injectionTime: .atDocumentStart, forMainFrameOnly: false, in: sourceWorld))
        if let url = Bundle.main.url(forResource: "agsource", withExtension: "js"),
           let src = try? String(contentsOf: url, encoding: .utf8) {
            ucc.addUserScript(WKUserScript(source: src, injectionTime: .atDocumentEnd,
                                           forMainFrameOnly: false, in: sourceWorld))
        }
    }

    // MARK: - 介面源

    /// 換了介面源之後重新注入並重新載入
    func reloadSource() {
        snapshot = .empty
        sourceProblem = nil
        sourceConnected = false
        sourceFrame = nil
        installScripts(into: webView.configuration.userContentController)
        webView.reload()
    }

    /// 呼叫框架裡的引擎：window.__agsource.run(cmd)
    @discardableResult
    func run(_ cmd: [String: Any]) async -> [String: Any]? {
        guard let frame = sourceFrame else { return nil }
        do {
            let result = try await webView.callAsyncJavaScript(
                "return window.__agsource ? window.__agsource.run(cmd) : null",
                arguments: ["cmd": cmd], in: frame, contentWorld: sourceWorld)
            return result as? [String: Any]
        } catch {
            return nil
        }
    }

    func perform(_ action: String, on item: SourceItem, in list: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task { await run(["type": "itemAction", "list": list, "id": item.id, "index": item.index, "action": action]) }
    }

    func send(_ text: String) async -> Bool {
        let r = await run(["type": "send", "text": text])
        return (r?["ok"] as? Bool) == true
    }

    func stopAgent() { Task { await run(["type": "stop"]) } }

    func globalAction(_ name: String) { Task { await run(["type": "global", "action": name]) } }

    func inspect() async {
        inspectDump = nil
        if let r = await run(["type": "inspect"]), let dump = r["dump"] as? String {
            inspectDump = dump
        } else {
            inspectDump = "還沒有連上官方介面的框架。請先確認「網頁」分頁已經顯示出 Antigravity 的畫面。"
        }
    }

    fileprivate func receiveSource(_ body: Any, frame: WKFrameInfo) {
        guard let msg = body as? [String: Any], let type = msg["type"] as? String else { return }
        switch type {
        case "hello":
            sourceFrame = frame
            sourceConnected = true
            sourceProblem = nil
        case "snapshot":
            sourceFrame = frame
            sourceConnected = true
            guard let data = try? JSONSerialization.data(withJSONObject: msg),
                  let snap = try? JSONDecoder().decode(SourceSnapshot.self, from: data) else { return }
            snapshot = snap
            if snap.ready { sourceProblem = nil }
        case "incompatible":
            let missing = msg["missing"] as? [String] ?? []
            let notes = msg["notes"] as? [String] ?? []
            sourceProblem = missing + notes
        case "inspect":
            inspectDump = msg["dump"] as? String
        default:
            break
        }
    }

    /// 內建字典 + 使用者自訂字典
    private func configJSON() -> String {
        var dict: [String: String] = [:]
        var patterns: [[String]] = []
        // 先載入社群字典（yiheng8023/antigravity-chinese，MIT），再用 AG 遙控 自己的翻譯覆蓋
        for name in ["zh-Hant.community", "zh-Hant"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            dict.merge(obj["dict"] as? [String: String] ?? [:]) { _, new in new }
            // 自己的規則放前面，優先比對
            patterns = (obj["patterns"] as? [[String]] ?? []) + patterns
        }
        if let custom = Self.parseCustom(customDictJSON) {
            dict.merge(custom) { _, new in new }
        }
        let payload: [String: Any] = ["dict": dict, "patterns": patterns, "enabled": translationEnabled]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }

    static func parseCustom(_ text: String) -> [String: String]? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj.compactMapValues { $0 as? String }
    }

    /// 自訂翻譯改完後重新注入並重新整理
    func applyCustomDictionary() {
        installScripts(into: webView.configuration.userContentController)
        webView.reload()
    }

    // MARK: - 操作

    func goHome() { webView.load(URLRequest(url: Self.home)) }
    func goBack() { webView.goBack() }
    func reload() {
        loadError = nil
        if webView.url == nil { goHome() } else { webView.reload() }
    }

    @objc private func pullToRefresh(_ sender: UIRefreshControl) {
        reload()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { sender.endRefreshing() }
    }

    func closePopup() {
        popup?.stopLoading()
        popup = nil
    }

    func clearMissing() {
        missing = []
        UserDefaults.standard.removeObject(forKey: Keys.missing)
    }

    /// 清除登入狀態與快取
    func clearWebsiteData() async {
        let store = WKWebsiteDataStore.default()
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        goHome()
    }

    fileprivate func receive(_ body: Any) {
        guard let msg = body as? [String: Any], msg["type"] as? String == "missing",
              let strings = msg["strings"] as? [String] else { return }
        var set = Set(missing)
        for s in strings where !set.contains(s) {
            missing.append(s)
            set.insert(s)
        }
        if missing.count > 500 { missing.removeFirst(missing.count - 500) }
        UserDefaults.standard.set(missing, forKey: Keys.missing)
    }

    static func isInApp(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return true }
        if ["about", "blob", "data", "javascript"].contains(scheme) { return true }
        guard scheme == "https" || scheme == "http", let host = url.host?.lowercased() else { return false }
        return inAppHosts.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

// MARK: - 導覽

extension ShellModel: WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async
        -> WKNavigationActionPolicy {
        // iframe 內的載入一律放行，只有主畫面跳到外部網站才交給 Safari
        if navigationAction.targetFrame?.isMainFrame == false { return .allow }
        guard let url = navigationAction.request.url, !Self.isInApp(url) else { return .allow }
        await UIApplication.shared.open(url)  // 外部連結、mailto、tel 等交給系統
        return .cancel
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if webView == self.webView { loadError = nil }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        showError(error, in: webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        showError(error, in: webView)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()  // 記憶體不足被系統回收時自動重新載入
    }

    private func showError(_ error: Error, in webView: WKWebView) {
        let ns = error as NSError
        if ns.code == NSURLErrorCancelled || ns.code == 102 { return }  // 102：被我們自己取消的導覽
        guard webView == self.webView else { return }
        loadError = ns.code == NSURLErrorNotConnectedToInternet ? "目前沒有網路連線" : error.localizedDescription
    }
}

// MARK: - 彈出視窗與對話框

extension ShellModel: WKUIDelegate {
    /// Google 登入常用 window.open 開彈窗，這裡開一個疊在上面的網頁視窗
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, !Self.isInApp(url) {
            UIApplication.shared.open(url)
            return nil
        }
        let child = WKWebView(frame: .zero, configuration: configuration)
        child.navigationDelegate = self
        child.uiDelegate = self
        if #available(iOS 16.4, *) { child.isInspectable = true }
        popup = child
        return child
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView == popup { popup = nil }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        _ = await present(message: message, buttons: [("好", .default, true)])
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await present(message: message, buttons: [("取消", .cancel, false), ("確定", .default, true)])
    }

    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        .prompt
    }

    /// 顯示系統對話框，回傳使用者按的按鈕對應的值
    private func present(message: String, buttons: [(String, UIAlertAction.Style, Bool)]) async -> Bool {
        guard let root = Self.topViewController() else { return buttons.last?.2 ?? false }
        return await withCheckedContinuation { cont in
            let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            for (title, style, value) in buttons {
                alert.addAction(UIAlertAction(title: title, style: style) { _ in cont.resume(returning: value) })
            }
            root.present(alert, animated: true)
        }
    }

    static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var vc = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let p = vc?.presentedViewController { vc = p }
        return vc
    }
}

/// 避免 WKUserContentController 強引用造成循環
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var model: ShellModel?
    init(_ model: ShellModel) { self.model = model }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let body = message.body
        let frame = message.frameInfo
        let name = message.name
        Task { @MainActor in
            if name == "agsource" { self.model?.receiveSource(body, frame: frame) }
            else { self.model?.receive(body) }
        }
    }
}
