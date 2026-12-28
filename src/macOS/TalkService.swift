import Foundation
import Security
import SystemConfiguration

struct TalkProfile: Codable, Identifiable {
    var id = UUID()
    var name = "我的 AI", base = "", model = ""
    var prompt = "请像面对面聊天一样自然地回答，通常一到三句话。除非我要求详细解释，否则请简洁些，避免表格、代码和复杂列表。"
    var temperature = 0.7, tokens = 512, turns = 8, timeout = 60
    var streaming = true
    var briefHistory = false
    var effort: String?
    var modelID: String { model.trimmingCharacters(in:.whitespacesAndNewlines) }
    mutating func selectModel(_ value:String) {
        if modelID != value.trimmingCharacters(in:.whitespacesAndNewlines) { effort = nil }
        model = value
    }
    func serviceRoot() throws -> URL {
        let invalid = TalkError("请填写完整的 API 地址，例如 https://example.com/v1。")
        guard var parts = URLComponents(string:base.trimmingCharacters(in:.whitespacesAndNewlines)),
              let host = parts.host?.lowercased(), !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil, (1...65535).contains(parts.port ?? 1),
              let scheme = parts.scheme?.lowercased(), ["https","http"].contains(scheme) else { throw invalid }
        if scheme == "http" {
            let name = host.hasSuffix(".") ? String(host.dropLast()) : host
            if ["[::1]","::1"].contains(name) { parts.host = "[::1]" }
            else if ["localhost","127.0.0.1"].contains(name) { parts.host = name }
            else if let local = SCDynamicStoreCopyLocalHostName(nil) as String?, name == local.lowercased()+".local" {
                parts.host = "127.0.0.1"
            } else { throw TalkError("仅本机可用 HTTP，其他主机请使用 HTTPS。") }
        }
        while parts.percentEncodedPath.hasSuffix("/") { parts.percentEncodedPath.removeLast() }
        for suffix in ["/chat/completions","/models"] where parts.percentEncodedPath.hasSuffix(suffix) {
            parts.percentEncodedPath.removeLast(suffix.count); break
        }
        guard let url = parts.url else { throw invalid }; return url
    }
    var endpoint: URL? { try? serviceRoot().appendingPathComponent("chat/completions") }
    var validationError: String? {
        do { _ = try serviceRoot() } catch { return error.localizedDescription }
        return modelID.isEmpty ? "请选择或填写模型名称。" : nil
    }
    var valid: Bool { validationError == nil }
    private var query: [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:"local.voxcpm2.studio.dialogue",kSecAttrAccount as String:id.uuidString]
    }
    func key() throws -> String {
        var q = query, result: CFTypeRef?
        q[kSecReturnData as String] = true
        let code = SecItemCopyMatching(q as CFDictionary,&result)
        if code == errSecItemNotFound { return "" }
        guard code == errSecSuccess, let d = result as? Data else { throw TalkError("无法读取钥匙串，请检查访问权限。") }
        return String(decoding:d,as:UTF8.self)
    }
    func store(_ secret: String) throws {
        var q = query
        let code: OSStatus
        if secret.isEmpty { code = SecItemDelete(q as CFDictionary) }
        else {
            let value = [kSecValueData as String:Data(secret.utf8)]
            let status = SecItemUpdate(q as CFDictionary,value as CFDictionary)
            q.merge(value) { _,v in v }
            code = status == errSecItemNotFound ? SecItemAdd(q as CFDictionary,nil) : status
        }
        guard code == errSecSuccess || (secret.isEmpty && code == errSecItemNotFound) else { throw TalkError("钥匙串更新失败，请重试。") }
    }
}

struct TalkOptions: Codable {
    var voice: UUID?
    var style = "", quality = "--standard", substitutions = ""
    var gap = 2.0, idle = 20, maximum = 120, threshold = 0.5, volume = 1.0
    var chime = true, continuous = true
    var memory = "临时"
}

struct Exchange: Codable, Identifiable {
    var id = UUID()
    var question: String, reply = "", complete = false
    var audio: Data?
    enum CodingKeys: CodingKey { case id, question, reply, complete }
}

// Never follow redirects carrying a conversation to a different endpoint.
private final class DirectOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}

struct TalkModel: Identifiable {
    let id: String, efforts: [String]?, preferred: String?
    static let common = ["none","minimal","low","medium","high","xhigh"]
    static func title(_ value:String) -> String {
        ["none":"关闭","minimal":"最低","low":"低","medium":"中","high":"高","xhigh":"极高"][value] ?? value
    }
}

enum TalkService {
    private static func session(_ profile:TalkProfile) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil; config.httpCookieStorage = nil; config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = Double(profile.timeout)*3
        return URLSession(configuration:config,delegate:DirectOnly(),delegateQueue:nil)
    }
    static func models(_ profile:TalkProfile, key:String) async throws -> [TalkModel] {
        var request = URLRequest(url:try profile.serviceRoot().appendingPathComponent("models"),timeoutInterval:12)
        if !key.isEmpty { request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization") }
        let session = session(profile)
        defer { session.invalidateAndCancel() }
        let (data,response) = try await session.data(for:request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if [401,403].contains(status) { throw TalkError("获取模型需要有效的 API Key。") }
        guard (200..<300).contains(status) else { throw TalkError("无法获取模型（\(status)），可手动填写。") }
        let obj = try? JSONSerialization.jsonObject(with:data) as? [String:Any]
        let rows = (obj?["data"] ?? obj?["models"]) as? [[String:Any]] ?? []
        var seen = Set<String>(), models = [TalkModel]()
        for row in rows {
            guard let id = ((row["id"] ?? row["name"]) as? String)?.trimmingCharacters(in:.whitespacesAndNewlines), !id.isEmpty, seen.insert(id).inserted else { continue }
            let reasoning = row["reasoning"] as? [String:Any]
            var levels = reasoning?["efforts"] as? [String]
            if reasoning?["thinks"] as? Bool == false { levels = [] }
            var unique = Set<String>()
            models.append(TalkModel(id:id,efforts:levels?.filter { !$0.isEmpty && unique.insert($0).inserted },preferred:reasoning?["default"] as? String))
        }
        guard !models.isEmpty else { throw TalkError("没有可用的模型列表，可手动填写。") }
        return models.sorted { $0.id < $1.id }
    }

    static func reply(_ profile: TalkProfile, key: String, history: [Exchange], question: String,
                      receive: @escaping @MainActor (String) throws -> Void) async throws {
        guard let url = profile.endpoint, profile.valid else { throw TalkError("请先设置 API 地址和模型名称。") }
        var messages = [[String:String]]()
        if !profile.prompt.isEmpty { messages.append(["role":"system","content":profile.prompt]) }
        let complete = history.filter(\.complete)
        // Local extractive recap: never send another request just to summarize.
        if profile.briefHistory && complete.count > profile.turns {
            for exchange in complete.dropLast(profile.turns).suffix(8) {
                let short = exchange.reply.prefix { !"。！？!?\n".contains($0) }
                messages.append(["role":"user","content":"[摘录] \(exchange.question.prefix(45))"])
                messages.append(["role":"assistant","content":"[摘录] \(short.prefix(70))"])
            }
        }
        for item in complete.suffix(profile.turns) {
            messages.append(["role":"user","content":item.question])
            messages.append(["role":"assistant","content":item.reply])
        }
        messages.append(["role":"user","content":question])
        var body: [String:Any] = ["model":profile.modelID,"messages":messages,"temperature":profile.temperature,"max_tokens":profile.tokens,"stream":profile.streaming]
        if let effort = profile.effort { body["reasoning_effort"] = effort }
        var request = URLRequest(url:url,timeoutInterval:Double(profile.timeout))
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject:body)
        request.setValue("application/json",forHTTPHeaderField:"Content-Type")
        if !key.isEmpty { request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization") }
        let session = session(profile)
        defer { session.invalidateAndCancel() }
        let (bytes,response) = try await session.bytes(for:request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if [400,422].contains(status), profile.effort != nil { throw TalkError("请求被拒绝（\(status)），请尝试将推理等级改为服务默认。") }
            throw TalkError("AI 请求失败（\(status)）。" + ([401,403].contains(status) ? "请检查 API Key 和模型权限。":"请检查接口地址、模型名称和配额。"))
        }
        var ended = false, truncated = false, count = 0
        func consume(_ line: String) async throws {
            guard let obj = try JSONSerialization.jsonObject(with:Data(line.utf8)) as? [String:Any], obj["error"] == nil else { throw TalkError("AI 返回错误，请核对模型配置。") }
            guard let choice = (obj["choices"] as? [[String:Any]])?.first else { return }
            if let reason = choice["finish_reason"] as? String { ended = true; truncated = reason == "length" }
            let message = (choice["delta"] ?? choice["message"]) as? [String:Any]
            if let piece = message?["content"] as? String, !piece.isEmpty {
                count += piece.utf8.count
                guard count <= 64000 else { throw TalkError("回复过长，请调低回复上限。") }
                try await receive(piece)
            }
        }
        var json = "", stream = false
        for try await line in bytes.lines {
            try Task.checkCancellation()
            if line.hasPrefix("data:") {
                stream = true
                let part = String(line.dropFirst(5)).trimmingCharacters(in:.whitespaces)
                if part == "[DONE]" { ended = true; break }
                if !part.isEmpty { try await consume(part) }
            } else if !stream && !line.hasPrefix(":") && !line.hasPrefix("event:") {
                json += line
                if json.utf8.count > 1000000 { throw TalkError("接口响应异常。") }
            }
        }
        if !stream && !json.isEmpty { try await consume(json) }
        guard !stream || ended else { throw TalkError("AI 回复中断，请重新开始对话。") }
        if count == 0 && truncated { throw TalkError("回复额度已用完，尚未生成正文。请降低推理等级或提高回复上限。") }
        guard count > 0 else { throw TalkError("AI 没有返回可显示的内容。") }
    }
}

struct SpokenText {
    var rules: String
    private var buffer = ""
    private var closing: String?
    init(_ rules: String) { self.rules = rules }
    mutating func append(_ text: String, final: Bool = false) -> [String] {
        buffer += text
        var ready = [String]()
        while !buffer.isEmpty {
            if let closing {
                guard let range = buffer.range(of:closing,options:.caseInsensitive) else { break }
                buffer.removeSubrange(..<range.upperBound); self.closing = nil; continue
            }
            let markers = [("```","```"),("<think>","</think>"),("<analysis>","</analysis>")]
            let marker = markers.compactMap { open,close in buffer.range(of:open,options:.caseInsensitive).map { ($0,close) } }.min { $0.0.lowerBound < $1.0.lowerBound }
            let visible = buffer[..<(marker?.0.lowerBound ?? buffer.endIndex)]
            let stop = visible.firstIndex(where:{ "。！？!?；;\n".contains($0) })
            let cut: String.Index
            if let stop { cut = visible.index(after:stop) }
            else if let marker {
                let value = clean(String(visible)); if !value.isEmpty { ready.append(value) }
                closing = marker.1; buffer.removeSubrange(..<marker.0.upperBound); continue
            } else if final { cut = buffer.endIndex }
            else if let boundary = visible.range(of:". ") { cut = boundary.upperBound }
            else if visible.count > 100, let i = visible.prefix(96).lastIndex(where:{"，, ".contains($0)}) { cut = visible.index(after:i) }
            else { break }
            let value = clean(String(buffer[..<cut]))
            if !value.isEmpty { ready.append(value) }
            buffer.removeSubrange(..<cut)
        }
        return ready
    }
    func clean(_ text: String) -> String {
        var s = text
        for row in rules.split(separator:"\n") {
            let pair = row.components(separatedBy:"=")
            if pair.count == 2 && !pair[0].isEmpty { s = s.replacingOccurrences(of:pair[0],with:pair[1]) }
        }
        for (pattern,value) in [(#"!?\[([^\]]*)\]\([^)]+\)"#,"$1"),(#"https?://[^\s，。！？]+"#,""),(#"`[^`]*`|[*#_`~>|]|^\s*-\s+"#,""),(#"(\d+(?:\.\d+)?)\s*%"#,"百分之$1"),("°C","摄氏度")] {
            s = s.replacingOccurrences(of:pattern,with:value,options:.regularExpression)
        }
        s = s.filter { !$0.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation || $0.value == 0xfe0f }) }
        if s.contains(where:{ $0.isIdeographicCharacter }) {
            let formatter = NumberFormatter(); formatter.locale = Locale(identifier:"zh_CN"); formatter.numberStyle = .spellOut
            let regex = try! NSRegularExpression(pattern:#"\d+(?:\.\d+)?"#)
            for match in regex.matches(in:s,range:NSRange(s.startIndex...,in:s)).reversed() {
                if let r = Range(match.range,in:s), let n = Double(s[r]), n < 1e9, let words = formatter.string(from:NSNumber(value:n)) { s.replaceSubrange(r,with:words) }
            }
        }
        return s.contains(where:{ $0.isLetter || $0.isNumber }) ? s.trimmingCharacters(in:.whitespacesAndNewlines) : ""
    }
}
private extension Character {
    var isIdeographicCharacter: Bool { unicodeScalars.contains { $0.properties.isIdeographic } }
}
