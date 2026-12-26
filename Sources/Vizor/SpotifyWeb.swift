//
//  SpotifyWeb.swift
//  Vizor
//
//  Spotify Web API: sign-in (Authorization Code + PKCE with a loopback
//  redirect), Liked Songs, repeat (off / context / track), shuffle and
//  Spotify Connect devices.
//  The desktop app's AppleScript can't like songs or set repeat-one, so
//  these go through the user's account.
//

import AppKit
import CryptoKit
import Foundation
import os
import Network

/// Things that can stop the Spotify connection, each with its own fix in the
/// setup wizard.
enum ConnectionIssue: Equatable {
    case invalidClientID      // Spotify doesn't know this Client ID
    case signInMismatch       // the browser reply didn't match this sign-in
    case denied               // the user chose not to allow Vizor
    case userNotRegistered    // account not added under User Management
    case premiumRequired      // Spotify Premium needed (app owner / user)
    case forbidden            // some other "not allowed" from Spotify
    case portBusy             // couldn't listen for the sign-in reply
    case timedOut             // no reply within 5 minutes
    case expired              // saved sign-in no longer valid
    case keychain             // couldn't save the sign-in
    case tokenFailed          // sign-in reply couldn't be turned into a token
    case network              // couldn't reach Spotify

    var text: String {
        switch self {
        case .invalidClientID: return "Spotify didn't recognise that Client ID. Copy it again from your app's Basic Information page."
        case .signInMismatch: return "That sign-in didn't match. Close the browser tab and connect again."
        case .denied: return "Spotify access wasn't allowed. Connect again and choose Agree to continue."
        case .userNotRegistered: return "Spotify needs your account added to your app's User Management list."
        case .premiumRequired: return "Spotify only allows this with an active Premium subscription."
        case .forbidden: return "Spotify refused access. Check your app's settings in the Spotify dashboard."
        case .portBusy: return "Couldn't listen for the sign-in reply on port \(SpotifyWeb.callbackPort). Quit other copies of Vizor and try again."
        case .timedOut: return "Sign-in timed out. Connect again when you're ready."
        case .expired: return "Your Spotify sign-in expired. Connect again."
        case .keychain: return "Couldn't save the sign-in to the Keychain. You may need to connect again next launch."
        case .tokenFailed: return "Spotify rejected the sign-in. Check the redirect URI in your Spotify app matches exactly."
        case .network: return "Couldn't reach Spotify. Check your internet connection and try again."
        }
    }
}

@MainActor
final class SpotifyWeb: ObservableObject {
    static let shared = SpotifyWeb()

    nonisolated static let callbackPort: UInt16 = 43821
    nonisolated static let redirectURI = "http://127.0.0.1:\(callbackPort)/callback"
    static let dashboardURL = URL(string: "https://developer.spotify.com/dashboard")!
    static let createAppURL = URL(string: "https://developer.spotify.com/dashboard/create")!

    /// The User Management page of the user's own Spotify app.
    var userManagementURL: URL {
        guard Self.isClientIDFormatValid(clientID),
              let url = URL(string: "https://developer.spotify.com/dashboard/\(clientID)/users")
        else { return Self.dashboardURL }
        return url
    }

    /// Spotify Client IDs are 32 hexadecimal characters.
    nonisolated static func isClientIDFormatValid(_ value: String) -> Bool {
        let id = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return id.count == 32 && id.allSatisfy(\.isHexDigit)
    }

    /// Reads Spotify's 403 reply to tell "add yourself in the dashboard" apart
    /// from "Premium required".
    nonisolated static func classifyForbidden(_ body: String) -> ConnectionIssue {
        let text = body.lowercased()
        if text.contains("not registered") || text.contains("user may not be registered") {
            return .userNotRegistered
        }
        if text.contains("premium") { return .premiumRequired }
        return .forbidden
    }
    private static let scopes = [
        "user-library-read", "user-library-modify",
        "user-read-playback-state", "user-modify-playback-state",
    ].joined(separator: " ")

    private enum Key {
        /// The Client ID identifies the developer app; it isn't a secret.
        static let clientID = "spotifyClientID"
        static let pausedUntil = "spotifyPausedUntil"
        /// Keychain account for the refresh token (the only secret Vizor holds).
        static let refreshTokenAccount = "spotify-refresh-token"
    }

    @Published var clientID: String = UserDefaults.standard.string(forKey: Key.clientID) ?? ""
    @Published private(set) var isConnected: Bool
    @Published private(set) var isConnecting = false
    /// When the current browser sign-in started (for "still waiting?" hints).
    @Published private(set) var connectStartedAt: Date?
    /// Checking access right after signing in.
    @Published private(set) var isChecking = false
    @Published private(set) var issue: ConnectionIssue?
    var message: String? { issue?.text }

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
                issue = .keychain
            }
            isConnected = !newValue.isEmpty
        }
    }
    private var accessToken: String?
    private var accessTokenExpiry = Date.distantPast
    private var listener: NWListener?
    private var pendingState: String?
    private var pendingVerifier: String?
    /// When Spotify says "slow down" (429) it can ask for hours of quiet. Each
    /// part of the API (library, player) gets its own pause, so a pause on
    /// likes doesn't stop shuffle and repeat, and pauses survive a relaunch.
    @Published private(set) var pausedUntil: [String: Date] = {
        let saved = UserDefaults.standard.dictionary(forKey: Key.pausedUntil) as? [String: Double] ?? [:]
        return saved.mapValues { Date(timeIntervalSince1970: $0) }.filter { $0.value > Date() }
    }()

    /// Set while Spotify is pausing Liked Songs requests.
    var likesPausedUntil: Date? {
        pausedUntil["library"].flatMap { $0 > Date() ? $0 : nil }
    }

    private static func area(of path: String) -> String {
        // "/v1/me/library/contains" → "library", "/v1/me/player/repeat" → "player"
        let parts = path.split(separator: "/")
        return parts.count > 2 ? String(parts[2]) : path
    }

    private func pause(_ area: String, until date: Date) {
        pausedUntil[area] = date
        UserDefaults.standard.set(pausedUntil.mapValues { $0.timeIntervalSince1970 }, forKey: Key.pausedUntil)
    }

    // MARK: - Connect / disconnect

    func connect() {
        let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isClientIDFormatValid(id) else { issue = .invalidClientID; return }
        clientID = id
        issue = nil
        UserDefaults.standard.set(id, forKey: Key.clientID)
        stopListener()

        let verifier = Self.randomString(length: 64)
        let state = Self.randomString(length: 24)
        pendingVerifier = verifier
        pendingState = state
        do {
            try startListener()
        } catch {
            issue = .portBusy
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
        let started = Date()
        connectStartedAt = started
        NSWorkspace.shared.open(url.url!)

        Task { [weak self] in
            try? await Task.sleep(for: .seconds(300))
            guard let self, self.isConnecting, self.connectStartedAt == started else { return }
            self.stopListener()
            self.isConnecting = false
            self.connectStartedAt = nil
            self.issue = .timedOut
        }
    }

    /// Stops waiting for a browser sign-in.
    func cancelConnect() {
        stopListener()
        isConnecting = false
        connectStartedAt = nil
    }

    func disconnect() {
        cancelConnect()
        refreshToken = ""
        accessToken = nil
        accessTokenExpiry = .distantPast
        issue = nil
        SpotifyPlayer.shared.webConnectionChanged()
    }

    /// One test call after signing in, so problems show up in setup rather than
    /// later when the heart is pressed. Returns nil when everything works.
    @discardableResult
    func checkAccess() async -> ConnectionIssue? {
        guard isConnected else { return nil }
        isChecking = true
        defer { isChecking = false }
        var found: ConnectionIssue?
        do {
            var req = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player")!)
            req.timeoutInterval = 10
            req.setValue("Bearer \(try await token(forceRefresh: false))", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: req)
            switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
            case 200..<300: found = nil
            case 401: found = .expired
            case 403: found = Self.classifyForbidden(String(data: data, encoding: .utf8) ?? "")
            default: found = .network
            }
        } catch {
            found = isConnected ? .network : (issue ?? .expired)
        }
        issue = found
        return found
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

    // MARK: - Spotify Connect devices

    /// A phone, speaker, TV or computer that can play Spotify.
    struct Device: Decodable, Identifiable, Equatable {
        let id: String?
        let name: String
        let type: String
        let is_active: Bool
        let is_restricted: Bool?

        /// Tells rows apart: two devices can share a name, and some have no id.
        var rowID: String { id ?? "\(type)|\(name)" }

        /// SF Symbol for Spotify's device type.
        var symbol: String {
            switch type.lowercased() {
            case "computer": return "laptopcomputer"
            case "smartphone": return "iphone"
            case "tablet": return "ipad"
            case "tv", "castvideo", "stb": return "tv"
            case "speaker", "castaudio", "avr", "audiodongle": return "hifispeaker"
            case "gameconsole": return "gamecontroller"
            case "automobile": return "car"
            default: return "hifispeaker"
            }
        }
    }

    /// nil when the request failed.
    func devices() async -> [Device]? {
        struct Reply: Decodable { let devices: [Device] }
        guard let data = try? await call("GET", "/v1/me/player/devices", [:]),
              let reply = try? JSONDecoder().decode(Reply.self, from: data)
        else { return nil }
        return reply.devices
    }

    /// Moves playback to the device and keeps it playing.
    func transferPlayback(to deviceID: String) async -> Bool {
        let body = try? JSONSerialization.data(withJSONObject: ["device_ids": [deviceID], "play": true])
        return (try? await call("PUT", "/v1/me/player", [:], body: body)) != nil
    }

    // MARK: - HTTP

    private static let log = Logger(subsystem: "com.manithamet.vizor", category: "web")

    private func call(_ method: String, _ path: String, _ query: [String: String],
                      body: Data? = nil) async throws -> Data {
        guard isConnected else { throw URLError(.userAuthenticationRequired) }
        let area = Self.area(of: path)
        if let until = pausedUntil[area], until > Date() {
            throw URLError(.cannotConnectToHost)
        }

        var url = URLComponents(string: "https://api.spotify.com" + path)!
        if !query.isEmpty { url.queryItems = query.map { .init(name: $0.key, value: $0.value) } }
        var req = URLRequest(url: url.url!)
        req.httpMethod = method
        req.timeoutInterval = 10
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        for attempt in 0..<2 {
            req.setValue("Bearer \(try await token(forceRefresh: attempt > 0))", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: req)
            let http = response as? HTTPURLResponse
            Self.log.notice("\(method, privacy: .public) \(path, privacy: .public) → \(http?.statusCode ?? 0, privacy: .public) retry-after=\(http?.value(forHTTPHeaderField: "Retry-After") ?? "-", privacy: .public)")
            switch http?.statusCode ?? 0 {
            case 200..<300:
                return data
            case 401 where attempt == 0:
                continue
            case 403:
                issue = Self.classifyForbidden(String(data: data, encoding: .utf8) ?? "")
            case 429:
                let wait = Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 30
                pause(area, until: Date().addingTimeInterval(wait))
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
                issue = .expired
                SpotifyPlayer.shared.webConnectionChanged()
            } else if text.contains("invalid_client") {
                issue = .invalidClientID
            } else if params["grant_type"] == "authorization_code" {
                issue = .tokenFailed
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
                owner?.connectStartedAt = nil
                owner?.issue = .portBusy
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
        connectStartedAt = nil
        guard value("state") == pendingState, let verifier = pendingVerifier else {
            respond(connection, "400 Bad Request", page("That sign-in didn't match. Close this tab and connect again in Vizor."))
            issue = .signInMismatch
            return
        }
        guard let code = value("code") else {
            respond(connection, "200 OK", page("Vizor wasn't given access. You can close this tab."))
            issue = .denied
            return
        }
        respond(connection, "200 OK", page("✓ Vizor is connected to Spotify. You can close this tab and go back to Vizor."))
        pendingState = nil
        pendingVerifier = nil
        // Bring the setup window back from the browser.
        NSApp.activate(ignoringOtherApps: true)

        Task {
            isChecking = true
            do {
                try await tokenRequest([
                    "grant_type": "authorization_code",
                    "code": code,
                    "redirect_uri": Self.redirectURI,
                    "client_id": clientID,
                    "code_verifier": verifier,
                ])
                if isConnected {
                    SpotifyPlayer.shared.webConnectionChanged()
                    await checkAccess()
                } else {
                    issue = .tokenFailed
                }
            } catch {
                if issue == nil { issue = (error as? URLError)?.code == .userAuthenticationRequired ? .tokenFailed : .network }
            }
            isChecking = false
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

#if VIZOR_RENDER
extension SpotifyWeb {
    /// Looks connected for render.sh. There is no token, so no request can be sent.
    func setSample(connected: Bool) { isConnected = connected }
}
#endif
