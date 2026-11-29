import Foundation
import GoogleSignIn
import Observation
import UIKit

enum ConnectionState: Equatable {
    case disconnected, connecting, connected
    case failed(String)

    var label: String {
        switch self {
        case .disconnected: return "未連線"
        case .connecting: return "連線中…"
        case .connected: return "已連線"
        case .failed(let m): return m
        }
    }
}

/// App 的全部狀態。所有畫面都從這裡讀資料。
@MainActor
@Observable
final class AppStore {
    static let shared = AppStore()

    // 設定
    var serverURLString: String = UserDefaults.standard.string(forKey: "serverURL") ?? "" {
        didSet { UserDefaults.standard.set(serverURLString, forKey: "serverURL") }
    }
    private(set) var token: String? = Keychain.load()
    private(set) var email: String = UserDefaults.standard.string(forKey: "email") ?? ""

    // 資料
    private(set) var sessions: [String: SessionSummary] = [:]
    private(set) var items: [String: [SessionItem]] = [:]
    private(set) var approvals: [String: Approval] = [:]
    private(set) var workspaces: [Workspace] = []
    private(set) var connection: ConnectionState = .disconnected
    var lastError: String?

    private var socket: URLSessionWebSocketTask?
    private var socketGeneration = 0
    private var reconnectDelay: Double = 1
    private var pendingDeviceToken: String?

    var isSignedIn: Bool { token != nil }

    var sortedSessions: [SessionSummary] {
        sessions.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    var sortedApprovals: [Approval] {
        approvals.values.sorted { $0.createdAt < $1.createdAt }
    }

    func approvals(for sessionId: String) -> [Approval] {
        sortedApprovals.filter { $0.sessionId == sessionId }
    }

    var serverURL: URL? {
        var s = serverURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        guard !s.isEmpty else { return nil }
        if !s.contains("://") { s = "https://" + s }
        guard let url = URL(string: s), url.host != nil else { return nil }
        return url
    }

    private var api: APIClient? {
        guard let serverURL else { return nil }
        return APIClient(baseURL: serverURL, token: token)
    }

    // MARK: - 登入

    func checkServer() async throws {
        guard let serverURL else { throw APIError(status: 0, message: "請輸入正確的伺服器網址") }
        try await APIClient(baseURL: serverURL, token: nil).health()
    }

    func signInWithGoogle() async {
        lastError = nil
        do {
            try await checkServer()
            guard let root = Self.rootViewController() else { return }
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: root)
            guard let idToken = result.user.idToken?.tokenString else {
                throw APIError(status: 0, message: "Google 沒有回傳身分憑證")
            }
            guard let api else { return }
            let login = try await api.login(idToken: idToken)
            token = login.token
            Keychain.save(login.token)
            email = login.user.email
            UserDefaults.standard.set(email, forKey: "email")
            await start()
        } catch let e as GIDSignInError where e.code == .canceled {
            // 使用者取消，不顯示錯誤
        } catch {
            lastError = error.localizedDescription
        }
    }

    func signOut() {
        GIDSignIn.sharedInstance.signOut()
        disconnect()
        token = nil
        Keychain.save(nil)
        sessions = [:]; items = [:]; approvals = [:]; workspaces = []
    }

    // MARK: - 連線

    func start() async {
        guard isSignedIn else { return }
        await refreshAll()
        connect()
        if let t = pendingDeviceToken { await registerDevice(t) }
    }

    func refreshAll() async {
        guard let api else { return }
        do {
            async let s = api.sessions()
            async let a = api.approvals()
            async let w = api.workspaces()
            let (ss, aa, ww) = try await (s, a, w)
            sessions = Dictionary(uniqueKeysWithValues: ss.map { ($0.id, $0) })
            approvals = Dictionary(uniqueKeysWithValues: aa.map { ($0.id, $0) })
            workspaces = ww
        } catch {
            handle(error)
        }
    }

    func connect() {
        guard let api, isSignedIn else { return }
        disconnect()
        socketGeneration += 1
        let gen = socketGeneration
        connection = .connecting
        let task = URLSession.shared.webSocketTask(with: api.streamRequest())
        socket = task
        task.resume()
        receive(task, gen)
    }

    func disconnect() {
        socketGeneration += 1
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        connection = .disconnected
    }

    private func receive(_ task: URLSessionWebSocketTask, _ gen: Int) {
        task.receive { [weak self] result in
            Task { @MainActor in
                guard let self, gen == self.socketGeneration else { return }
                switch result {
                case .success(let msg):
                    if case .string(let text) = msg, let data = text.data(using: .utf8),
                       let m = try? JSONDecoder().decode(StreamMessage.self, from: data) {
                        self.apply(m)
                    }
                    self.receive(task, gen)
                case .failure:
                    self.connection = .failed("連線中斷，重新連線中…")
                    self.scheduleReconnect(gen)
                }
            }
        }
    }

    private func scheduleReconnect(_ gen: Int) {
        let delay = reconnectDelay
        reconnectDelay = min(reconnectDelay * 2, 30)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            guard gen == self.socketGeneration, UIApplication.shared.applicationState == .active else { return }
            await self.refreshAll()
            self.connect()
        }
    }

    private func apply(_ m: StreamMessage) {
        switch m.type {
        case "hello":
            connection = .connected
            reconnectDelay = 1
            if let ss = m.sessions { sessions = Dictionary(uniqueKeysWithValues: ss.map { ($0.id, $0) }) }
            if let aa = m.approvals { approvals = Dictionary(uniqueKeysWithValues: aa.map { ($0.id, $0) }) }
            // 重新連上後補齊已開啟對話的內容
            for sid in items.keys { Task { await loadItems(sid) } }
        case "session":
            if let s = m.session { sessions[s.id] = s }
        case "session_deleted":
            if let sid = m.sessionId { sessions[sid] = nil; items[sid] = nil }
        case "item":
            if let sid = m.sessionId, let item = m.item, items[sid] != nil { upsert(item, in: sid) }
        case "approval":
            if let a = m.approval { approvals[a.id] = a }
        case "approval_resolved":
            if let id = m.id { approvals[id] = nil }
        default:
            break
        }
    }

    private func upsert(_ item: SessionItem, in sid: String) {
        var list = items[sid] ?? []
        if let idx = list.firstIndex(where: { $0.id == item.id }) {
            if list[idx].seq <= item.seq { list[idx] = item }
        } else {
            list.append(item)
        }
        items[sid] = list
    }

    // MARK: - 工作階段

    func loadItems(_ sid: String) async {
        guard let api else { return }
        let after = items[sid]?.map(\.seq).max() ?? 0
        do {
            let d = try await api.detail(sid, after: after)
            sessions[sid] = d.session
            if items[sid] == nil { items[sid] = [] }
            for it in d.items { upsert(it, in: sid) }
        } catch {
            handle(error)
        }
    }

    func createSession(workspace: String, title: String, model: String, prompt: String) async -> SessionSummary? {
        guard let api else { return nil }
        do {
            let s = try await api.createSession(workspace: workspace, title: title, model: model, prompt: prompt)
            sessions[s.id] = s
            items[s.id] = items[s.id] ?? []
            return s
        } catch {
            handle(error)
            return nil
        }
    }

    func send(_ sid: String, text: String) async -> Bool {
        guard let api else { return false }
        do {
            try await api.send(sid, text: text)
            return true
        } catch {
            handle(error)
            return false
        }
    }

    func interrupt(_ sid: String) async {
        do { try await api?.interrupt(sid) } catch { handle(error) }
    }

    func delete(_ sid: String) async {
        do {
            try await api?.deleteSession(sid)
            sessions[sid] = nil
            items[sid] = nil
        } catch { handle(error) }
    }

    func resolve(_ approvalId: String, allow: Bool) async {
        do {
            try await api?.resolve(approvalId, allow: allow)
            approvals[approvalId] = nil
        } catch {
            approvals[approvalId] = nil  // 已逾時或已處理
            handle(error)
        }
    }

    // MARK: - 推播

    func registerDevice(_ token: String) async {
        pendingDeviceToken = token
        guard isSignedIn, let api else { return }
        try? await api.registerDevice(token)
    }

    // MARK: - 工具

    private func handle(_ error: Error) {
        if let e = error as? APIError, e.isUnauthorized {
            signOut()
            lastError = "登入已失效，請重新登入"
            return
        }
        lastError = error.localizedDescription
    }

    static func rootViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive } ??
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var vc = scene?.keyWindow?.rootViewController
        while let presented = vc?.presentedViewController { vc = presented }
        return vc
    }
}
