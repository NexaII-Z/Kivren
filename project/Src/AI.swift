import Foundation
import Security

enum Provider: String, Codable, CaseIterable, Identifiable {
    case openai, anthropic, gemini, openrouter, groq, xai, deepseek, mistral, cerebras, nvidia, huggingface, custom
    var id: String { rawValue }
    var name: String {
        switch self {
        case .openai: "OpenAI"
        case .anthropic: "Anthropic"
        case .gemini: "Google Gemini"
        case .openrouter: "OpenRouter"
        case .groq: "Groq"
        case .xai: "xAI"
        case .deepseek: "DeepSeek"
        case .mistral: "Mistral"
        case .cerebras: "Cerebras"
        case .nvidia: "NVIDIA"
        case .huggingface: "Hugging Face"
        case .custom: "Custom (OpenAI compatible)"
        }
    }
    var base: String {
        switch self {
        case .openai: "https://api.openai.com/v1"
        case .anthropic: "https://api.anthropic.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
        case .openrouter: "https://openrouter.ai/api/v1"
        case .groq: "https://api.groq.com/openai/v1"
        case .xai: "https://api.x.ai/v1"
        case .deepseek: "https://api.deepseek.com"
        case .mistral: "https://api.mistral.ai/v1"
        case .cerebras: "https://api.cerebras.ai/v1"
        case .nvidia: "https://integrate.api.nvidia.com/v1"
        case .huggingface: "https://router.huggingface.co/v1"
        case .custom: ""
        }
    }
    // Only prefixes that belong to one provider. A plain "sk-" key is used by several,
    // so the app asks instead of sending the key to the wrong company.
    static func detect(_ key: String) -> Provider? {
        let prefixes: [(String, Provider)] = [
            ("sk-ant-", .anthropic), ("sk-or-", .openrouter), ("sk-proj-", .openai), ("sk-svcacct-", .openai),
            ("AIza", .gemini), ("AQ.", .gemini), ("gsk_", .groq), ("xai-", .xai),
            ("csk-", .cerebras), ("nvapi-", .nvidia), ("hf_", .huggingface)
        ]
        return prefixes.first { key.hasPrefix($0.0) }?.1
    }
}

struct AIModel: Codable, Identifiable, Hashable {
    var provider: Provider
    var model: String
    var base: String
    var maxTokens: Int?
    var free: Bool?
    var id: String { base + "|" + model }
}

// API keys are kept in the iOS Keychain. Some sideloaded installs cannot use it,
// so then the key goes into a protected file inside the app.
enum Keys {
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.kivren.apikeys", kSecAttrAccount as String: account]
    }
    private static func file(_ account: String) -> URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Keys")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(Data(account.utf8).base64EncodedString().replacingOccurrences(of: "/", with: "_"))
    }
    static func save(_ key: String, for account: String) -> Bool {
        delete(account)
        var item = query(account)
        item[kSecValueData as String] = Data(key.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if SecItemAdd(item as CFDictionary, nil) == errSecSuccess { return true }
        return (try? Data(key.utf8).write(to: file(account), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }
    static func read(_ account: String) -> String? {
        var item = query(account)
        item[kSecReturnData as String] = true
        var result: CFTypeRef?
        if SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess, let data = result as? Data { return String(data: data, encoding: .utf8) }
        return try? String(contentsOf: file(account), encoding: .utf8)
    }
    static func delete(_ account: String) {
        SecItemDelete(query(account) as CFDictionary)
        try? FileManager.default.removeItem(at: file(account))
    }
}

// Gemini models with a free tier, checked December 2026. Google does not report this in its model list.
let freeGemini = ["gemini-4-hydrogen", "gemini-helium", "gemini-3.8-flash", "gemini-3.6-flash", "gemini-3.5-flash-lite",
                  "gemini-3.1-flash-lite", "gemini-3-flash-preview", "gemini-2.5-flash-lite"]

// Gemini sends its thoughts inside <thought> tags, which can be split between chunks.
struct Thoughts {
    private var buffer = ""
    private var inside = false
    mutating func feed(_ chunk: String) -> [Piece] {
        buffer += chunk
        var pieces: [Piece] = []
        while true {
            let tag = inside ? "</thought>" : "<thought>"
            if let found = buffer.range(of: tag) {
                let before = String(buffer[..<found.lowerBound])
                if !before.isEmpty { pieces.append(inside ? .thought(before) : .text(before)) }
                buffer = String(buffer[found.upperBound...])
                inside.toggle()
                continue
            }
            // Hold back an ending that might be the start of a tag.
            var keep = 0
            for n in stride(from: min(tag.count - 1, buffer.count), to: 0, by: -1) where tag.hasPrefix(String(buffer.suffix(n))) { keep = n; break }
            let out = String(buffer.dropLast(keep))
            if !out.isEmpty { pieces.append(inside ? .thought(out) : .text(out)) }
            buffer = String(buffer.suffix(keep))
            return pieces
        }
    }
    mutating func flush() -> [Piece] {
        defer { buffer = "" }
        return buffer.isEmpty ? [] : [inside ? .thought(buffer) : .text(buffer)]
    }
}

struct APIError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

struct Turn { var role: String; var text: String }

enum Piece { case thought(String), text(String), note(String) }

enum API {
    private static func request(_ url: String, _ provider: Provider, _ key: String) throws -> URLRequest {
        guard let url = URL(string: url), url.scheme == "https" else { throw APIError(message: "The server address must start with https://") }
        var r = URLRequest(url: url)
        r.timeoutInterval = 180
        if provider == .anthropic {
            r.setValue(key, forHTTPHeaderField: "x-api-key")
            r.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        } else {
            r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        }
        return r
    }

    private static func message(_ data: Data, _ status: Int) -> String {
        var json = try? JSONSerialization.jsonObject(with: data)
        if let list = json as? [Any] { json = list.first }
        let object = json as? [String: Any]
        let error = object?["error"]
        let text = (error as? [String: Any])?["message"] as? String ?? error as? String ?? object?["message"] as? String
        let hint: String
        switch status {
        case 401, 403: hint = "The key was not accepted."
        case 402: hint = "The account has no credit."
        case 404: hint = "Model or address not found."
        case 429: hint = "Rate limit or quota reached."
        default: hint = "Request failed."
        }
        return "\(hint) (\(status))" + (text.map { "\n" + $0.prefix(400) } ?? "")
    }

    private static func get(_ url: String, _ provider: Provider, _ key: String) async throws -> Any {
        let (data, response) = try await URLSession.shared.data(for: request(url, provider, key))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw APIError(message: message(data, status)) }
        return try JSONSerialization.jsonObject(with: data)
    }

    // Checks the key and returns the chat models it can use.
    static func models(_ provider: Provider, base: String, key: String) async throws -> [AIModel] {
        // OpenRouter's model list is public, so the key is checked separately.
        if provider == .openrouter { _ = try await get(base + "/key", provider, key) }
        let json = try await get(base + "/models" + (provider == .anthropic ? "?limit=1000" : ""), provider, key)
        let list = (json as? [String: Any])?["data"] as? [[String: Any]] ?? json as? [[String: Any]] ?? []
        let skip = ["embed", "whisper", "tts", "audio", "image", "dall-e", "moderation", "realtime", "transcribe", "sora", "veo", "imagen", "lyria", "guard", "rerank", "live", "robotics", "computer-use", "decision", "decider", "aqa"]
        let found = list.compactMap { item -> AIModel? in
            guard var id = item["id"] as? String else { return nil }
            if id.hasPrefix("models/") { id = String(id.dropFirst(7)) }
            let low = id.lowercased()
            if skip.contains(where: { low.contains($0) }) { return nil }
            var free: Bool?
            if provider == .openrouter, let price = item["pricing"] as? [String: Any] {
                free = Double(price["prompt"] as? String ?? "1") == 0 && Double(price["completion"] as? String ?? "1") == 0
            }
            if provider == .gemini { free = freeGemini.contains(id) || id.hasPrefix("gemma-4") }
            return AIModel(provider: provider, model: id, base: base, maxTokens: item["max_tokens"] as? Int, free: free)
        }
        guard !found.isEmpty else { throw APIError(message: "The key works, but no chat models were returned.") }
        // A few providers list the same model twice.
        let unique = Set(found.map { $0.model }).sorted().compactMap { name in found.first { $0.model == name } }
        // Free models first, with Gemini's newest free ones at the top.
        func rank(_ m: AIModel) -> Int { freeGemini.prefix(2).firstIndex(of: m.model) ?? (m.free == true ? 2 : 3) }
        return unique.sorted { (rank($0), $0.model) < (rank($1), $1.model) }
    }

    static func stream(_ model: AIModel, key: String, system: String, turns: [Turn], thinking: String) -> AsyncThrowingStream<Piece, Error> {
        AsyncThrowingStream { out in
            let task = Task {
                do {
                    try await run(model, key, system, turns, thinking, out)
                    out.finish()
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { _ in task.cancel() }
        }
    }

    private static func run(_ model: AIModel, _ key: String, _ system: String, _ turns: [Turn], _ thinking: String, _ out: AsyncThrowingStream<Piece, Error>.Continuation) async throws {
        let claude = model.provider == .anthropic
        var messages: [[String: String]] = turns.map { ["role": $0.role, "content": $0.text] }
        var body: [String: Any] = ["model": model.model, "stream": true]
        if claude {
            if !system.isEmpty { body["system"] = system }
            body["max_tokens"] = min(model.maxTokens ?? 4096, 16000)
        } else if !system.isEmpty {
            messages.insert(["role": "system", "content": system], at: 0)
        }
        body["messages"] = messages
        var r = try request(model.base + (claude ? "/messages" : "/chat/completions"), model.provider, key)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Ask for less or more thinking. Models that reject a setting are retried without it.
        var extras: [[String: Any]] = [[:]]
        if model.provider == .openrouter {
            let efforts = thinking == "none" ? ["none", "low"] : [thinking]
            extras = efforts.map { ["reasoning": ["effort": $0]] } + [[:]]
        } else if model.provider == .gemini {
            let small = model.model.contains("helium") || model.model.contains("flash")
            let level = thinking == "high" ? "high" : thinking == "none" && small ? "minimal" : "low"
            extras = [["extra_body": ["google": ["thinking_config": ["thinking_level": level, "include_thoughts": true]]]], [:]]
        }
        var opened: (URLSession.AsyncBytes, Int)?
        for (i, extra) in extras.enumerated() {
            let attempt = body.merging(extra) { _, new in new }
            r.httpBody = try JSONSerialization.data(withJSONObject: attempt)
            let (stream, response) = try await URLSession.shared.bytes(for: r)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            opened = (stream, code)
            if (code != 400 && code != 422) || i == extras.count - 1 { break }
        }
        guard let (bytes, status) = opened else { return }
        if status != 200 {
            var data = Data()
            for try await byte in bytes {
                data.append(byte)
                if data.count > 20000 { break }
            }
            throw APIError(message: message(data, status))
        }
        var tags = Thoughts()
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else { continue }
            if let error = json["error"] as? [String: Any] { throw APIError(message: error["message"] as? String ?? "The server reported an error.") }
            if claude {
                let delta = json["delta"] as? [String: Any]
                if let t = delta?["thinking"] as? String, !t.isEmpty { out.yield(.thought(t)) }
                if let t = delta?["text"] as? String { out.yield(.text(t)) }
                if delta?["stop_reason"] as? String == "max_tokens" { out.yield(.note("The reply hit the length limit.")) }
                if delta?["stop_reason"] as? String == "refusal" { out.yield(.note("The model declined to answer.")) }
            } else {
                guard let choice = (json["choices"] as? [[String: Any]])?.first else { continue }
                let delta = choice["delta"] as? [String: Any]
                if let t = delta?["reasoning_content"] as? String ?? delta?["reasoning"] as? String, !t.isEmpty { out.yield(.thought(t)) }
                if let t = delta?["content"] as? String, !t.isEmpty {
                    let marked = ((delta?["extra_content"] as? [String: Any])?["google"] as? [String: Any])?["thought"] as? Bool == true
                    if model.provider != .gemini { out.yield(.text(t)) }
                    else if marked { out.yield(.thought(t.replacingOccurrences(of: "<thought>", with: "").replacingOccurrences(of: "</thought>", with: ""))) }
                    else { for piece in tags.feed(t) { out.yield(piece) } }
                }
                if choice["finish_reason"] as? String == "length" { out.yield(.note("The reply hit the length limit.")) }
            }
        }
        for piece in tags.flush() { out.yield(piece) }
    }
}
