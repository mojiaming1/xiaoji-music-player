import Foundation
import SwiftUI

@MainActor
final class FavoritesStore: ObservableObject {
    static let shared = FavoritesStore()

    @Published private(set) var ids: Set<String>

    private let defaultsKey = "xiaoji.favorite.song.ids"

    private init() {
        ids = Set(UserDefaults.standard.stringArray(forKey: defaultsKey) ?? [])
    }

    func contains(_ song: Song) -> Bool {
        ids.contains(song.favoriteID)
    }

    func toggle(_ song: Song) {
        if ids.contains(song.favoriteID) {
            ids.remove(song.favoriteID)
        } else {
            ids.insert(song.favoriteID)
        }
        UserDefaults.standard.set(Array(ids), forKey: defaultsKey)
    }
}

struct FavoriteButton: View {
    let song: Song
    @ObservedObject private var favorites = FavoritesStore.shared

    var body: some View {
        Button {
            favorites.toggle(song)
        } label: {
            Image(systemName: favorites.contains(song) ? "heart.fill" : "heart")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(favorites.contains(song)
                                 ? Color(red: 1.0, green: 0.32, blue: 0.48)
                                 : Color.white.opacity(0.35))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(favorites.contains(song) ? "取消收藏" : "收藏")
    }
}
