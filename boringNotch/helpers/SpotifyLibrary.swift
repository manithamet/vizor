//
//  SpotifyLibrary.swift
//  Vizor
//
//  Save / remove / check the current Spotify track in the user's Liked Songs
//  via the Spotify Web API (Authorization Code + PKCE, loopback redirect).
//
//  Spotify's desktop app has no AppleScript for liking a track, so this is the
//  only reliable way. Requires a Spotify developer app (Development Mode, owner
//  must have Premium) whose redirect URI is `SpotifyLibrary.redirectURI`.
//

import AppKit
import CryptoKit
import Defaults
import Foundation
import Network

extension Defaults.Keys {
    static let spotifyClientID = Key<String>("spotifyClientID", default: "")
    static let spotifyRefreshToken = Key<String>("spotifyRefreshToken", default: "")
}

@MainActor
final class SpotifyLibrary: ObservableObject {
    static let shared = SpotifyLibrary()

    static let callbackPort: UInt16 = 43821
    static let redirectURI = "http://127.0.0.1:\(callbackPort)/callback"
    private static let scopes = "user-library-read user-library-modify"

    /// Safe to read from any thread; true once the user has connected an account.
    nonisolated static var isConnected: Bool {
        !Defaults[.spotifyClientID].isEmpty && !Defaults[.spotifyRefreshToken].isEmpty
    }

    @Published private(set) var connected: Bool = SpotifyLibrary.isConnected
    @Published private(set) var isConnecting = false
    @Published private(set) var statusMessage: String?

    private var accessToken: String?
    private var accessTokenExpiry = Date.distantPast
    private var listener: NWListener?
    private var pendingState: String?
    private var pendingVerifier: String?

    /// Cache of the last "is this track liked?" answer, so frequent polling doesn't hit the API.
    private var cachedURI: String?
    private var cachedSaved: Bool?

    // MARK: - Connect / disconnect

    func connect() {
        let clientID = Defaults[.spotifyClientID].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else {
            statusMessage = "Paste your Spotify Client ID first."
            return
        }
        Defaults[.spotifyClientID] = clientID
        stopListener()

        let verifier = Self.randomURLSafeString(length: 64)
        let state = Self.randomURLSafeString(length: 24)
        pendingVerifier = verifier
        pendingState = state

        do {
            try startListener()
        } catch {
            statusMessage = "Couldn't listen on 127.0.0.1:\(Self.callbackPort): \(error.localizedDescription)"
            return
        }

        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: Self.redirectURI),
            .init(name: "scope", value: Self.scopes),
            .init(name: "state", value: state),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: Self.codeChallenge(for: verifier)),
        ]
        isConnecting = true
        statusMessage = "Finish signing in to Spotify in your browser…"
        NSWorkspace.shared.open(components.url!)

        // Give up after 5 minutes.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(300))
            guard let self, self.isConnecting else { return }
            self.stopListener()
            self.isConnecting = false
            self.statusMessage = "Sign-in timed out. Try again."
        }
    }

    func disconnect() {
        stopListener()
        Defaults[.spotifyRefreshToken] = ""
        accessToken = nil
        accessTokenExpiry = .distantPast
        cachedURI = nil
        cachedSaved = nil
        connected = false
        isConnecting = false
        statusMessage = nil
        MusicManager.shared.forceUpdate()
    }

    // MARK: - Library

    /// Whether the track (a `spotify:track:` URI) is in Liked Songs. Uses a cache unless `force`.
    func isSaved(uri: String, force: Bool = false) async -> Bool? {
        guard Self.isConnected, uri.hasPrefix("spotify:track:") else { return nil }
        if !force, uri == cachedURI, let cachedSaved { return cachedSaved }
        guard let data = try? await request("GET", path: "/v1/me/library/contains", uri: uri),
              let result = try? JSONDecoder().decode([Bool].self, from: data),
              let saved = result.first
        else { return nil }
        cachedURI = uri
        cachedSaved = saved
        return saved
    }

    /// Adds or removes the track from Liked Songs. Returns true on success.
    @discardableResult
    func setSaved(uri: String, saved: Bool) async -> Bool {
        guard Self.isConnected, uri.hasPrefix("spotify:track:") else { return false }
        guard (try? await request(saved ? "PUT" : "DELETE", path: "/v1/me/library", uri: uri)) != nil
        else { return false }
        cachedURI = uri
        cachedSaved = saved
        return true
    }

    // MARK: - HTTP

    private func request(_ method: String, path: String, uri: String) async throws -> Data {
        var components = URLComponents(string: "https://api.spotify.com" + path)!
        components.queryItems = [.init(name: "uris", value: uri)]
        var req = URLRequest(url: components.url!)
        req.httpMethod = method

        for attempt in 0..<2 {
            let token = try await validAccessToken(forceRefresh: attempt > 0)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { return data }
            if status == 401 && attempt == 0 { continue }  // token expired early; refresh once
            if status == 403 {
                statusMessage = "Spotify refused the request (403). Check your account is added under Users Management in the Spotify dashboard and that it has Premium."
            }
            throw URLError(.badServerResponse)
        }
        throw URLError(.userAuthenticationRequired)
    }

    private func validAccessToken(forceRefresh: Bool = false) async throws -> String {
        if !forceRefresh, let accessToken, Date() < accessTokenExpiry { return accessToken }
        let refresh = Defaults[.spotifyRefreshToken]
        guard !refresh.isEmpty else { throw URLError(.userAuthenticationRequired) }
        try await tokenRequest([
            "grant_type": "refresh_token",
            "refresh_token": refresh,
            "client_id": Defaults[.spotifyClientID],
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
        var body = URLComponents()
        body.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = body.percentEncodedQuery?
            .replacingOccurrences(of: "+", with: "%2B")
            .data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let text = String(data: data, encoding: .utf8) ?? ""
            if text.contains("invalid_grant") && params["grant_type"] == "refresh_token" {
                // Refresh token expired (they last ~6 months) or was revoked.
                Defaults[.spotifyRefreshToken] = ""
                connected = false
                statusMessage = "Spotify sign-in expired. Connect again."
                MusicManager.shared.forceUpdate()
            }
            throw URLError(.userAuthenticationRequired)
        }
        let token = try JSONDecoder().decode(TokenResponse.self, from: data)
        accessToken = token.access_token
        accessTokenExpiry = Date().addingTimeInterval(token.expires_in - 60)
        if let newRefresh = token.refresh_token, !newRefresh.isEmpty {
            Defaults[.spotifyRefreshToken] = newRefresh
        }
    }

    // MARK: - Loopback callback server

    private func startListener() throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.callbackPort)!)
        params.allowLocalEndpointReuse = true
        let listener = try NWListener(using: params)
        listener.newConnectionHandler = { [weak self] connection in
            connection.start(queue: .main)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                Task { @MainActor in
                    self?.handleCallbackRequest(text, on: connection)
                }
            }
        }
        listener.start(queue: .main)
        self.listener = listener
    }

    private func stopListener() {
        listener?.cancel()
        listener = nil
    }

    private func handleCallbackRequest(_ request: String, on connection: NWConnection) {
        // First line looks like: GET /callback?code=...&state=... HTTP/1.1
        let target = request.split(separator: "\r\n").first?.split(separator: " ").dropFirst().first.map(String.init) ?? ""
        guard target.hasPrefix("/callback"),
              let items = URLComponents(string: "http://127.0.0.1" + target)?.queryItems
        else {
            respond(on: connection, status: "404 Not Found", body: "Not found")
            return
        }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        stopListener()
        isConnecting = false

        guard value("state") == pendingState, let verifier = pendingVerifier else {
            respond(on: connection, status: "400 Bad Request", body: page("Sign-in didn't match. Close this tab and try again from Vizor."))
            statusMessage = "Sign-in didn't match. Try again."
            return
        }
        guard let code = value("code") else {
            respond(on: connection, status: "200 OK", body: page("Spotify access wasn't granted. You can close this tab."))
            statusMessage = "Spotify access wasn't granted (\(value("error") ?? "unknown"))."
            return
        }
        respond(on: connection, status: "200 OK", body: page("Vizor is connected to Spotify. You can close this tab."))
        pendingState = nil
        pendingVerifier = nil

        Task {
            do {
                try await tokenRequest([
                    "grant_type": "authorization_code",
                    "code": code,
                    "redirect_uri": Self.redirectURI,
                    "client_id": Defaults[.spotifyClientID],
                    "code_verifier": verifier,
                ])
                connected = Self.isConnected
                statusMessage = connected ? nil : "Spotify didn't return a sign-in token. Try again."
                MusicManager.shared.forceUpdate()
            } catch {
                statusMessage = "Couldn't finish Spotify sign-in. Check the Client ID and redirect URI, then try again."
            }
        }
    }

    private func page(_ message: String) -> String {
        "<!doctype html><meta charset=utf-8><title>Vizor</title><body style=\"font:16px -apple-system;padding:40px\">\(message)</body>"
    }

    private func respond(on connection: NWConnection, status: String, body: String) {
        let bytes = Data(body.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(header.utf8) + bytes, completion: .contentProcessed { _ in connection.cancel() })
    }

    // MARK: - PKCE helpers

    private static func randomURLSafeString(length: Int) -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var rng = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in chars[Int(rng.next() % UInt64(chars.count))] })
    }

    private static func codeChallenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

// MARK: - Current Spotify track

enum SpotifyCurrentTrack {
    /// The `spotify:track:…` URI of what Spotify is playing, or nil (not running, local file, ad…).
    static func uri() async -> String? {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty
        else { return nil }
        let script = """
        tell application "Spotify"
            try
                return id of current track
            on error
                return ""
            end try
        end tell
        """
        guard let id = try? await AppleScriptHelper.execute(script)?.stringValue,
              id.hasPrefix("spotify:track:")
        else { return nil }
        return id
    }
}
