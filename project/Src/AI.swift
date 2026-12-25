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
    var id: String { base + "|" + model }
}

// API keys are kept in the iOS Keychain, one per server address.
enum Keys {
    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.kivren.apikeys", kSecAttrAccount as String: account]
    }
    static func save(_ key: String, for account: String) -> Bool {
        SecItemDelete(query(account) as CFDictionary)
        var item = query(account)
        item[kSecValueData as String] = Data(key.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
    static func read(_ account: String) -> String? {
        var item = query(account)
        item[kSecReturnData as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func delete(_ account: String) { SecItemDelete(query(account) as CFDictionary) }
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
        let skip = ["embed", "whisper", "tts", "audio", "image", "dall-e", "moderation", "realtime", "transcribe", "sora", "veo", "imagen", "lyria", "guard", "rerank"]
        let found = list.compactMap { item -> AIModel? in
            guard var id = item["id"] as? String else { return nil }
            if id.hasPrefix("models/") { id = String(id.dropFirst(7)) }
            let low = id.lowercased()
            if skip.contains(where: { low.contains($0) }) { return nil }
            return AIModel(provider: provider, model: id, base: base, maxTokens: item["max_tokens"] as? Int)
        }
        guard !found.isEmpty else { throw APIError(message: "The key works, but no chat models were returned.") }
        // A few providers list the same model twice.
        return Set(found.map { $0.model }).sorted().compactMap { name in found.first { $0.model == name } }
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
        // OpenRouter can limit thinking. Some models cannot switch it off,
        // so a rejected setting is retried with a softer one, then with none.
        var limits: [String?] = [nil]
        if model.provider == .openrouter { limits = thinking == "none" ? ["none", "low", nil] : [thinking, nil] }
        var opened: (URLSession.AsyncBytes, Int)?
        for (i, limit) in limits.enumerated() {
            var attempt = body
            if let limit { attempt["reasoning"] = ["effort": limit] }
            r.httpBody = try JSONSerialization.data(withJSONObject: attempt)
            let (stream, response) = try await URLSession.shared.bytes(for: r)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            opened = (stream, code)
            if (code != 400 && code != 422) || i == limits.count - 1 { break }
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
                if let t = delta?["content"] as? String, !t.isEmpty { out.yield(.text(t)) }
                if choice["finish_reason"] as? String == "length" { out.yield(.note("The reply hit the length limit.")) }
            }
        }
    }
}
