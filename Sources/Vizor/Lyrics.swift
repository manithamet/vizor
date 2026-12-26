//
//  Lyrics.swift
//  Vizor
//
//  Lyrics for the open player's lyrics view. Spotify doesn't offer lyrics to
//  other apps, so they come from LRCLIB (lrclib.net), a free, community-run
//  lyrics database with time-stamped ("synced") lyrics. Vizor only asks when
//  the lyrics view is open (or, with "Lyric line instead of the song title"
//  on, once per song), and sends just the song's title, artist, album
//  and length. Results are kept in memory so each song is fetched once.
//

import Foundation

struct LyricLine: Equatable {
    /// Seconds from the start of the song.
    let time: Double
    let text: String
}

enum Lyrics: Equatable {
    /// Lines with timestamps, so the current line can follow the music.
    case synced([LyricLine])
    /// Lines without timing.
    case plain([String])
}

// MARK: - LRC parsing

enum LRC {
    /// Parses LRC text: "[mm:ss.xx]line". A line may carry several timestamps,
    /// an "[offset:±ms]" tag shifts every line, and other tags ("[ar:…]") are ignored.
    static func parse(_ text: String) -> [LyricLine] {
        var offset = 0.0
        var lines: [LyricLine] = []
        for raw in text.components(separatedBy: .newlines) {
            var rest = Substring(raw.trimmingCharacters(in: .whitespaces))
            var times: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                rest = rest[rest.index(after: close)...]
                if let time = timestamp(tag) {
                    times.append(time)
                } else if tag.lowercased().hasPrefix("offset:"), let ms = Double(tag.dropFirst(7).trimmingCharacters(in: .whitespaces)) {
                    offset = ms / 1000
                }
            }
            let words = rest.trimmingCharacters(in: .whitespaces)
            for time in times { lines.append(LyricLine(time: time, text: words)) }
        }
        // A positive offset means the lyrics should appear earlier.
        return lines
            .map { LyricLine(time: max(0, $0.time - offset), text: $0.text) }
            .sorted { $0.time < $1.time }
    }

    /// "mm:ss", "mm:ss.xx" or "mm:ss.xxx" → seconds.
    static func timestamp(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let minutes = Int(parts[0]) else { return nil }
        let secondsPart = parts[1].replacingOccurrences(of: ":", with: ".")
        guard let seconds = Double(secondsPart), seconds < 60 else { return nil }
        return Double(minutes) * 60 + seconds
    }

    /// Index of the line being sung at `time`, or nil before the first line.
    static func currentIndex(in lines: [LyricLine], at time: Double) -> Int? {
        // Show a line a moment early, the way lyric views feel most natural.
        let t = time + 0.2
        var low = 0, high = lines.count - 1, found: Int?
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].time <= t { found = mid; low = mid + 1 } else { high = mid - 1 }
        }
        return found
    }
}

// MARK: - LRCLIB

enum LRCLib {
    enum Result: Equatable {
        case found(Lyrics)
        case notFound
        case failed
    }

    private struct Record: Decodable {
        let syncedLyrics: String?
        let plainLyrics: String?
        let duration: Double?
        let instrumental: Bool?
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.httpAdditionalHeaders = ["User-Agent": "Vizor", "Accept": "application/json"]
        return URLSession(configuration: config)
    }()

    private static let maxBytes = 512 * 1024

    static func fetch(title: String, artist: String, album: String, duration: Double) async -> Result {
        // 1. Exact match on title, artist, album and length.
        if !album.isEmpty {
            switch await request("/api/get", [
                "track_name": title, "artist_name": artist,
                "album_name": album, "duration": String(Int(duration.rounded())),
            ]) {
            case .success(let data):
                if let record = try? JSONDecoder().decode(Record.self, from: data), let lyrics = lyrics(from: record) {
                    return .found(lyrics)
                }
            case .notFound:
                break
            case .failure:
                return .failed
            }
        }
        // 2. Search by title and artist; prefer a close length and synced lyrics.
        switch await request("/api/search", ["track_name": title, "artist_name": artist]) {
        case .success(let data):
            guard let records = try? JSONDecoder().decode([Record].self, from: data) else { return .failed }
            let close = records.filter { abs(($0.duration ?? duration) - duration) <= 4 }
            let ranked = close.sorted { ($0.syncedLyrics?.isEmpty == false ? 0 : 1) < ($1.syncedLyrics?.isEmpty == false ? 0 : 1) }
            for record in ranked { if let lyrics = lyrics(from: record) { return .found(lyrics) } }
            return .notFound
        case .notFound:
            return .notFound
        case .failure:
            return .failed
        }
    }

    private static func lyrics(from record: Record) -> Lyrics? {
        if record.instrumental == true { return .plain(["♪ Instrumental"]) }
        if let synced = record.syncedLyrics {
            let lines = LRC.parse(synced)
            if !lines.isEmpty { return .synced(lines) }
        }
        if let plain = record.plainLyrics {
            let lines = plain.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
            if lines.contains(where: { !$0.isEmpty }) { return .plain(lines) }
        }
        return nil
    }

    private enum Response { case success(Data), notFound, failure }

    private static func request(_ path: String, _ query: [String: String]) async -> Response {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "lrclib.net"
        components.path = path
        components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = components.url else { return .failure }
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse,
              http.url?.host == "lrclib.net"
        else { return .failure }
        if http.statusCode == 404 { return .notFound }
        guard http.statusCode == 200, data.count <= maxBytes else { return .failure }
        return .success(data)
    }
}

// MARK: - Store

/// Lyrics for the song that's playing, loaded on demand and cached per song.
@MainActor
final class LyricsStore: ObservableObject {
    static let shared = LyricsStore()

    enum State: Equatable {
        case idle
        case loading
        case loaded(Lyrics)
        case unavailable
        case failed
    }

    @Published private(set) var state: State = .idle
    private var loadedKey = ""
    private var cache: [String: Lyrics?] = [:]   // nil = looked up, no lyrics
    private var task: Task<Void, Never>?

    /// Loads lyrics for this song unless they're already showing.
    func load(uri: String, title: String, artist: String, album: String, duration: Double, retry: Bool = false) {
        let key = uri.isEmpty ? "\(title)|\(artist)" : uri
        if key == loadedKey && !retry && state != .failed { return }
        loadedKey = key
        task?.cancel()

        if !retry, let cached = cache[key] {
            state = cached.map { .loaded($0) } ?? .unavailable
            return
        }
        guard !title.isEmpty, !artist.isEmpty else { state = .unavailable; return }
        state = .loading
        task = Task { [weak self] in
            let result = await LRCLib.fetch(title: title, artist: artist, album: album, duration: duration)
            guard let self, !Task.isCancelled, self.loadedKey == key else { return }
            switch result {
            case .found(let lyrics):
                self.cache[key] = lyrics
                self.state = .loaded(lyrics)
            case .notFound:
                self.cache[key] = .some(nil)
                self.state = .unavailable
            case .failed:
                self.state = .failed
            }
        }
    }
}

#if VIZOR_RENDER
extension LyricsStore {
    /// Made-up lyrics for render.sh; also stops `load` from asking LRCLIB.
    func setSample(_ sample: State) {
        loadedKey = SpotifyPlayer.shared.trackURI
        state = sample
    }
}
#endif
