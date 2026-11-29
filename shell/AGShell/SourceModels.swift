import Foundation

/// 任意 JSON 值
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

    var string: String? {
        switch self {
        case .string(let s): return s
        case .number(let n): return n == n.rounded() ? String(Int(n)) : String(n)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    var bool: Bool {
        switch self {
        case .bool(let b): return b
        case .string(let s): return !s.isEmpty && s != "false"
        case .number(let n): return n != 0
        default: return false
        }
    }
}

/// 介面源抽出的一個項目（對話、訊息、核准請求）
struct SourceItem: Decodable, Identifiable, Hashable {
    let id: String
    let index: Int
    let actions: [String]
    let fields: [String: JSONValue]

    private struct Key: CodingKey {
        var stringValue: String
        init(stringValue: String) { self.stringValue = stringValue }
        var intValue: Int? { nil }
        init?(intValue: Int) { nil }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        var all: [String: JSONValue] = [:]
        for k in c.allKeys { all[k.stringValue] = try? c.decode(JSONValue.self, forKey: k) }
        id = all["id"]?.string ?? UUID().uuidString
        index = Int(all["index"]?.string ?? "0") ?? 0
        if case .array(let arr)? = all["actions"] { actions = arr.compactMap(\.string) } else { actions = [] }
        fields = all
    }

    subscript(_ key: String) -> String { fields[key]?.string ?? "" }
    func flag(_ key: String) -> Bool { fields[key]?.bool ?? false }
    func can(_ action: String) -> Bool { actions.contains(action) }
}

struct SourceSnapshot: Decodable {
    struct Composer: Decodable { var present: Bool; var canSend: Bool; var canStop: Bool }

    var source: String?
    var version: String?
    var ready: Bool
    var state: [String: JSONValue]
    var conversations: [SourceItem]
    var messages: [SourceItem]
    var approvals: [SourceItem]
    var composer: Composer

    static let empty = SourceSnapshot(source: nil, version: nil, ready: false, state: [:], conversations: [],
                                      messages: [], approvals: [], composer: .init(present: false, canSend: false, canStop: false))

    var isBusy: Bool { state["busy"]?.bool ?? composer.canStop }
}

/// 介面源檔案的基本資訊
struct SourceInfo: Decodable {
    var name: String
    var version: String
    var author: String?
    var note: String?
    var updateUrl: String?
}

/// 管理目前使用的介面源：內建預設、匯入、從網址更新
@MainActor
final class SourceStore: ObservableObject {
    @Published private(set) var json: String
    @Published private(set) var info: SourceInfo?
    @Published private(set) var isCustom: Bool
    @Published var lastUpdateMessage: String?

    private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("ui-source.json")
    }

    static var bundled: String {
        guard let url = Bundle.main.url(forResource: "default-source", withExtension: "json"),
              let s = try? String(contentsOf: url, encoding: .utf8) else { return "{}" }
        return s
    }

    init() {
        if let saved = try? String(contentsOf: Self.fileURL, encoding: .utf8), Self.validate(saved) == nil {
            json = saved
            isCustom = true
        } else {
            json = Self.bundled
            isCustom = false
        }
        info = Self.parseInfo(json)
        // 內建的版本比較新時，改用內建的（App 更新後自動帶入新規則）
        if isCustom, let mine = info, let builtin = Self.parseInfo(Self.bundled),
           builtin.version.compare(mine.version, options: .numeric) == .orderedDescending,
           (mine.updateUrl ?? "").isEmpty {
            resetToDefault()
        }
    }

    static func parseInfo(_ text: String) -> SourceInfo? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(SourceInfo.self, from: data)
    }

    /// 回傳錯誤訊息；nil 代表格式正確
    static func validate(_ text: String) -> String? {
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return "不是正確的 JSON。"
        }
        guard obj["name"] is String, obj["version"] is String else { return "缺少 name 或 version。" }
        guard obj["frame"] is [String: Any] else { return "缺少 frame（指定要在哪個網頁框架執行）。" }
        guard obj["composer"] is [String: Any] else { return "缺少 composer（輸入框規則）。" }
        return nil
    }

    @discardableResult
    func install(_ text: String) -> String? {
        if let err = Self.validate(text) { return err }
        do {
            try text.write(to: Self.fileURL, atomically: true, encoding: .utf8)
        } catch {
            return "無法儲存：\(error.localizedDescription)"
        }
        json = text
        info = Self.parseInfo(text)
        isCustom = true
        return nil
    }

    func resetToDefault() {
        try? FileManager.default.removeItem(at: Self.fileURL)
        json = Self.bundled
        info = Self.parseInfo(json)
        isCustom = false
    }

    /// 從網址下載介面源；只有版本比較新時才替換。回傳是否有更新。
    func update(from urlString: String, force: Bool = false) async -> Bool {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https" else {
            lastUpdateMessage = "網址必須是 https:// 開頭"
            return false
        }
        do {
            var req = URLRequest(url: url)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200, let text = String(data: data, encoding: .utf8) else {
                lastUpdateMessage = "下載失敗（\((resp as? HTTPURLResponse)?.statusCode ?? 0)）"
                return false
            }
            guard let new = Self.parseInfo(text) else {
                lastUpdateMessage = Self.validate(text) ?? "格式不正確"
                return false
            }
            if !force, let cur = info, new.version.compare(cur.version, options: .numeric) != .orderedDescending {
                lastUpdateMessage = "已是最新版本（\(cur.version)）"
                return false
            }
            if let err = install(text) {
                lastUpdateMessage = err
                return false
            }
            lastUpdateMessage = "已更新到 \(new.version)"
            return true
        } catch {
            lastUpdateMessage = "下載失敗：\(error.localizedDescription)"
            return false
        }
    }

    /// 啟動時自動檢查更新（介面源有寫 updateUrl 才會檢查）
    func autoUpdate() async -> Bool {
        guard let u = info?.updateUrl, !u.isEmpty else { return false }
        return await update(from: u)
    }
}
