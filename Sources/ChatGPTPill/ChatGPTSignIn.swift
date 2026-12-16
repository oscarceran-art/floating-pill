import AppKit
import Combine
import CryptoKit
import Network
import Security

enum ConnectionKeychain {
    private static let service = "io.github.oscarceran-art.floating-pill.openai"

    private static func query(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service, kSecAttrAccount as String: key]
    }

    static func read(_ key: String) -> Data? {
        var options = query(key)
        options[kSecReturnData as String] = true
        options[kSecMatchLimit as String] = kSecMatchLimitOne
        var data: CFTypeRef?
        guard SecItemCopyMatching(options as CFDictionary, &data) == errSecSuccess else { return nil }
        return data as? Data
    }

    static func save(_ data: Data?, as key: String) throws {
        let options = query(key)
        let status: OSStatus
        if let data {
            let values = [kSecValueData as String: data]
            let updated = SecItemUpdate(options as CFDictionary, values as CFDictionary)
            status = updated == errSecItemNotFound
                ? SecItemAdd(options.merging(values) { _, new in new } as CFDictionary, nil) : updated
        } else {
            let deleted = SecItemDelete(options as CFDictionary)
            status = deleted == errSecItemNotFound ? errSecSuccess : deleted
        }
        guard status == errSecSuccess else { throw ConnectionError.failed("Couldn’t update macOS Keychain (\(status)).") }
    }

    static func text(_ key: String) -> String? { read(key).flatMap { String(data: $0, encoding: .utf8) } }
}

struct ChatGPTAccount: Codable, Identifiable {
    let id: String
    let subject: String
    let email: String?
    var tokens: OAuthTokens?

    var label: String { email.map { "\($0) · \(id.suffix(5))" } ?? "ChatGPT · \(id.suffix(5))" }
}

struct OAuthTokens: Codable {
    let accessToken: String
    let refreshToken: String?
    let idToken: String?
    let scope: String?
    let expiresIn: Int
    var receivedAt: Date?

    var expiry: Date { (receivedAt ?? .distantPast).addingTimeInterval(TimeInterval(expiresIn)) }
    var canUsePlan: Bool { scope?.split(separator: " ").contains("chatgpt.tokens.use.direct") == true }
}

enum ChatProfile: Codable, Equatable {
    case subscription(registration: String, subject: String)
    case apiKey(fingerprint: String)

    var mode: ConnectionMode {
        switch self {
        case .subscription: return .subscription
        case .apiKey: return .apiKey
        }
    }

    static func fingerprint(_ key: String) -> String {
        Data(SHA256.hash(data: Data(key.utf8))).base64EncodedString()
    }
}

@MainActor
final class OpenAIConnection: ObservableObject {
    @Published var mode: ConnectionMode {
        didSet {
            defaults.set(mode.rawValue, forKey: "connectionMode")
            onChatProfileChange?()
        }
    }
    @Published private(set) var accounts: [ChatGPTAccount] {
        didSet { onChatProfileChange?() }
    }
    @Published var activeAccountID: String? {
        didSet {
            defaults.set(activeAccountID, forKey: "chatGPTAccountID")
            onChatProfileChange?()
        }
    }
    @Published private(set) var hasAPIKey: Bool
    @Published private(set) var hasAdminKey: Bool
    @Published private(set) var billingProject: String
    @Published private(set) var status: String?
    @Published private(set) var authorizing = false
    @Published var showPlanConfirmation = false

    private let defaults: UserDefaults
    private var signInTask: Task<Void, Never>?
    private var refreshTasks: [String: Task<OAuthTokens, Error>] = [:]
    private var apiKeyFingerprint: String?
    var onChatProfileChange: (() -> Void)?
    private var modelCatalog: (account: String, checkedAt: Date, models: [String])?

    var activeAccount: ChatGPTAccount? { accounts.first { $0.id == activeAccountID } }
    var chatProfile: ChatProfile? {
        switch mode {
        case .subscription:
            guard let account = activeAccount, account.tokens?.canUsePlan == true else { return nil }
            return .subscription(registration: account.id, subject: account.subject)
        case .apiKey:
            return apiKeyFingerprint.map { .apiKey(fingerprint: $0) }
        }
    }
    var ready: Bool { chatProfile != nil }

    init(defaults: UserDefaults = .standard, loadCredentials: Bool = true,
         mockAccounts: [ChatGPTAccount] = [], mockAPIKey: String? = nil) {
        self.defaults = defaults
        mode = defaults.string(forKey: "connectionMode").flatMap(ConnectionMode.init(rawValue:)) ?? .subscription
        activeAccountID = defaults.string(forKey: "chatGPTAccountID")
        billingProject = defaults.string(forKey: "billingProject") ?? ""
        accounts = loadCredentials ? (ConnectionKeychain.read("accounts").flatMap {
            try? JSONDecoder().decode([ChatGPTAccount].self, from: $0)
        } ?? []) : mockAccounts
        let key = loadCredentials ? ConnectionKeychain.text("apiKey") : mockAPIKey
        apiKeyFingerprint = key.map(ChatProfile.fingerprint)
        hasAPIKey = key != nil
        hasAdminKey = loadCredentials && ConnectionKeychain.text("costsKey") != nil
    }

    func saveAPIKey(_ key: String) {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try ConnectionKeychain.save(value.isEmpty ? nil : Data(value.utf8), as: "apiKey")
            apiKeyFingerprint = value.isEmpty ? nil : ChatProfile.fingerprint(value)
            hasAPIKey = !value.isEmpty
            onChatProfileChange?()
            status = nil
        } catch { status = error.localizedDescription }
    }

    func saveBilling(adminKey: String, project: String) {
        do {
            let key = adminKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !key.isEmpty {
                try ConnectionKeychain.save(Data(key.utf8), as: "costsKey")
                hasAdminKey = true
            }
            billingProject = project.trimmingCharacters(in: .whitespacesAndNewlines)
            defaults.set(billingProject, forKey: "billingProject")
            status = nil
        } catch { status = error.localizedDescription }
    }

    func removeBillingKey() {
        do {
            try ConnectionKeychain.save(nil, as: "costsKey")
            hasAdminKey = false
            status = nil
        } catch { status = error.localizedDescription }
    }

    func signIn(account: ChatGPTAccount? = nil) {
        guard !authorizing else { return }
        authorizing = true
        status = nil
        let host: String
        if let existing = defaults.string(forKey: "chatGPTHostID") {
            host = existing
        } else {
            host = "urn:uuid:\(UUID().uuidString.lowercased())"
            defaults.set(host, forKey: "chatGPTHostID")
        }
        signInTask = Task {
            defer { authorizing = false; signInTask = nil }
            do {
                let authorized = try await ChatGPTOAuth.authorize(host: host, returning: account)
                try Task.checkCancellation()
                try persist(authorized)
                activeAccountID = authorized.id
                modelCatalog = nil
                if !defaults.bool(forKey: "showedChatGPTPlanConfirmation") {
                    defaults.set(true, forKey: "showedChatGPTPlanConfirmation")
                    showPlanConfirmation = true
                }
            } catch is CancellationError {
                status = "Sign-in canceled."
            } catch {
                status = error.localizedDescription
            }
        }
    }

    func cancelSignIn() { signInTask?.cancel() }

    func signOut() {
        guard !authorizing, let account = activeAccount else { return }
        authorizing = true
        Task {
            defer { authorizing = false }
            // Let any rotating refresh finish before deciding which token to revoke.
            if let task = refreshTasks[account.id] { _ = try? await task.value }
            var session = accounts.first { $0.id == account.id } ?? account
            status = nil
            if let token = session.tokens?.refreshToken {
                do { try await ChatGPTOAuth.revoke(token: token, client: account.id) }
                catch { status = "Signed out locally. You can revoke the connection in ChatGPT Settings." }
            }
            session.tokens = nil
            do { try persist(session); modelCatalog = nil }
            catch { status = error.localizedDescription }
        }
    }

    func bearer(for profile: ChatProfile) async throws -> String {
        guard chatProfile == profile else { throw ConnectionError.signIn }
        switch profile {
        case .apiKey(let fingerprint):
            guard let key = ConnectionKeychain.text("apiKey"), ChatProfile.fingerprint(key) == fingerprint
            else { throw ConnectionError.apiKey }
            return key
        case .subscription:
            guard !authorizing, let account = activeAccount, let saved = account.tokens, saved.canUsePlan
            else { throw ConnectionError.signIn }
            let tokens: OAuthTokens
            if saved.expiry.timeIntervalSinceNow > 60 {
                tokens = saved
            } else {
                if let task = refreshTasks[account.id] {
                    tokens = try await task.value
                } else {
                    let task = Task { @MainActor in
                        let refreshed = try await ChatGPTOAuth.refresh(account)
                        var updated = account
                        updated.tokens = refreshed
                        try self.persist(updated)
                        return refreshed
                    }
                    refreshTasks[account.id] = task
                    defer { refreshTasks[account.id] = nil }
                    tokens = try await task.value
                }
            }
            try Task.checkCancellation()
            guard chatProfile == profile, !authorizing else { throw ConnectionError.signIn }
            if let catalog = modelCatalog, catalog.account == account.id, Date().timeIntervalSince(catalog.checkedAt) < 300 {
                guard catalog.models.contains(ReplyRequest.luna) else { throw ConnectionError.modelUnavailable }
            } else {
                let models = try await OpenAIClient.availableModels(bearer: tokens.accessToken)
                modelCatalog = (account.id, Date(), models)
                guard models.contains(ReplyRequest.luna) else { throw ConnectionError.modelUnavailable }
            }
            try Task.checkCancellation()
            guard chatProfile == profile, !authorizing else { throw ConnectionError.signIn }
            return tokens.accessToken
        }
    }

    private func persist(_ account: ChatGPTAccount) throws {
        var updated = accounts
        if let index = updated.firstIndex(where: { $0.id == account.id }) {
            updated[index] = account
        } else {
            updated.append(account)
        }
        try ConnectionKeychain.save(try JSONEncoder().encode(updated), as: "accounts")
        accounts = updated
    }
}

enum ChatGPTOAuth {
    private static let issuer = "https://auth.openai.com"
    private static let resource = "https://api.openai.com/v1"
    private static let tokenURL = URL(string: issuer + "/api/accounts/oauth/token")!

    @MainActor
    static func authorize(host: String, returning account: ChatGPTAccount?) async throws -> ChatGPTAccount {
        let state = try random(), nonce = try random(), verifier = try random()
        let channel = try LoopbackCallback(state: state)
        defer { channel.cancel() }
        let redirect = try await channel.redirectURI()
        var url = URLComponents(string: issuer + "/api/accounts/authorize")!
        var parameters = [
            "client_id": account?.id ?? "dynamic_agent_client", "response_type": "code",
            "ext_agent_host_id": host, "redirect_uri": redirect, "resource": resource,
            "scope": "openid profile email offline_access resource.invoke chatgpt.tokens.use.direct",
            "state": state, "nonce": nonce, "code_challenge_method": "S256",
            "code_challenge": Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        ]
        if let account {
            parameters["id_token_hint"] = account.tokens?.idToken
            parameters["login_hint"] = account.email
        } else {
            parameters["agent_name_hint"] = "Floating Pill"
        }
        url.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let browserURL = url.url, NSWorkspace.shared.open(browserURL) else {
            throw ConnectionError.failed("Couldn’t open the browser for ChatGPT sign-in.")
        }
        let callback = try await channel.result()
        try Task.checkCancellation()
        if callback["error"] != nil { throw ConnectionError.failed("ChatGPT didn’t authorize plan usage.") }
        guard let code = callback["code"], !code.isEmpty,
              let client = callback["client_id"] ?? account?.id, !client.isEmpty, client != "dynamic_agent_client",
              account == nil || account?.id == client else {
            throw ConnectionError.failed("ChatGPT returned an incomplete registration. Start sign-in again.")
        }
        let tokens = try await requestTokens([
            "grant_type": "authorization_code", "code": code, "client_id": client,
            "redirect_uri": redirect, "code_verifier": verifier, "resource": resource
        ])
        guard let id = tokens.idToken else { throw ConnectionError.invalidResponse }
        let identity = try await validateIdentity(id, client: client, nonce: nonce)
        guard account == nil || account?.subject == identity.sub else {
            throw ConnectionError.failed("ChatGPT returned a different account from the one selected.")
        }
        guard tokens.canUsePlan else {
            throw ConnectionError.failed("Allow ChatGPT to use your ChatGPT plan during sign-in.")
        }
        return ChatGPTAccount(id: client, subject: identity.sub, email: identity.email, tokens: tokens)
    }

    static func refresh(_ account: ChatGPTAccount) async throws -> OAuthTokens {
        guard let previous = account.tokens, let refresh = previous.refreshToken else { throw ConnectionError.signIn }
        let tokens = try await requestTokens(["grant_type": "refresh_token", "client_id": account.id,
                                              "refresh_token": refresh, "resource": resource])
        let updated = OAuthTokens(accessToken: tokens.accessToken, refreshToken: tokens.refreshToken ?? refresh,
                                  idToken: previous.idToken, scope: tokens.scope ?? previous.scope,
                                  expiresIn: tokens.expiresIn, receivedAt: tokens.receivedAt)
        guard updated.canUsePlan else { throw ConnectionError.signIn }
        return updated
    }

    static func revoke(token: String, client: String) async throws {
        let url = URL(string: issuer + "/api/accounts/oauth/revoke")!
        let (_, response) = try await OpenAIClient.session.data(for: form(url, [
            "token": token, "token_type_hint": "refresh_token", "client_id": client
        ]))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ConnectionError.invalidResponse }
    }

    private static func requestTokens(_ parameters: [String: String]) async throws -> OAuthTokens {
        let (data, response) = try await OpenAIClient.session.data(for: form(tokenURL, parameters))
        guard let status = (response as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else {
            throw ConnectionError.failed("ChatGPT couldn’t authorize the session. Sign in again from Settings.")
        }
        var tokens = try OpenAIClient.decoder.decode(OAuthTokens.self, from: data)
        tokens.receivedAt = Date()
        return tokens
    }

    private static func form(_ url: URL, _ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        request.httpBody = Data(fields.map { key, value in
            "\(key)=\(value.addingPercentEncoding(withAllowedCharacters: allowed)!)"
        }.joined(separator: "&").utf8)
        return request
    }

    private static func random() throws -> String {
        var bytes = Data(count: 32)
        let result = bytes.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, $0.count, $0.baseAddress!) }
        guard result == errSecSuccess else { throw ConnectionError.invalidResponse }
        return bytes.base64URL
    }

    private struct Identity: Decodable {
        let sub: String
        let email: String?
        let iss: String
        let exp: Double
        let nonce: String
        let aud: [String]
        let azp: String?
        enum CodingKeys: String, CodingKey { case sub, email, iss, exp, nonce, aud, azp }

        init(from decoder: Decoder) throws {
            let data = try decoder.container(keyedBy: CodingKeys.self)
            sub = try data.decode(String.self, forKey: .sub)
            email = try data.decodeIfPresent(String.self, forKey: .email)
            iss = try data.decode(String.self, forKey: .iss)
            exp = try data.decode(Double.self, forKey: .exp)
            nonce = try data.decode(String.self, forKey: .nonce)
            azp = try data.decodeIfPresent(String.self, forKey: .azp)
            if let value = try? data.decode(String.self, forKey: .aud) { aud = [value] }
            else { aud = try data.decode([String].self, forKey: .aud) }
        }
    }

    private static func validateIdentity(_ token: String, client: String, nonce: String) async throws -> Identity {
        struct Header: Decodable { let alg: String; let kid: String }
        struct JWKS: Decodable {
            struct Key: Decodable { let kid: String; let kty: String; let n: String?; let e: String? }
            let keys: [Key]
        }

        let segments = token.split(separator: ".")
        guard segments.count == 3, let headerData = Data(base64URL: String(segments[0])),
              let claims = Data(base64URL: String(segments[1])), let signature = Data(base64URL: String(segments[2])),
              let header = try? JSONDecoder().decode(Header.self, from: headerData), header.alg == "RS256"
        else { throw ConnectionError.invalidResponse }
        let (data, response) = try await OpenAIClient.session.data(from: URL(string: issuer + "/.well-known/jwks.json")!)
        try OpenAIClient.check(response, data: data)
        let keys = try JSONDecoder().decode(JWKS.self, from: data).keys
        guard let jwk = keys.first(where: { $0.kid == header.kid && $0.kty == "RSA" }),
              let n = jwk.n.flatMap(Data.init(base64URL:)), let e = jwk.e.flatMap(Data.init(base64URL:)),
              !n.isEmpty, !e.isEmpty else { throw ConnectionError.invalidResponse }
        let publicKey = der(0x30, derInteger(n) + derInteger(e))
        let attributes: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                                         kSecAttrKeyClass as String: kSecAttrKeyClassPublic]
        let signed = Data("\(segments[0]).\(segments[1])".utf8)
        guard let key = SecKeyCreateWithData(publicKey as CFData, attributes as CFDictionary, nil),
              SecKeyVerifySignature(key, .rsaSignatureMessagePKCS1v15SHA256, signed as CFData, signature as CFData, nil)
        else { throw ConnectionError.invalidResponse }
        let identity = try JSONDecoder().decode(Identity.self, from: claims)
        guard identity.iss == issuer, identity.aud.contains(client), !identity.sub.isEmpty,
              identity.aud.count == 1 || identity.azp == client,
              identity.azp == nil || identity.azp == client,
              identity.nonce == nonce, identity.exp > Date().timeIntervalSince1970 else {
            throw ConnectionError.invalidResponse
        }
        return identity
    }

    private static func derInteger(_ value: Data) -> Data {
        let bytes = Data(value.drop(while: { $0 == 0 }))
        if bytes.isEmpty { return der(0x02, Data([0])) }
        return der(0x02, (bytes.first! & 0x80 == 0 ? Data() : Data([0])) + bytes)
    }

    private static func der(_ tag: UInt8, _ bytes: Data) -> Data {
        var length = bytes.count
        if length < 128 { return Data([tag, UInt8(length)]) + bytes }
        var encoded: [UInt8] = []
        while length > 0 {
            encoded.insert(UInt8(length & 0xff), at: 0)
            length >>= 8
        }
        return Data([tag, 0x80 | UInt8(encoded.count)] + encoded) + bytes
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    init?(base64URL: String) {
        let value = base64URL.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        self.init(base64Encoded: value + String(repeating: "=", count: (4 - value.count % 4) % 4))
    }
}

@MainActor
final class LoopbackCallback {
    private var iterator: AsyncThrowingStream<Event, Error>.Iterator
    private let listener: NWListener
    private let continuation: AsyncThrowingStream<Event, Error>.Continuation
    private let timer: Task<Void, Never>

    private enum Event {
        case ready(UInt16)
        case callback([String: String])
    }

    init(state: String) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        self.listener = listener
        let (stream, continuation) = AsyncThrowingStream<Event, Error>.makeStream()
        self.continuation = continuation
        iterator = stream.makeAsyncIterator()
        listener.stateUpdateHandler = { [weak listener] event in
            switch event {
            case .ready:
                if let port = listener?.port?.rawValue { continuation.yield(.ready(port)) }
                else { continuation.finish(throwing: ConnectionError.invalidResponse) }
            case .failed(let error): continuation.finish(throwing: error)
            case .cancelled: continuation.finish()
            default: break
            }
        }
        listener.newConnectionHandler = { connection in
            connection.start(queue: .main)
            Self.receive(connection, state: state, data: Data(), continuation: continuation)
        }
        listener.start(queue: .main)
        timer = Task {
            do {
                try await Task.sleep(for: .seconds(180))
                continuation.finish(throwing: ConnectionError.failed("ChatGPT sign-in timed out."))
            } catch {}
        }
    }

    func redirectURI() async throws -> String {
        guard case .ready(let port) = try await next() else { throw ConnectionError.invalidResponse }
        return "http://127.0.0.1:\(port)/auth/callback"
    }

    func result() async throws -> [String: String] {
        guard case .callback(let values) = try await next() else { throw ConnectionError.invalidResponse }
        return values
    }

    func cancel() {
        timer.cancel()
        listener.cancel()
        continuation.finish()
    }

    private func next() async throws -> Event? {
        var cursor = iterator
        let event = try await cursor.next()
        iterator = cursor
        try Task.checkCancellation()
        return event
    }

    private nonisolated static func receive(_ connection: NWConnection, state: String, data: Data,
                                           continuation: AsyncThrowingStream<Event, Error>.Continuation) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8_192) { chunk, _, complete, error in
            let buffer = data + (chunk ?? Data())
            if let end = buffer.range(of: Data("\r\n".utf8)), buffer.count <= 8_192 {
                let line = String(decoding: buffer[..<end.lowerBound], as: UTF8.self).split(separator: " ")
                if line.count == 3, line[0] == "GET", line[1].hasPrefix("/auth/callback?"),
                   let url = URLComponents(string: "http://127.0.0.1" + line[1]),
                   let query = url.queryItems {
                    let values = Dictionary(query.compactMap { item in item.value.map { (item.name, $0) } },
                                            uniquingKeysWith: { _, _ in "" })
                    if values["state"] == state, values["error"] != nil || values["code"] != nil {
                        let message = values["error"] == nil ? "Return to ChatGPT to finish connecting." : "Sign-in was declined. You can return to ChatGPT."
                        send(connection, status: "200 OK", text: message) {
                            continuation.yield(.callback(values))
                            continuation.finish()
                        }
                        return
                    }
                }
                send(connection, status: "400 Bad Request", text: "This is not an active ChatGPT sign-in.") {}
            } else if !complete, error == nil, buffer.count < 8_192 {
                receive(connection, state: state, data: buffer, continuation: continuation)
            } else {
                connection.cancel()
            }
        }
    }

    private nonisolated static func send(_ connection: NWConnection, status: String, text: String, done: @escaping () -> Void) {
        let response = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nConnection: close\r\nContent-Length: \(text.utf8.count)\r\n\r\n\(text)"
        connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in
            connection.cancel()
            done()
        })
    }
}
