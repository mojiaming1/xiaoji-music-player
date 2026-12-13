import Foundation

struct Song: Identifiable, Hashable {
    let url: URL
    let title: String
    let artist: String

    var id: String { url.path }

    static let audioExtensions: Set<String> = [
        "mp3", "m4a", "aac", "wav", "caf", "aif", "aiff", "flac", "ogg", "opus"
    ]

    init(url: URL) {
        self.url = url
        let stem = url.deletingPathExtension().lastPathComponent
        let parts = stem.components(separatedBy: " - ")
        if parts.count >= 2, parts[0].count <= 24 {
            self.artist = parts[0].trimmingCharacters(in: .whitespaces)
            self.title = parts.dropFirst().joined(separator: " - ").trimmingCharacters(in: .whitespaces)
        } else {
            self.artist = ""
            self.title = stem
        }
    }
}

enum SongLibrary {
    static func load() -> [Song] {
        let manager = FileManager.default
        guard let documents = manager.urls(for: .documentDirectory, in: .userDomainMask).first else { return [] }
        var result: [Song] = []
        let keys: [URLResourceKey] = [.isRegularFileKey]
        guard let enumerator = manager.enumerator(at: documents,
                                                  includingPropertiesForKeys: keys,
                                                  options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
        for case let fileURL as URL in enumerator {
            let ext = fileURL.pathExtension.lowercased()
            guard Song.audioExtensions.contains(ext) else { continue }
            guard (try? fileURL.resourceValues(forKeys: Set(keys)).isRegularFile) ?? false else { continue }
            result.append(Song(url: fileURL))
        }
        return result.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    static func formatted(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
