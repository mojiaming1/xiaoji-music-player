import AVFoundation
import Foundation
import UIKit

struct LyricsLine: Identifiable, Equatable {
    let id: Int
    let time: Double
    let text: String
}

struct SongMetadata {
    var title: String
    var artist: String
    var artwork: UIImage?
    var lyrics: [LyricsLine]
    var plainLyrics: String?
}

enum MetadataService {
    private static let userAgent = "XiaojiMusic/1.0 (https://github.com/mojiaming1/xiaoji-music-player)"
    private static let stores = ["tw", "hk", "us"]

    // MARK: Public

    static func load(for song: Song, duration: Double) async -> SongMetadata {
        let tags = await tagInfo(for: song.url)
        let title = tags.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? tags.title! : song.title
        let artist = tags.artist?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? tags.artist! : song.artist

        async let artworkTask = findArtwork(for: song.url, title: title, artist: artist, duration: duration)
        async let lyricsTask = findLyrics(for: song.url, title: title, artist: artist, duration: duration)
        let artwork = await artworkTask
        let lyrics = await lyricsTask
        return SongMetadata(title: title, artist: artist, artwork: artwork, lyrics: lyrics.lines, plainLyrics: lyrics.plain)
    }

    // MARK: Embedded / local files

    private static func tagInfo(for url: URL) async -> (title: String?, artist: String?) {
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.commonMetadata) else { return (nil, nil) }
        var title: String?
        var artist: String?
        for item in items {
            if item.commonKey == .commonKeyTitle, let value = try? await item.load(.stringValue) {
                title = value
            } else if item.commonKey == .commonKeyArtist, let value = try? await item.load(.stringValue) {
                artist = value
            }
        }
        return (title, artist)
    }

    private static func findArtwork(for url: URL, title: String, artist: String, duration: Double) async -> UIImage? {
        if let local = localArtwork(for: url) { return local }
        if let embedded = await embeddedArtwork(for: url) { return embedded }
        return await iTunesArtwork(title: title, artist: artist, duration: duration)
    }

    private static func localArtwork(for url: URL) -> UIImage? {
        let base = url.deletingPathExtension()
        for ext in ["jpg", "jpeg", "png", "webp"] {
            let sidecar = base.appendingPathExtension(ext)
            guard FileManager.default.fileExists(atPath: sidecar.path),
                  let data = try? Data(contentsOf: sidecar),
                  let image = UIImage(data: data) else { continue }
            return image.resized(maxDimension: 700)
        }
        return nil
    }

    private static func embeddedArtwork(for url: URL) async -> UIImage? {
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.commonMetadata) else { return nil }
        for item in items where item.commonKey == .commonKeyArtwork {
            if let data = try? await item.load(.dataValue), let image = UIImage(data: data) {
                return image.resized(maxDimension: 700)
            }
        }
        return nil
    }

    private static func localLyrics(for url: URL) -> String? {
        let sidecar = url.deletingPathExtension().appendingPathExtension("lrc")
        guard let text = try? String(contentsOf: sidecar, encoding: .utf8) else { return nil }
        return text
    }

    private static func embeddedLyrics(for url: URL) async -> String? {
        let asset = AVURLAsset(url: url)
        guard let items = try? await asset.load(.commonMetadata) else { return nil }
        for item in items {
            let identifier = item.identifier?.rawValue.lowercased() ?? ""
            guard identifier.contains("lyr") else { continue }
            if let text = try? await item.load(.stringValue), !text.isEmpty { return text }
        }
        return nil
    }

    private static func findLyrics(for url: URL, title: String, artist: String, duration: Double) async -> (lines: [LyricsLine], plain: String?) {
        if let local = localLyrics(for: url), !local.isEmpty {
            let lines = parseLRC(local)
            if !lines.isEmpty { return (lines, nil) }
            return ([], local)
        }
        if let embedded = await embeddedLyrics(for: url) {
            let lines = parseLRC(embedded)
            if !lines.isEmpty { return (lines, nil) }
            return ([], embedded)
        }
        if let kugou = await kugouLyrics(title: title, artist: artist, duration: duration) {
            return kugou
        }
        if let lrclib = await lrclibLyrics(title: title, artist: artist, duration: duration) {
            return lrclib
        }
        return ([], nil)
    }

    // MARK: iTunes artwork

    private struct ITunesResponse: Decodable {
        let results: [ITunesTrack]
    }

    private struct ITunesTrack: Decodable {
        let trackName: String?
        let artistName: String?
        let artworkUrl100: String?
        let trackTimeMillis: Int?
    }

    private static func iTunesArtwork(title: String, artist: String, duration: Double) async -> UIImage? {
        let term = searchTerm(title: title, artist: artist)
        for store in stores {
            guard var components = URLComponents(string: "https://itunes.apple.com/search") else { continue }
            components.queryItems = [
                URLQueryItem(name: "term", value: term),
                URLQueryItem(name: "media", value: "music"),
                URLQueryItem(name: "entity", value: "song"),
                URLQueryItem(name: "limit", value: "15"),
                URLQueryItem(name: "country", value: store)
            ]
            guard let url = components.url,
                  let response: ITunesResponse = await getJSON(url),
                  let best = bestTrack(response.results, title: title, artist: artist, duration: duration),
                  let artworkURL = best.artworkUrl100.flatMap({ URL(string: $0.replacingOccurrences(of: "100x100", with: "600x600")) })
            else { continue }
            if let image = await downloadImage(artworkURL) { return image }
        }
        return nil
    }

    private static func bestTrack(_ tracks: [ITunesTrack], title: String, artist: String, duration: Double) -> ITunesTrack? {
        var winner: (score: Double, track: ITunesTrack)?
        for track in tracks {
            guard let artwork = track.artworkUrl100, !artwork.isEmpty else { continue }
            let score = matchScore(candidateTitle: track.trackName ?? "",
                                   candidateArtist: track.artistName ?? "",
                                   candidateDuration: Double(track.trackTimeMillis ?? 0) / 1000,
                                   title: title, artist: artist, duration: duration)
            if score > (winner?.score ?? 0) { winner = (score, track) }
        }
        guard let winner, winner.score >= 55 else { return nil }
        return winner.track
    }

    // MARK: KuGou lyrics

    private struct KugouSearchResponse: Decodable {
        struct Data: Decodable { let info: [Song]? }
        struct Song: Decodable {
            let songname: String?
            let singername: String?
            let duration: Int?
            let hash: String?
        }
        let data: Data?
    }

    private struct KugouLyricsSearchResponse: Decodable {
        struct Candidate: Decodable {
            let id: String?
            let accesskey: String?
            let song: String?
            let singer: String?
            let duration: Int?
        }
        let candidates: [Candidate]?
    }

    private struct KugouLyricsDownloadResponse: Decodable {
        let content: String?
    }

    private static func kugouLyrics(title: String, artist: String, duration: Double) async -> (lines: [LyricsLine], plain: String?)? {
        guard var components = URLComponents(string: "http://mobilecdn.kugou.com/api/v3/search/song") else { return nil }
        components.queryItems = [
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "keyword", value: searchTerm(title: title, artist: artist)),
            URLQueryItem(name: "page", value: "1"),
            URLQueryItem(name: "pagesize", value: "10")
        ]
        guard let url = components.url,
              let response: KugouSearchResponse = await getJSON(url),
              let songs = response.data?.info else { return nil }

        var winner: (score: Double, song: KugouSearchResponse.Song)?
        for song in songs {
            guard let hash = song.hash, !hash.isEmpty else { continue }
            let score = matchScore(candidateTitle: song.songname ?? "",
                                   candidateArtist: song.singername ?? "",
                                   candidateDuration: Double(song.duration ?? 0),
                                   title: title, artist: artist, duration: duration)
            if score > (winner?.score ?? 0) { winner = (score, song) }
        }
        guard let winner, winner.score >= 50 else { return nil }
        let picked = winner.song

        guard var lyricComponents = URLComponents(string: "http://krcs.kugou.com/search") else { return nil }
        lyricComponents.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "man", value: "yes"),
            URLQueryItem(name: "client", value: "mobi"),
            URLQueryItem(name: "keyword", value: searchTerm(title: title, artist: artist)),
            URLQueryItem(name: "duration", value: String(picked.duration ?? Int(duration))),
            URLQueryItem(name: "hash", value: picked.hash)
        ]
        guard let lyricURL = lyricComponents.url,
              let search: KugouLyricsSearchResponse = await getJSON(lyricURL),
              let candidates = search.candidates,
              !candidates.isEmpty else { return nil }

        let best = candidates.min { lhs, rhs in
            abs(Double(lhs.duration ?? 0) / 1000 - duration) < abs(Double(rhs.duration ?? 0) / 1000 - duration)
        }
        guard let candidate = best, let id = candidate.id, let accessKey = candidate.accesskey else { return nil }

        guard var downloadComponents = URLComponents(string: "http://lyrics.kugou.com/download") else { return nil }
        downloadComponents.queryItems = [
            URLQueryItem(name: "ver", value: "1"),
            URLQueryItem(name: "client", value: "pc"),
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "accesskey", value: accessKey),
            URLQueryItem(name: "fmt", value: "lrc"),
            URLQueryItem(name: "charset", value: "utf8")
        ]
        guard let downloadURL = downloadComponents.url,
              let download: KugouLyricsDownloadResponse = await getJSON(downloadURL),
              let encoded = download.content,
              let data = Data(base64Encoded: encoded),
              let text = String(data: data, encoding: .utf8) else { return nil }

        let lines = parseLRC(text)
        return lines.isEmpty ? ([], text) : (lines, nil)
    }

    // MARK: LRCLIB lyrics

    private struct LRCLIBTrack: Decodable {
        let trackName: String?
        let artistName: String?
        let duration: Double?
        let plainLyrics: String?
        let syncedLyrics: String?
    }

    private static func lrclibLyrics(title: String, artist: String, duration: Double) async -> (lines: [LyricsLine], plain: String?)? {
        guard var components = URLComponents(string: "https://lrclib.net/api/search") else { return nil }
        components.queryItems = [
            URLQueryItem(name: "track_name", value: cleanedTitle(title)),
            URLQueryItem(name: "artist_name", value: artist)
        ]
        guard let url = components.url, let tracks: [LRCLIBTrack] = await getJSON(url) else { return nil }

        var winner: (score: Double, track: LRCLIBTrack)?
        for track in tracks {
            let score = matchScore(candidateTitle: track.trackName ?? "",
                                   candidateArtist: track.artistName ?? "",
                                   candidateDuration: track.duration ?? 0,
                                   title: title, artist: artist, duration: duration)
            if score > (winner?.score ?? 0) { winner = (score, track) }
        }
        guard let winner, winner.score >= 45 else { return nil }

        if let synced = winner.track.syncedLyrics {
            let lines = parseLRC(synced)
            if !lines.isEmpty { return (lines, nil) }
        }
        if let plain = winner.track.plainLyrics, !plain.isEmpty { return ([], plain) }
        return nil
    }

    // MARK: Matching / parsing helpers

    private static func searchTerm(title: String, artist: String) -> String {
        let clean = cleanedTitle(title)
        return artist.isEmpty ? clean : "\(clean) \(artist)"
    }

    static func cleanedTitle(_ title: String) -> String {
        var value = title.trimmingCharacters(in: .whitespacesAndNewlines)
        for _ in 0..<2 {
            value = value.replacingOccurrences(of: #"^[\s\.\-_·、]+"#, with: "", options: .regularExpression)
            value = value.replacingOccurrences(of: #"^\d{1,3}[\s\.\-_、]+"#, with: "", options: .regularExpression)
        }
        return value.isEmpty ? title : value
    }

    private static func folded(_ text: String) -> String {
        text.applyingTransform(StringTransform(rawValue: "Traditional-Simplified"), reverse: false) ?? text
    }

    private static func normalized(_ text: String) -> String {
        folded(text).lowercased().unicodeScalars
            .filter { CharacterSet.alphanumerics.contains($0) }
            .map(String.init)
            .joined()
    }

    private static func matchScore(candidateTitle: String,
                                   candidateArtist: String,
                                   candidateDuration: Double,
                                   title: String,
                                   artist: String,
                                   duration: Double) -> Double {
        let targetTitle = normalized(cleanedTitle(title))
        let targetArtist = normalized(artist)
        let candidate = normalized(cleanedTitle(candidateTitle))
        guard !targetTitle.isEmpty, !candidate.isEmpty else { return -100 }

        var score = 0.0
        if candidate == targetTitle {
            score += 60
        } else if candidate.contains(targetTitle) || targetTitle.contains(candidate) {
            score += 35
        } else {
            return -100
        }

        if !targetArtist.isEmpty {
            let candidateArtistNormalized = normalized(candidateArtist)
            if candidateArtistNormalized == targetArtist {
                score += 30
            } else if candidateArtistNormalized.contains(targetArtist) || targetArtist.contains(candidateArtistNormalized) {
                score += 15
            } else {
                score -= 25
            }
        }

        let lowered = candidateTitle.lowercased()
        if lowered.contains("live") || candidateTitle.contains("现场") { score -= 12 }
        if candidateTitle.contains("伴奏") || lowered.contains("instrumental") { score -= 20 }

        if duration > 0, candidateDuration > 0 {
            let diff = abs(candidateDuration - duration)
            if diff <= 3 { score += 25 }
            else if diff <= 10 { score += 8 }
            else if diff > 30 { score -= 30 }
            else { score -= diff / 3 }
        }
        return score
    }

    static func parseLRC(_ text: String) -> [LyricsLine] {
        let timePattern = #"\[(\d{1,2}):(\d{1,2})(?:[\.:](\d{1,3}))?\]"#
        guard let regex = try? NSRegularExpression(pattern: timePattern) else { return [] }
        var parsed: [(Double, String)] = []

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let ns = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty, let last = matches.last else { continue }
            let contentStart = last.range.location + last.range.length
            let content = ns.substring(from: contentStart).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else { continue }

            for match in matches {
                let minute = Double(ns.substring(with: match.range(at: 1))) ?? 0
                let second = Double(ns.substring(with: match.range(at: 2))) ?? 0
                var fraction = 0.0
                if match.range(at: 3).location != NSNotFound {
                    let digits = ns.substring(with: match.range(at: 3))
                    fraction = (Double(digits) ?? 0) / pow(10, Double(digits.count))
                }
                parsed.append((minute * 60 + second + fraction, content))
            }
        }

        parsed.sort { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }
        var result: [LyricsLine] = []
        for (index, item) in parsed.enumerated() {
            if let previous = result.last, abs(previous.time - item.0) < 0.01, previous.text == item.1 { continue }
            result.append(LyricsLine(id: index, time: item.0, text: item.1))
        }
        return result
    }

    // MARK: Networking

    private static func getJSON<T: Decodable>(_ url: URL) async -> T? {
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func downloadImage(_ url: URL) async -> UIImage? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let image = UIImage(data: data) else { return nil }
        return image.resized(maxDimension: 700)
    }
}

private extension UIImage {
    func resized(maxDimension: CGFloat) -> UIImage {
        let maxSide = max(size.width, size.height)
        guard maxSide > maxDimension, maxSide > 0 else { return self }
        let ratio = maxDimension / maxSide
        let target = CGSize(width: size.width * ratio, height: size.height * ratio)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
