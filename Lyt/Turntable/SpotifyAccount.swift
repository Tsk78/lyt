import AppKit
import CryptoKit
import Network
import Observation
import os
import Security

/// Signing in to Spotify, only to read what's queued up next. Spotify's AppleScript has no queue, so this goes
/// through Spotify's Web API with your own developer app's client ID (PKCE: no secret is kept anywhere).
/// The refresh token lives in the Keychain; tokens are never logged.
@MainActor
@Observable
final class SpotifyAccount {
    nonisolated static let log = Logger(subsystem: "io.github.tsk78.lyt", category: "spotify-account")
    /// What to paste into the developer app's Redirect URIs.
    nonisolated static let redirect = "http://127.0.0.1:43117/callback"
    nonisolated static let port: UInt16 = 43117
    private static let clientKey = "lyt.spotify.clientID"
    private static let keychainService = "io.github.tsk78.lyt.spotify"

    enum State: Equatable { case signedOut, waiting, signedIn, failed(String) }

    var clientID: String {
        didSet { UserDefaults.standard.set(clientID.trimmingCharacters(in: .whitespaces), forKey: Self.clientKey) }
    }
    private(set) var state: State = .signedOut

    @ObservationIgnored private var access: (token: String, until: Date)?
    /// Read from the Keychain once per launch, then kept here, so macOS asks at most once.
    @ObservationIgnored private var refreshToken: String?
    /// One renewal at a time: queue reads that start together share it.
    @ObservationIgnored private var renewing: Task<String?, Never>?
    @ObservationIgnored private var catcher: LoopbackCatcher?

    init() {
        clientID = UserDefaults.standard.string(forKey: Self.clientKey) ?? ""
        // only whether the item is there: reading its secret would ask for the Keychain password at every launch
        if !DemoSong.on, Keychain.exists(Self.keychainService) { state = .signedIn }
    }

    // MARK: - signing in

    func signIn() {
        let id = clientID.trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty else { state = .failed("Paste your client ID first."); return }
        catcher?.stop()
        let verifier = Self.randomURLSafe(64)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        let nonce = Self.randomURLSafe(16)
        var c = URLComponents(string: "https://accounts.spotify.com/authorize")!
        c.queryItems = [.init(name: "client_id", value: id), .init(name: "response_type", value: "code"),
                        .init(name: "redirect_uri", value: Self.redirect),
                        .init(name: "scope", value: "user-read-currently-playing user-read-playback-state"),
                        .init(name: "code_challenge_method", value: "S256"), .init(name: "code_challenge", value: challenge),
                        .init(name: "state", value: nonce)]
        let catcher = LoopbackCatcher(port: Self.port)
        self.catcher = catcher
        state = .waiting
        Task {
            do {
                try catcher.start()
                NSWorkspace.shared.open(c.url!)
                let reply = try await catcher.next()
                guard reply["state"] == nonce, let code = reply["code"] else {
                    throw Failure(reply["error"] == "access_denied" ? "Spotify sign-in was cancelled." : "Spotify didn't sign you in.")
                }
                try await self.token(["grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirect,
                                      "client_id": id, "code_verifier": verifier])
                state = .signedIn
                Self.log.notice("signed in")
            } catch {
                state = .failed((error as? Failure)?.message ?? "Couldn't reach Spotify.")
                Self.log.error("sign-in failed")
            }
            catcher.stop()
        }
    }

    func signOut() {
        catcher?.stop()
        Keychain.delete(Self.keychainService)
        access = nil; refreshToken = nil; renewing = nil
        state = .signedOut
    }

    // MARK: - the queue

    struct Upcoming: Identifiable, Equatable, Sendable {
        let id: String
        let uri: String
        let title: String
        let artist: String
        let cover: URL?
        /// Seconds.
        let duration: Double?
    }

    /// What Spotify will play next, in order. Nil when it couldn't be read (signed out, offline, nothing playing).
    func queue() async -> [Upcoming]? {
        guard state == .signedIn, let token = await validToken() else { return nil }
        var r = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/queue")!)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await URLSession.shared.data(for: r), let http = resp as? HTTPURLResponse else { return nil }
        if http.statusCode == 401 { access = nil; return nil }
        guard http.statusCode == 200, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["queue"] as? [[String: Any]] else { return http.statusCode == 204 ? [] : nil }
        return items.enumerated().compactMap { k, item in
            guard let uri = item["uri"] as? String, let name = item["name"] as? String else { return nil }
            // a track has artists and an album; a podcast episode has a show
            let artists = (item["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ")
            let show = (item["show"] as? [String: Any])?["name"] as? String
            let images = ((item["album"] as? [String: Any])?["images"] as? [[String: Any]]) ?? (item["images"] as? [[String: Any]]) ?? []
            // the smallest picture that's still at least 200 px across
            let pick = images.filter { ($0["width"] as? Int ?? 640) >= 200 }.min { ($0["width"] as? Int ?? 640) < ($1["width"] as? Int ?? 640) } ?? images.first
            return Upcoming(id: "\(k):\(uri)", uri: uri, title: name, artist: artists ?? show ?? "",
                            cover: (pick?["url"] as? String).flatMap(URL.init(string:)),
                            duration: (item["duration_ms"] as? Double).map { $0 / 1000 })
        }
    }

    // MARK: - tokens

    private func validToken() async -> String? {
        if let a = access, a.until > Date().addingTimeInterval(30) { return a.token }
        if let renewing { return await renewing.value }
        let task = Task<String?, Never> {
            if refreshToken == nil { refreshToken = Keychain.read(Self.keychainService) }
            guard let refresh = refreshToken else { state = .signedOut; return nil }
            do {
                try await token(["grant_type": "refresh_token", "refresh_token": refresh, "client_id": clientID.trimmingCharacters(in: .whitespaces)])
                return access?.token
            } catch let f as Failure where f.message == Failure.revoked {
                signOut()
                return nil
            } catch {
                return nil
            }
        }
        renewing = task
        let t = await task.value
        renewing = nil
        return t
    }

    private func token(_ form: [String: String]) async throws {
        var r = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var c = URLComponents()
        c.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        r.httpBody = c.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (data, resp) = try await URLSession.shared.data(for: r)
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let token = json["access_token"] as? String else {
            if json["error"] as? String == "invalid_grant" { throw Failure(Failure.revoked) }
            if json["error"] as? String == "invalid_client" { throw Failure("Spotify doesn't know that client ID.") }
            throw Failure("Spotify didn't sign you in.")
        }
        access = (token, Date().addingTimeInterval(TimeInterval(json["expires_in"] as? Int ?? 3600)))
        // Spotify may hand over a new refresh token; it's written only when it actually changed
        if let refresh = json["refresh_token"] as? String, refresh != refreshToken {
            refreshToken = refresh
            Keychain.save(refresh, service: Self.keychainService)
        }
    }

    private struct Failure: Error {
        static let revoked = "revoked"
        let message: String
        init(_ m: String) { message = m }
    }

    private static func randomURLSafe(_ n: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: n)
        _ = SecRandomCopyBytes(kSecRandomDefault, n, &bytes)
        return String(Data(bytes).base64URL.prefix(n))
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// One generic password per service, for this user.
private enum Keychain {
    static func read(_ service: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func exists(_ service: String) -> Bool {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }

    /// Changes the item in place when it's there (one prompt at most), and adds it when it isn't.
    static func save(_ value: String, service: String) {
        let match: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        let status = SecItemUpdate(match as CFDictionary, [kSecValueData as String: Data(value.utf8)] as CFDictionary)
        guard status == errSecItemNotFound else { return }
        var add = match
        add[kSecAttrAccount as String] = "refresh"
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }

    static func delete(_ service: String) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service] as CFDictionary)
    }
}

/// Waits on 127.0.0.1 for the browser to come back from Spotify's sign-in page, answers with a short page, and hands
/// over the query (code, state or error). Stops after one answer or two minutes.
private final class LoopbackCatcher: @unchecked Sendable {
    private let port: UInt16
    private let queue = DispatchQueue(label: "lyt.spotify.loopback")
    private var listener: NWListener?
    private var waiting: CheckedContinuation<[String: String], Error>?
    private var result: Result<[String: String], Error>?

    init(port: UInt16) { self.port = port }

    func start() throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        params.allowLocalEndpointReuse = true
        let l = try NWListener(using: params)
        l.newConnectionHandler = { [weak self] c in self?.serve(c) }
        l.stateUpdateHandler = { [weak self] s in if case .failed(let e) = s { self?.finish(.failure(e)) } }
        l.start(queue: queue)
        listener = l
        queue.asyncAfter(deadline: .now() + 120) { [weak self] in self?.finish(.failure(CancellationError())) }
    }

    func next() async throws -> [String: String] {
        try await withCheckedThrowingContinuation { c in
            queue.async {
                if let r = self.result { c.resume(with: r) } else { self.waiting = c }
            }
        }
    }

    func stop() { queue.async { self.listener?.cancel(); self.listener = nil } }

    private func serve(_ c: NWConnection) {
        c.start(queue: queue)
        c.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            // "GET /callback?code=…&state=… HTTP/1.1"
            let target = request.split(separator: " ").dropFirst().first.map(String.init) ?? ""
            guard target.hasPrefix("/callback") else {
                c.send(content: Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8),
                       completion: .contentProcessed { _ in c.cancel() })
                return
            }
            var query: [String: String] = [:]
            for item in URLComponents(string: target)?.queryItems ?? [] { query[item.name] = item.value ?? "" }
            let ok = query["code"] != nil
            let page = """
            <!doctype html><meta charset="utf-8"><title>Lyt</title>
            <body style="font:16px -apple-system;background:#16110f;color:#eadfd3;display:grid;place-items:center;height:90vh">
            <p>\(ok ? "Lyt can see your queue now. You can close this tab." : "Spotify didn't sign you in. You can close this tab and try again from Lyt.")</p>
            """
            let body = Data(page.utf8)
            let head = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            c.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in c.cancel() })
            self?.finish(.success(query))
        }
    }

    private func finish(_ r: Result<[String: String], Error>) {
        guard result == nil else { return }
        result = r
        listener?.cancel(); listener = nil
        waiting?.resume(with: r); waiting = nil
    }
}
