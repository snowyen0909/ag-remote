import Foundation
import Security

struct APIError: LocalizedError {
    let status: Int
    let message: String
    var errorDescription: String? { message }
    var isUnauthorized: Bool { status == 401 }
}

/// 呼叫橋接伺服器的 REST API
struct APIClient {
    var baseURL: URL
    var token: String?

    private static let decoder = JSONDecoder()

    func url(_ path: String) -> URL {
        URL(string: path, relativeTo: baseURL)!.absoluteURL
    }

    func request<T: Decodable>(_ method: String, _ path: String, body: [String: Any]? = nil,
                               as type: T.Type = T.self) async throws -> T {
        var req = URLRequest(url: url(path))
        req.httpMethod = method
        req.timeoutInterval = 20
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: req)
        } catch {
            throw APIError(status: 0, message: "連不到電腦上的橋接伺服器：\(error.localizedDescription)")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw APIError(status: status, message: msg ?? "伺服器錯誤（\(status)）")
        }
        return try Self.decoder.decode(T.self, from: data)
    }

    // MARK: - 端點

    struct OK: Decodable { let ok: Bool }
    struct LoginResponse: Decodable { let token: String; let user: GoogleUser }
    struct SessionsResponse: Decodable { let sessions: [SessionSummary] }
    struct SessionResponse: Decodable { let session: SessionSummary }
    struct DetailResponse: Decodable { let session: SessionSummary; let items: [SessionItem] }
    struct WorkspacesResponse: Decodable { let workspaces: [Workspace] }
    struct ApprovalsResponse: Decodable { let approvals: [Approval] }

    func health() async throws { _ = try await request("GET", "/api/health", as: OK.self) }

    func login(idToken: String) async throws -> LoginResponse {
        try await request("POST", "/api/auth/google", body: ["idToken": idToken])
    }

    func sessions() async throws -> [SessionSummary] {
        try await request("GET", "/api/sessions", as: SessionsResponse.self).sessions
    }

    func workspaces() async throws -> [Workspace] {
        try await request("GET", "/api/workspaces", as: WorkspacesResponse.self).workspaces
    }

    func createSession(workspace: String, title: String, model: String, prompt: String) async throws -> SessionSummary {
        try await request("POST", "/api/sessions",
                          body: ["workspace": workspace, "title": title, "model": model, "prompt": prompt],
                          as: SessionResponse.self).session
    }

    func detail(_ id: String, after: Int = 0) async throws -> DetailResponse {
        try await request("GET", "/api/sessions/\(id)?after=\(after)")
    }

    func send(_ id: String, text: String) async throws {
        _ = try await request("POST", "/api/sessions/\(id)/messages", body: ["text": text], as: OK.self)
    }

    func interrupt(_ id: String) async throws {
        _ = try await request("POST", "/api/sessions/\(id)/interrupt", body: [:], as: OK.self)
    }

    func deleteSession(_ id: String) async throws {
        _ = try await request("DELETE", "/api/sessions/\(id)", as: OK.self)
    }

    func approvals() async throws -> [Approval] {
        try await request("GET", "/api/approvals", as: ApprovalsResponse.self).approvals
    }

    func resolve(_ approvalId: String, allow: Bool) async throws {
        _ = try await request("POST", "/api/approvals/\(approvalId)",
                              body: ["decision": allow ? "allow" : "deny"], as: OK.self)
    }

    func registerDevice(_ token: String) async throws {
        struct R: Decodable { let ok: Bool; let pushEnabled: Bool }
        _ = try await request("POST", "/api/devices", body: ["apnsToken": token], as: R.self)
    }

    func streamRequest() -> URLRequest {
        var comps = URLComponents(url: url("/api/stream"), resolvingAgainstBaseURL: false)!
        comps.scheme = comps.scheme == "https" ? "wss" : "ws"
        var req = URLRequest(url: comps.url!)
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return req
    }
}

/// 把 App 憑證存在 Keychain
enum Keychain {
    private static let service = "agremote.token"

    static func save(_ value: String?) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service]
        SecItemDelete(base as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else { return }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
