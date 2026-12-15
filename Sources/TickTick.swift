import AppKit
import Foundation
import Network
import Security

// MARK: - Keychain

enum Keychain {
    static let service = "com.kaya.desktoppet"

    private static func base(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: key]
    }

    static func set(_ value: String?, for key: String) {
        SecItemDelete(base(key) as CFDictionary)
        guard let v = value, !v.isEmpty else { return }
        var q = base(key)
        q[kSecValueData as String] = Data(v.utf8)
        SecItemAdd(q as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        var q = base(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}

// MARK: - Errors

enum TickTickError: LocalizedError {
    case missingCredentials, unauthorized, http(Int), oauth(String), timeout, denied, cancelled

    var errorDescription: String? {
        switch self {
        case .missingCredentials: return "Add your TickTick Client ID and Secret first."
        case .unauthorized: return "TickTick needs reconnecting."
        case .http(let c): return "TickTick replied with an error (\(c))."
        case .oauth(let m): return "TickTick sign-in failed. \(m)"
        case .timeout: return "Sign-in timed out after 2 minutes. Click Sign in to try again."
        case .denied: return "TickTick access wasn't approved."
        case .cancelled: return "Sign-in cancelled."
        }
    }
}

// MARK: - API client

final class TickTickClient: @unchecked Sendable {
    static let port: UInt16 = 47615
    static let redirectURI = "http://localhost:47615/callback"
    private let api = "https://api.ticktick.com/open/v1"

    private var cachedToken: String?
    private var tokenLoaded = false
    /// The browser sign-in currently waiting for TickTick's redirect, if any.
    @MainActor private var pendingSignIn: OAuthCallbackServer?

    /// Stop waiting for the browser sign-in (Settings' Cancel button).
    @MainActor func cancelSignIn() {
        pendingSignIn?.cancel()
        pendingSignIn = nil
    }

    var token: String? {
        if !tokenLoaded { cachedToken = Keychain.get("ttAccessToken"); tokenLoaded = true }
        return cachedToken
    }
    var isConnected: Bool { token != nil }

    func setToken(_ t: String?) {
        Keychain.set(t, for: "ttAccessToken")
        cachedToken = t
        tokenLoaded = true
    }
    func disconnect() { setToken(nil) }

    /// Connect with a TickTick API key (Settings → Account → API Token). It's used as a bearer token.
    func connect(apiKey: String) async throws {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw TickTickError.missingCredentials }
        let previous = token
        setToken(key)
        do {
            _ = try await request("/project")       // proves the key works
        } catch {
            setToken(previous)
            if case TickTickError.unauthorized = error {
                throw TickTickError.oauth("That API key wasn't accepted.")
            }
            throw error
        }
    }

    /// True when build.sh baked in Ani's TickTick app keys (from ~/.config/kaya/ticktick.env),
    /// so Settings can offer a one-click "Sign in with TickTick".
    static var hasBuiltInKeys: Bool {
        !BuiltInTickTick.clientID.isEmpty && !BuiltInTickTick.secret.isEmpty
    }

    /// One-click sign-in with the built-in app keys: the user just signs in to their own TickTick account.
    @MainActor
    func signIn() async throws {
        try await connect(clientID: BuiltInTickTick.clientID, secret: BuiltInTickTick.secret)
    }

    // OAuth: open the browser, catch the redirect on localhost, swap the code for a token.
    @MainActor
    func connect(clientID: String, secret: String) async throws {
        guard !clientID.isEmpty, !secret.isEmpty else { throw TickTickError.missingCredentials }
        let state = UUID().uuidString
        var comps = URLComponents(string: "https://ticktick.com/oauth/authorize")!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "scope", value: "tasks:read tasks:write"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
        ]
        let authURL = comps.url!
        // A new attempt replaces any older one still waiting, so the port is free again.
        cancelSignIn()
        let server = OAuthCallbackServer(port: Self.port)
        pendingSignIn = server
        defer { if pendingSignIn === server { pendingSignIn = nil } }
        let code = try await server.waitForCode(state: state) {
            NSWorkspace.shared.open(authURL)
        }
        try await exchange(code: code, clientID: clientID, secret: secret)
    }

    private func exchange(code: String, clientID: String, secret: String) async throws {
        var req = URLRequest(url: URL(string: "https://ticktick.com/oauth/token")!)
        req.httpMethod = "POST"
        req.setValue("Basic " + Data("\(clientID):\(secret)".utf8).base64EncodedString(),
                     forHTTPHeaderField: "Authorization")
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let form: [(String, String)] = [
            ("client_id", clientID), ("client_secret", secret), ("code", code),
            ("grant_type", "authorization_code"), ("scope", "tasks:read tasks:write"),
            ("redirect_uri", Self.redirectURI),
        ]
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        req.httpBody = form
            .map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0.1)" }
            .joined(separator: "&").data(using: .utf8)

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw TickTickError.oauth(String(data: data, encoding: .utf8) ?? "")
        }
        struct TokenResp: Decodable { let access_token: String }
        setToken(try JSONDecoder().decode(TokenResp.self, from: data).access_token)
    }

    // MARK: requests

    private func request(_ path: String, method: String = "GET", json: [String: Any]? = nil) async throws -> Data {
        guard let token else { throw TickTickError.unauthorized }
        var req = URLRequest(url: URL(string: api + path)!)
        req.httpMethod = method
        req.timeoutInterval = 20
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let json {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: json)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 || code == 403 { throw TickTickError.unauthorized }
        guard (200..<300).contains(code) else { throw TickTickError.http(code) }
        return data
    }

    private struct TTProject: Decodable { let id: String; let name: String; let closed: Bool? }
    private struct TTTask: Decodable {
        let id: String
        let projectId: String
        let title: String?
        let dueDate: String?
        let startDate: String?
        let isAllDay: Bool?
        let priority: Int?
        let status: Int?
        let timeZone: String?
    }
    private struct TTData: Decodable { let tasks: [TTTask]? }

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSZ"
        return f
    }()

    private static func due(_ t: TTTask) -> Date? {
        guard let s = t.dueDate ?? t.startDate, let d = dateFmt.date(from: s) else { return nil }
        if t.isAllDay == true {
            // All-day dates are midnight in the task's own zone: keep the calendar day, use local midnight.
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: t.timeZone ?? "") ?? .current
            let c = cal.dateComponents([.year, .month, .day], from: d)
            return Calendar.current.date(from: c)
        }
        return d
    }

    /// All open tasks across Inbox and every open list. Only dated ones unless `includeUndated`.
    func fetchTasks(includeUndated: Bool = false) async throws -> [KTask] {
        let projects = try JSONDecoder().decode([TTProject].self, from: try await request("/project"))
        var names = ["inbox": "Inbox"]
        var ids = ["inbox"]
        for p in projects where p.closed != true {
            names[p.id] = p.name
            ids.append(p.id)
        }

        let all: [KTask] = await withTaskGroup(of: [KTask].self) { group in
            for pid in ids {
                group.addTask {
                    guard let d = try? await self.request("/project/\(pid)/data"),
                          let parsed = try? JSONDecoder().decode(TTData.self, from: d) else { return [] }
                    return (parsed.tasks ?? []).compactMap { t in
                        guard (t.status ?? 0) == 0 else { return nil }
                        let due = Self.due(t)
                        if due == nil && !includeUndated { return nil }
                        return KTask(id: t.id, projectId: t.projectId,
                                     projectName: names[pid] ?? (t.projectId.hasPrefix("inbox") ? "Inbox" : ""),
                                     title: (t.title ?? "").isEmpty ? "Untitled task" : t.title!,
                                     due: due, isAllDay: t.isAllDay ?? false, priority: t.priority ?? 0)
                    }
                }
            }
            var out: [KTask] = []
            for await chunk in group { out += chunk }
            return out
        }
        var seen = Set<String>()
        return all.filter { seen.insert($0.id).inserted }
    }

    func complete(_ task: KTask) async throws {
        _ = try await request("/project/\(task.projectId)/task/\(task.id)/complete", method: "POST")
    }

    private static let sendFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        return f
    }()

    /// Adds a task to the TickTick Inbox. A timed task gets a reminder at its due time;
    /// an all-day task gets one at 9am that day, so it actually nudges you.
    func createTask(title: String, due: Date?, isAllDay: Bool) async throws {
        var body: [String: Any] = ["title": title]
        if let due {
            let day = isAllDay ? Calendar.current.startOfDay(for: due) : due
            let stamp = Self.sendFmt.string(from: day)
            body["startDate"] = stamp
            body["dueDate"] = stamp
            body["isAllDay"] = isAllDay
            body["timeZone"] = TimeZone.current.identifier
            body["reminders"] = [isAllDay ? "TRIGGER:P0DT9H0M0S" : "TRIGGER:PT0S"]
        }
        _ = try await request("/task", method: "POST", json: body)
    }
}

// MARK: - Tiny localhost listener for the OAuth redirect

final class OAuthCallbackServer: @unchecked Sendable {
    private let port: UInt16
    private var listener: NWListener?
    private var finished = false
    private var stop: ((Error) -> Void)?
    /// How long to wait for the user to approve in the browser before giving up.
    static let timeout: TimeInterval = 120

    init(port: UInt16) { self.port = port }

    @MainActor
    func waitForCode(state expected: String, onReady: @escaping @MainActor () -> Void) async throws -> String {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<String, Error>) in
            func finish(_ r: Result<String, Error>) {
                guard !finished else { return }
                finished = true
                listener?.cancel()
                stop = nil
                cont.resume(with: r)
            }
            stop = { finish(.failure($0)) }
            do {
                let params = NWParameters.tcp
                params.requiredInterfaceType = .loopback
                let l = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
                listener = l
                l.stateUpdateHandler = { st in
                    switch st {
                    case .ready: MainActor.assumeIsolated { onReady() }
                    case .failed(let e): finish(.failure(e))
                    default: break
                    }
                }
                l.newConnectionHandler = { conn in
                    conn.start(queue: .main)
                    conn.receive(minimumIncompleteLength: 1, maximumLength: 32_768) { data, _, _, _ in
                        let req = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                        let target = req.components(separatedBy: "\r\n").first?
                            .split(separator: " ").dropFirst().first.map(String.init) ?? ""
                        let comps = URLComponents(string: "http://localhost" + target)
                        let isCallback = comps?.path == "/callback"
                        let q = { (n: String) in comps?.queryItems?.first { $0.name == n }?.value }
                        let code = q("code"), st = q("state")
                        let ok = isCallback && code != nil && st == expected

                        let body = Self.page(ok: ok)
                        let head = isCallback ? "HTTP/1.1 200 OK" : "HTTP/1.1 404 Not Found"
                        let resp = "\(head)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                        conn.send(content: resp.data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })

                        guard isCallback else { return }
                        if ok, let code { finish(.success(code)) } else { finish(.failure(TickTickError.denied)) }
                    }
                }
                l.start(queue: .main)
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.timeout) { finish(.failure(TickTickError.timeout)) }
            } catch {
                finish(.failure(error))
            }
        }
    }

    /// Give up waiting now; waitForCode throws TickTickError.cancelled.
    @MainActor func cancel() { stop?(TickTickError.cancelled) }

    private static func page(ok: Bool) -> String {
        let msg = ok ? "Kaya is connected to TickTick. You can close this tab." : "That didn't work. Head back to Kaya and try again."
        return """
        <!doctype html><html><head><meta charset="utf-8"><title>Kaya</title>
        <style>body{font:600 18px -apple-system,system-ui;background:#FFFBF4;color:#1E1F2E;display:grid;place-items:center;height:100vh;margin:0}
        div{border:1.5px solid #1E1F2E;border-radius:18px;padding:28px 34px;background:#fff;box-shadow:0 6px 0 #1E1F2E}
        b{color:#F0703F}</style></head><body><div><b>Kaya</b> &nbsp;\(msg)</div></body></html>
        """
    }
}
