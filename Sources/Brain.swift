import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Which AI answers Kaya's chats. Simple requests still go to Apple's on-device model first;
/// everything else goes to the brain picked in Settings ("brain").
enum BrainKind: String, CaseIterable, Identifiable {
    case hermes, apple, claudeCode, claude, gemini, openrouter

    var id: String { rawValue }
    static let storageKey = "brain"

    static var current: BrainKind {
        BrainKind(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .hermes
    }

    var label: String {
        switch self {
        case .hermes: return "Hermes"
        case .apple: return "Apple"
        case .claudeCode: return "Claude"   // your Claude plan, through Claude Code
        case .claude: return "Claude"
        case .gemini: return "Gemini"
        case .openrouter: return "OpenRouter"
        }
    }

    /// Answered by Kaya herself with the memory kept on this Mac (everything but Hermes).
    var isCloud: Bool { self != .hermes }
    /// Needs the user's API key.
    var needsKey: Bool { self == .claude || self == .gemini || self == .openrouter }

    /// Keychain account for this provider's API key.
    var keyAccount: String { "brainKey.\(rawValue)" }
    /// UserDefaults key for the chosen model.
    var modelDefaultsKey: String { "brainModel.\(rawValue)" }

    /// The cheapest model, used until the user picks another. OpenRouter's is looked up from its price list.
    var cheapestModel: String {
        switch self {
        case .claudeCode: return "haiku"
        case .claude: return "claude-haiku-5-5"
        case .gemini: return "gemini-flash-lite-latest"
        case .openrouter, .hermes, .apple: return ""
        }
    }

    var keyPage: URL? {
        switch self {
        case .claude: return URL(string: "https://console.anthropic.com/settings/keys")
        case .gemini: return URL(string: "https://aistudio.google.com/apikey")
        case .openrouter: return URL(string: "https://openrouter.ai/settings/keys")
        case .hermes, .apple, .claudeCode: return nil
        }
    }

    var model: String {
        get {
            let m = UserDefaults.standard.string(forKey: modelDefaultsKey)?.trimmingCharacters(in: .whitespaces) ?? ""
            return m.isEmpty ? cheapestModel : m
        }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: modelDefaultsKey) }
    }
}

/// One model in a provider's list, cheapest first.
struct BrainModel: Identifiable, Hashable {
    let id: String
    let label: String
    /// From a well-known maker, so it can be picked automatically as the cheapest default.
    var featured = true
    var isFree: Bool { label.hasSuffix("· free") }
}

/// One message Kaya remembers.
struct BrainTurn: Codable, Equatable {
    var role: String      // "user" or "assistant"
    var text: String
    var at: Date = Date()
}

/// Talks to Claude, Gemini or OpenRouter with the user's own API key (kept in the Keychain).
/// None of them remember anything between requests, so Kaya sends the memory along each time (see BrainMemory).
enum CloudBrain {
    enum Failure: LocalizedError {
        case noKey(BrainKind), badKey(BrainKind), noModel, http(BrainKind, Int, String), empty(BrainKind), refused(BrainKind)
        case appleUnavailable, apple(String)
        var errorDescription: String? {
            switch self {
            case .noKey(let b): return "Add your \(b.label) API key in Settings → Brain."
            case .badKey(let b): return "\(b.label) didn't accept the API key. Check it in Settings → Brain."
            case .noModel: return "Pick a model in Settings → Brain."
            case .http(let b, let code, let msg):
                if code == 429 { return "\(b.label) says I'm asking too often, or the account is out of credit. Try again in a bit." }
                return msg.isEmpty ? "\(b.label) couldn't answer that (error \(code))." : "\(b.label): \(msg)"
            case .empty(let b): return "\(b.label) sent back an empty answer."
            case .refused(let b): return "\(b.label) declined to answer that one."
            case .appleUnavailable: return "Apple's on-device model isn't available on this Mac. It needs macOS 26 with Apple Intelligence on. Pick another brain in Settings → Brain."
            case .apple(let why): return why.isEmpty ? "Apple's model couldn't answer that." : "Apple's model couldn't answer that: \(why)"
            }
        }
    }

    // MARK: Keys

    private static var keyCache: [BrainKind: String] = [:]
    private static let lock = NSLock()

    /// Read once per launch, so the Keychain isn't asked on every message.
    static func key(_ b: BrainKind) -> String? {
        lock.lock(); defer { lock.unlock() }
        if let k = keyCache[b] { return k.isEmpty ? nil : k }
        let k = Keychain.get(b.keyAccount) ?? ""
        keyCache[b] = k
        return k.isEmpty ? nil : k
    }

    static func setKey(_ value: String?, for b: BrainKind) {
        let v = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        Keychain.set(v.isEmpty ? nil : v, for: b.keyAccount)
        lock.lock(); keyCache[b] = v; lock.unlock()
    }

    static func hasKey(_ b: BrainKind) -> Bool { !b.needsKey || key(b) != nil }

    // MARK: Asking

    /// `history` is the earlier conversation (oldest first); `user` is the new message.
    static func ask(_ b: BrainKind, system: String, history: [BrainTurn], user: String,
                    maxTokens: Int = 2048) async throws -> String {
        if b == .apple { return try await AppleBrain.ask(system: system, history: history, user: user) }
        if b == .claudeCode { return try await ClaudeCodeBrain.ask(system: system, history: history, user: user) }
        guard let key = key(b) else { throw Failure.noKey(b) }
        var model = b.model
        if model.isEmpty, b == .openrouter {
            model = (try? await models(.openrouter).first { $0.featured && !$0.isFree }?.id) ?? ""
            if !model.isEmpty { b.model = model }
        }
        guard !model.isEmpty else { throw Failure.noModel }
        let turns = tidy(history + [BrainTurn(role: "user", text: user)])

        switch b {
        case .claude:
            var req = request("https://api.anthropic.com/v1/messages")
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
            req.httpBody = try json([
                "model": model,
                "max_tokens": maxTokens,
                "system": system,
                "messages": turns.map { ["role": $0.role, "content": $0.text] },
            ])
            let obj = try await send(req, b)
            if (obj["stop_reason"] as? String) == "refusal" { throw Failure.refused(b) }
            let blocks = obj["content"] as? [[String: Any]] ?? []
            return try nonEmpty(blocks.filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }.joined(separator: "\n"), b)

        case .gemini:
            let name = model.hasPrefix("models/") ? String(model.dropFirst(7)) : model
            let path = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
            var req = request("https://generativelanguage.googleapis.com/v1beta/models/\(path):generateContent")
            req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            req.httpBody = try json([
                "systemInstruction": ["parts": [["text": system]]],
                "contents": turns.map { ["role": $0.role == "assistant" ? "model" : "user", "parts": [["text": $0.text]]] },
                "generationConfig": ["maxOutputTokens": maxTokens],
            ])
            let obj = try await send(req, b)
            let cand = (obj["candidates"] as? [[String: Any]])?.first
            if (cand?["finishReason"] as? String) == "SAFETY" { throw Failure.refused(b) }
            let parts = (cand?["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
            return try nonEmpty(parts.filter { ($0["thought"] as? Bool) != true }
                .compactMap { $0["text"] as? String }.joined(), b)

        case .openrouter:
            var req = request("https://openrouter.ai/api/v1/chat/completions")
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            req.setValue("Kaya", forHTTPHeaderField: "X-Title")
            var body: [String: Any] = [
                "model": model,
                "max_tokens": maxTokens,
                "messages": [["role": "system", "content": system]] + turns.map { ["role": $0.role, "content": $0.text] },
            ]
            if UserDefaults.standard.object(forKey: "openrouterPrivate") as? Bool ?? true {
                body["provider"] = ["data_collection": "deny"]
            }
            req.httpBody = try json(body)
            let obj = try await send(req, b)
            let msg = ((obj["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])
            return try nonEmpty(msg?["content"] as? String ?? "", b)

        case .hermes, .apple, .claudeCode:
            return try await Hermes.ask(system + "\n\n" + user)
        }
    }

    /// Providers want user and assistant turns to alternate, starting with the user.
    private static func tidy(_ turns: [BrainTurn]) -> [BrainTurn] {
        var out: [BrainTurn] = []
        for t in turns where !t.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let last = out.last, last.role == t.role {
                out[out.count - 1].text += "\n\n" + t.text
            } else if out.isEmpty && t.role != "user" {
                continue
            } else {
                out.append(t)
            }
        }
        return out
    }

    // MARK: Model lists

    /// The provider's models, cheapest first. Claude and Gemini need the key to list; OpenRouter's list is public.
    static func models(_ b: BrainKind) async throws -> [BrainModel] {
        switch b {
        case .claude:
            guard let key = key(b) else { throw Failure.noKey(b) }
            var req = request("https://api.anthropic.com/v1/models?limit=100", method: "GET")
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
            let data = try await send(req, b)["data"] as? [[String: Any]] ?? []
            let all = data.compactMap { m -> (BrainModel, Int)? in
                guard let id = m["id"] as? String else { return nil }
                let tier = ["haiku", "sonnet", "opus", "fable", "mythos"].firstIndex { id.contains($0) } ?? 9
                return (BrainModel(id: id, label: m["display_name"] as? String ?? id), tier)
            }
            // The API lists newest first; keep that order within each tier.
            return all.enumerated().sorted { x, y in
                x.element.1 != y.element.1 ? x.element.1 < y.element.1 : x.offset < y.offset
            }.map { $0.element.0 }

        case .gemini:
            guard let key = key(b) else { throw Failure.noKey(b) }
            var req = request("https://generativelanguage.googleapis.com/v1beta/models?pageSize=200", method: "GET")
            req.setValue(key, forHTTPHeaderField: "x-goog-api-key")
            let data = try await send(req, b)["models"] as? [[String: Any]] ?? []
            let skip = ["embed", "image", "tts", "audio", "live", "robotics", "computer", "aqa", "gemma", "learnlm", "veo", "imagen"]
            let usable = data.compactMap { m -> (BrainModel, Int)? in
                guard let full = m["name"] as? String,
                      (m["supportedGenerationMethods"] as? [String] ?? []).contains("generateContent") else { return nil }
                let id = full.hasPrefix("models/") ? String(full.dropFirst(7)) : full
                guard id.hasPrefix("gemini"), !skip.contains(where: { id.contains($0) }) else { return nil }
                let tier = id.contains("flash-lite") ? 0 : id.contains("flash") ? 1 : id.contains("pro") ? 2 : 3
                return (BrainModel(id: id, label: m["displayName"] as? String ?? id), tier)
            }
            var list = usable.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.id > $1.0.id }.map(\.0)
            // The "-latest" alias always points at Google's newest Flash-Lite, so it's the default.
            if let i = list.firstIndex(where: { $0.id == b.cheapestModel }), i != 0 {
                list.insert(list.remove(at: i), at: 0)
            }
            return list

        case .openrouter:
            let req = request("https://openrouter.ai/api/v1/models", method: "GET")
            let data = try await send(req, b)["data"] as? [[String: Any]] ?? []
            // Every model is listed (and searchable), but only well-known makers' models are picked
            // automatically as the cheapest, so the default isn't a tiny or experimental model.
            let makers = ["anthropic/", "google/", "openai/", "meta-llama/", "mistralai/", "deepseek/", "qwen/", "x-ai/", "microsoft/", "amazon/"]
            let priced = data.compactMap { m -> (BrainModel, Double)? in
                guard let id = m["id"] as? String, let p = m["pricing"] as? [String: Any] else { return nil }
                let input = Double(p["prompt"] as? String ?? "") ?? -1
                let output = Double(p["completion"] as? String ?? "") ?? -1
                guard input >= 0, output >= 0 else { return nil }
                let name = m["name"] as? String ?? id
                let price = input == 0 && output == 0 ? "free"
                    : String(format: "$%.2f / $%.2f per M", input * 1e6, output * 1e6)
                return (BrainModel(id: id, label: "\(name) · \(price)", featured: makers.contains { id.hasPrefix($0) }),
                        input * 3 + output)  // typical chat: ~3x more in than out
            }
            return priced.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0.id < $1.0.id }.map(\.0)

        case .claudeCode:
            return ClaudeCodeBrain.models

        case .hermes, .apple:
            return []
        }
    }

    /// Checks a key by asking the provider for something cheap that needs it.
    static func checkKey(_ b: BrainKind) async throws {
        switch b {
        case .claude, .gemini: _ = try await models(b)
        case .openrouter:
            guard let key = key(b) else { throw Failure.noKey(b) }
            var req = request("https://openrouter.ai/api/v1/key", method: "GET")
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            _ = try await send(req, b)
        case .claudeCode: try await ClaudeCodeBrain.checkSignIn()
        case .hermes, .apple: break
        }
    }

    // MARK: HTTP

    private static func request(_ url: String, method: String = "POST") -> URLRequest {
        var r = URLRequest(url: URL(string: url)!, timeoutInterval: 90)
        r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return r
    }

    private static func json(_ obj: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: obj)
    }

    private static func send(_ req: URLRequest, _ b: BrainKind) async throws -> [String: Any] {
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200..<300).contains(code) else {
            var msg = ((obj["error"] as? [String: Any])?["message"] as? String) ?? ""
            if code == 401 || code == 403 || (code == 400 && msg.lowercased().contains("api key")) { throw Failure.badKey(b) }
            if msg.count > 160 { msg = String(msg.prefix(160)) + "…" }
            throw Failure.http(b, code, msg)
        }
        return obj
    }

    private static func nonEmpty(_ s: String, _ b: BrainKind) throws -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { throw Failure.empty(b) }
        return t
    }
}

/// Apple's on-device model (Foundation Models, macOS 26+): free and private, nothing leaves the Mac.
/// Its context is small (about 4,000 tokens), so it gets only the last few messages and a trimmed memory.
enum AppleBrain {
    static var isAvailable: Bool { LocalIntents.isAvailable }

    static func ask(system: String, history: [BrainTurn], user: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            let past = history.suffix(6)
                .map { "\($0.role == "user" ? "User" : "You"): \(String($0.text.prefix(500)))" }
                .joined(separator: "\n")
            let prompt = past.isEmpty ? user
                : "Recent conversation:\n\(past)\n\nThe user's new message:\n\(user)"
            let session = LanguageModelSession(instructions: String(system.prefix(5000)))
            do {
                let r = try await session.respond(to: prompt)
                let text = r.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty { throw CloudBrain.Failure.empty(.apple) }
                return text
            } catch let e as CloudBrain.Failure {
                throw e
            } catch {
                throw CloudBrain.Failure.apple(error.localizedDescription)
            }
        }
        #endif
        throw CloudBrain.Failure.appleUnavailable
    }
}
