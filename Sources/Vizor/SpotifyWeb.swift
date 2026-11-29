//
//  SpotifyWeb.swift
//  Vizor
//
//  Spotify Web API: sign-in (Authorization Code + PKCE with a loopback
//  redirect), Liked Songs, repeat (off / context / track) and shuffle.
//  The desktop app's AppleScript can't like songs or set repeat-one, so
//  these go through the user's account.
//

import AppKit
import CryptoKit
import Foundation
import Network

@MainActor
final class SpotifyWeb: ObservableObject {
    static let shared = SpotifyWeb()

    static let callbackPort: UInt16 = 43821
    static let redirectURI = "http://127.0.0.1:\(callbackPort)/callback"
    static let dashboardURL = URL(string: "https://developer.spotify.com/dashboard")!
    private static let scopes = [
        "user-library-read", "user-library-modify",
        "user-read-playback-state", "user-modify-playback-state",
    ].joined(separator: " ")

    private enum Key {
        /// The Client ID identifies the developer app; it isn't a secret.
        static let clientID = "spotifyClientID"
        /// Keychain account for the refresh token (the only secret Vizor holds).
        static let refreshTokenAccount = "spotify-refresh-token"
    }

    @Published var clientID: String = UserDefaults.standard.string(forKey: Key.clientID) ?? ""
    @Published private(set) var isConnected: Bool
    @Published private(set) var isConnecting = false
    @Published private(set) var message: String?

    /// Kept in memory after the first read; persisted only in the Keychain.
    private var cachedRefreshToken: String

    private init() {
        let token = Keychain.read(Key.refreshTokenAccount) ?? ""
        cachedRefreshToken = token
        isConnected = !token.isEmpty
    }

    private var refreshToken: String {
        get { cachedRefreshToken }
        set {
            cachedRefreshToken = newValue
            if newValue.isEmpty {
                Keychain.delete(Key.refreshTokenAccount)
            } else if !Keychain.write(newValue, account: Key.refreshTokenAccount) {
                message = "Couldn't save the Spotify sign-in to the Keychain. You may need to connect again next launch."
            }
            isConnected = !newValue.isEmpty
        }
    }
    private var accessToken: String?
    private var accessTokenExpiry = Date.distantPast
    private var listener: NWListener?
    private var pendingState: String?
    private var pendingVerifier: String?
    private var rateLimitedUntil = Date.distantPast

    // MARK: - Connect / disconnect

    func connect() {
        let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { message = "Paste your Client ID first."; return }
        clientID = id
        UserDefaults.standard.set(id, forKey: Key.clientID)
        stopListener()

        let verifier = Self.randomString(length: 64)
        let state = Self.randomString(length: 24)
        pendingVerifier = verifier
        pendingState = state
        do {
            try startListener()
        } catch {
            message = "Couldn't open the sign-in callback (port \(Self.callbackPort) may be in use). Quit other copies of Vizor and try again."
            return
        }

        var url = URLComponents(string: "https://accounts.spotify.com/authorize")!
        url.queryItems = [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: id),
            .init(name: "redirect_uri", value: Self.redirectURI),
            .init(name: "scope", value: Self.scopes),
            .init(name: "state", value: state),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: Self.challenge(for: verifier)),
            .init(name: "show_dialog", value: "true"),
        ]
        isConnecting = true
        message = "Approve Vizor in the browser window that just opened…"
        NSWorkspace.shared.open(url.url!)

        Task { [weak self] in
            try? await Task.sleep(for: .seconds(300))
            guard let self, self.isConnecting else { return }
            self.stopListener()
            self.isConnecting = false
            self.message = "Sign-in timed out. Click Connect to try again."
        }
    }

    func disconnect() {
        stopListener()
        refreshToken = ""
        accessToken = nil
        accessTokenExpiry = .distantPast
        isConnecting = false
        message = nil
        SpotifyPlayer.shared.webConnectionChanged()
    }

    // MARK: - Library & player

    func isSaved(uri: String) async -> Bool? {
        guard let data = try? await call("GET", "/v1/me/library/contains", ["uris": uri]),
              let result = try? JSONDecoder().decode([Bool].self, from: data)
        else { return nil }
        return result.first
    }

    func setSaved(uri: String, _ saved: Bool) async -> Bool {
        (try? await call(saved ? "PUT" : "DELETE", "/v1/me/library", ["uris": uri])) != nil
    }

    struct PlaybackState: Decodable {
        struct Item: Decodable { let uri: String? }
        let is_playing: Bool?
        let shuffle_state: Bool?
        let repeat_state: String?
        let item: Item?
    }

    /// nil when nothing is playing on any device or the request failed.
    func playbackState() async -> PlaybackState? {
        guard let data = try? await call("GET", "/v1/me/player", [:]), !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(PlaybackState.self, from: data)
    }

    func setRepeat(_ mode: RepeatMode) async -> Bool {
        (try? await call("PUT", "/v1/me/player/repeat", ["state": mode.rawValue])) != nil
    }

    func setShuffle(_ on: Bool) async -> Bool {
        (try? await call("PUT", "/v1/me/player/shuffle", ["state": on ? "true" : "false"])) != nil
    }

    // MARK: - HTTP

    private func call(_ method: String, _ path: String, _ query: [String: String]) async throws -> Data {
        guard isConnected else { throw URLError(.userAuthenticationRequired) }
        guard Date() >= rateLimitedUntil else { throw URLError(.cannotConnectToHost) }

        var url = URLComponents(string: "https://api.spotify.com" + path)!
        if !query.isEmpty { url.queryItems = query.map { .init(name: $0.key, value: $0.value) } }
        var req = URLRequest(url: url.url!)
        req.httpMethod = method
        req.timeoutInterval = 10

        for attempt in 0..<2 {
            req.setValue("Bearer \(try await token(forceRefresh: attempt > 0))", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: req)
            let http = response as? HTTPURLResponse
            switch http?.statusCode ?? 0 {
            case 200..<300:
                return data
            case 401 where attempt == 0:
                continue
            case 403:
                message = "Spotify said no (403). In the Spotify dashboard, open your app → User Management and add your Spotify account's email, and check your Premium is active."
            case 429:
                let wait = Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 30
                rateLimitedUntil = Date().addingTimeInterval(wait)
            default:
                break
            }
            throw URLError(.badServerResponse)
        }
        throw URLError(.userAuthenticationRequired)
    }

    private func token(forceRefresh: Bool) async throws -> String {
        if !forceRefresh, let accessToken, Date() < accessTokenExpiry { return accessToken }
        guard !refreshToken.isEmpty else { throw URLError(.userAuthenticationRequired) }
        try await tokenRequest([
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": clientID,
        ])
        guard let accessToken else { throw URLError(.userAuthenticationRequired) }
        return accessToken
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Double
        let refresh_token: String?
    }

    private func tokenRequest(_ params: [String: String]) async throws {
        var req = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = params
            .map { "\($0.key)=\(Self.formEncode($0.value))" }
            .joined(separator: "&")
            .data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: req)
        guard (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            if params["grant_type"] == "refresh_token", text.contains("invalid_grant") {
                refreshToken = ""
                message = "Your Spotify sign-in expired. Click Connect again."
                SpotifyPlayer.shared.webConnectionChanged()
            } else if text.contains("invalid_client") {
                message = "Spotify didn't recognise that Client ID. Copy it again from your app's Basic Information page."
            } else if params["grant_type"] == "authorization_code" {
                message = "Spotify rejected the sign-in. Check the redirect URI in your Spotify app matches exactly, then try again."
            }
            throw URLError(.userAuthenticationRequired)
        }
        let token = try JSONDecoder().decode(TokenResponse.self, from: data)
        accessToken = token.access_token
        accessTokenExpiry = Date().addingTimeInterval(token.expires_in - 60)
        if let new = token.refresh_token, !new.isEmpty { refreshToken = new }
    }

    private static func formEncode(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    // MARK: - Loopback sign-in callback

    private func startListener() throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.callbackPort)!)
        params.allowLocalEndpointReuse = false
        let listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] connection in
            let owner = self
            connection.start(queue: .main)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8_192) { data, _, _, _ in
                let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                Task { @MainActor in owner?.handleCallback(text, connection) }
            }
        }
        listener.stateUpdateHandler = { [weak self] state in
            guard case .failed = state else { return }
            let owner = self
            Task { @MainActor in
                owner?.isConnecting = false
                owner?.message = "Couldn't open the sign-in callback on port \(SpotifyWeb.callbackPort)."
            }
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    private func stopListener() {
        listener?.cancel()
        listener = nil
    }

    private func handleCallback(_ request: String, _ connection: NWConnection) {
        // Only a single "GET /callback?..." request is accepted.
        let requestLine = request.split(separator: "\r\n").first?.split(separator: " ") ?? []
        let target = requestLine.count >= 2 && requestLine[0] == "GET" ? String(requestLine[1]) : ""
        guard target.hasPrefix("/callback?"),
              let items = URLComponents(string: "http://127.0.0.1" + target)?.queryItems
        else {
            respond(connection, "404 Not Found", "Not found")
            return
        }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        stopListener()
        isConnecting = false
        guard value("state") == pendingState, let verifier = pendingVerifier else {
            respond(connection, "400 Bad Request", page("That sign-in didn't match. Close this tab and click Connect in Vizor again."))
            message = "Sign-in didn't match. Try again."
            return
        }
        guard let code = value("code") else {
            respond(connection, "200 OK", page("Vizor wasn't given access. You can close this tab."))
            message = "Access wasn't granted (\(value("error") ?? "cancelled"))."
            return
        }
        respond(connection, "200 OK", page("✓ Vizor is connected to Spotify. You can close this tab."))
        pendingState = nil
        pendingVerifier = nil
        message = "Finishing sign-in…"

        Task {
            do {
                try await tokenRequest([
                    "grant_type": "authorization_code",
                    "code": code,
                    "redirect_uri": Self.redirectURI,
                    "client_id": clientID,
                    "code_verifier": verifier,
                ])
                message = isConnected ? nil : "Spotify didn't return a sign-in token. Try again."
                SpotifyPlayer.shared.webConnectionChanged()
            } catch {
                if message == "Finishing sign-in…" { message = "Couldn't finish signing in. Try again." }
            }
        }
    }

    private func page(_ text: String) -> String {
        "<!doctype html><meta charset=utf-8><title>Vizor</title><body style=\"font:17px -apple-system;padding:48px\">\(text)</body>"
    }

    private func respond(_ connection: NWConnection, _ status: String, _ body: String) {
        let bytes = Data(body.utf8)
        let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + bytes, completion: .contentProcessed { _ in connection.cancel() })
    }

    // MARK: - PKCE

    private static func randomString(length: Int) -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var rng = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in chars[Int(rng.next() % UInt64(chars.count))] })
    }

    private static func challenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
