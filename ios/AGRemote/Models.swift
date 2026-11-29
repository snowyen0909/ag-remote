import Foundation

enum SessionStatus: String, Codable {
    case starting, idle, running, stopped, error
    case waitingApproval = "waiting_approval"
    case unknown

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SessionStatus(rawValue: raw) ?? .unknown
    }

    var label: String {
        switch self {
        case .starting: return "啟動中"
        case .idle: return "待命"
        case .running: return "執行中"
        case .waitingApproval: return "等待核准"
        case .stopped: return "已停止"
        case .error: return "錯誤"
        case .unknown: return "未知"
        }
    }

    var isBusy: Bool { self == .running || self == .starting || self == .waitingApproval }
}

struct SessionSummary: Codable, Identifiable, Hashable {
    let id: String
    var workspace: String
    var title: String
    var model: String
    var status: SessionStatus
    var conversationId: String
    var createdAt: Double
    var updatedAt: Double
    var lastSeq: Int
    var preview: String
    var lastError: String

    var updatedDate: Date { Date(timeIntervalSince1970: updatedAt) }
}

enum ItemKind: String, Codable {
    case user, agent, tool, error, unknown

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ItemKind(rawValue: raw) ?? .unknown
    }
}

/// 任意 JSON 值，用來顯示工具參數
enum JSONValue: Codable, Hashable {
    case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }

    var pretty: String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? enc.encode(self), let s = String(data: data, encoding: .utf8) else { return "" }
        return s
    }
}

struct SessionItem: Codable, Identifiable, Hashable {
    let id: String
    var kind: ItemKind
    var text: String
    var state: String?
    var seq: Int
    var createdAt: Double
    var toolName: String?
    var params: JSONValue?
    var output: String?
    var error: String?
    var durationSeconds: Double?

    var isActive: Bool { state == "ACTIVE" }
}

struct Approval: Codable, Identifiable, Hashable {
    let id: String
    var sessionId: String
    var tool: String
    var summary: String
    var cwd: String
    var createdAt: Double
    var status: String
}

struct Workspace: Codable, Identifiable, Hashable {
    var name: String
    var path: String
    var id: String { name }
}

struct GoogleUser: Codable {
    var email: String
    var name: String
    var picture: String
}

/// WebSocket 推送的訊息
struct StreamMessage: Decodable {
    let type: String
    var sessions: [SessionSummary]?
    var approvals: [Approval]?
    var session: SessionSummary?
    var sessionId: String?
    var item: SessionItem?
    var approval: Approval?
    var id: String?
    var status: String?
}
