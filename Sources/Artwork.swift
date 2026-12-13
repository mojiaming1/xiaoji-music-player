import Foundation
import UIKit

enum AlbumCoverStore {
    static func safeName(_ album: String) -> String {
        album.replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "/", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func image(named album: String) -> UIImage? {
        let safe = safeName(album)
        guard !safe.isEmpty,
              let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        let url = documents.appendingPathComponent("Covers", isDirectory: true)
            .appendingPathComponent(safe)
            .appendingPathExtension("jpg")
        guard let data = try? Data(contentsOf: url), let image = UIImage(data: data) else { return nil }
        return image
    }
}

@MainActor
final class CoverStore {
    static let shared = CoverStore()
    private let cache = NSCache<NSString, UIImage>()
    private var tasks: [String: Task<UIImage?, Never>] = [:]

    private init() {
        cache.countLimit = 80
    }

    func cover(for song: Song) async -> UIImage? {
        let key = song.id as NSString
        if let cached = cache.object(forKey: key) { return cached }
        if let task = tasks[song.id] { return await task.value }

        let task = Task<UIImage?, Never> {
            await MetadataService.artworkOnly(for: song)
        }
        tasks[song.id] = task
        let image = await task.value
        tasks[song.id] = nil

        guard let image else { return nil }
        let thumbnail = image.thumbnail(maxDimension: 180)
        cache.setObject(thumbnail, forKey: key)
        return thumbnail
    }
}

private extension UIImage {
    func thumbnail(maxDimension: CGFloat) -> UIImage {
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
