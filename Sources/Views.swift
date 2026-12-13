import Foundation
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var player: Player
    @ObservedObject private var favorites = FavoritesStore.shared
    @State private var search = ""

    private var filtered: [Song] {
        guard !search.trimmingCharacters(in: .whitespaces).isEmpty else { return player.songs }
        let key = search.lowercased()
        return player.songs.filter {
            $0.title.lowercased().contains(key) || $0.artist.lowercased().contains(key)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [Color(red: 0.07, green: 0.07, blue: 0.10),
                                        Color(red: 0.12, green: 0.09, blue: 0.16)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()

                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(filtered) { song in
                            HStack(spacing: 0) {
                                Button {
                                    player.play(song, in: filtered)
                                } label: {
                                    SongRow(song: song, isCurrent: player.current == song, isPlaying: player.isPlaying)
                                }
                                .buttonStyle(.plain)

                                FavoriteButton(song: song)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(Color.white.opacity(0.055)))
                            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .padding(.bottom, 110)
                }
                .scrollIndicators(.hidden)
                .searchable(text: $search, prompt: "搜索歌曲或歌手")

                if player.songs.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 44))
                            .foregroundStyle(.secondary)
                        Text("还没有歌")
                            .font(.title3.weight(.semibold))
                        Text("把音频文件放进「文件 → 小鸡音乐」文件夹，再回来下拉刷新")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                        Button("重新扫描") { player.loadLibrary() }
                            .buttonStyle(.borderedProminent)
                            .padding(.top, 4)
                    }
                }
            }
            .navigationTitle("手机里的歌")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let song = player.current {
                    NowPlayingBar(song: song)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink {
                        FavoritesView()
                    } label: {
                        Image(systemName: favorites.ids.isEmpty ? "heart" : "heart.fill")
                            .foregroundStyle(favorites.ids.isEmpty
                                             ? Color.white.opacity(0.35)
                                             : Color(red: 1.0, green: 0.32, blue: 0.48))
                    }
                    .accessibilityLabel("我的喜欢")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 14) {
                        NavigationLink {
                            TelegramView()
                        } label: {
                            Image(systemName: "paperplane")
                        }
                        .accessibilityLabel("Telegram 音源")

                        Button {
                            player.loadLibrary()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
        }
        .task { player.loadLibrary() }
    }
}

private struct FavoritesView: View {
    @EnvironmentObject private var player: Player
    @ObservedObject private var favorites = FavoritesStore.shared
    @State private var search = ""

    private var songs: [Song] {
        let favoritesOnly = player.songs.filter { favorites.contains($0) }
        let key = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !key.isEmpty else { return favoritesOnly }
        return favoritesOnly.filter {
            $0.title.lowercased().contains(key) || $0.artist.lowercased().contains(key)
        }
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.07, green: 0.07, blue: 0.10),
                                    Color(red: 0.12, green: 0.09, blue: 0.16)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()

            List {
                ForEach(songs) { song in
                    HStack(spacing: 0) {
                        Button {
                            player.play(song, in: songs)
                        } label: {
                            SongRow(song: song, isCurrent: player.current == song, isPlaying: player.isPlaying)
                        }
                        .buttonStyle(.plain)

                        FavoriteButton(song: song)
                    }
                    .listRowBackground(Color.white.opacity(0.04))
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .searchable(text: $search, prompt: "搜索我的喜欢")

            if songs.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "heart")
                        .font(.system(size: 44))
                        .foregroundStyle(.secondary)
                    Text(search.isEmpty ? "还没有收藏" : "没有找到")
                        .font(.title3.weight(.semibold))
                    if search.isEmpty {
                        Text("点歌曲右边的灰色爱心，就会变成红色并收进这里")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 40)
                    }
                }
            }
        }
        .navigationTitle("我的喜欢")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let song = player.current {
                NowPlayingBar(song: song)
            }
        }
    }
}

private struct SongRow: View {
    let song: Song
    let isCurrent: Bool
    let isPlaying: Bool
    @State private var artwork: UIImage?

    var body: some View {
        HStack(spacing: 12) {
            SongArtwork(image: artwork, size: 56, isCurrent: isCurrent, isPlaying: isPlaying)

            VStack(alignment: .leading, spacing: 4) {
                Text(song.title)
                    .font(.system(size: 16, weight: isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? Color(red: 0.95, green: 0.55, blue: 0.62) : .white)
                    .lineLimit(1)
                if !song.artist.isEmpty {
                    Text(song.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
        }
        .padding(.vertical, 6)
        .task(id: song.id) {
            artwork = await CoverStore.shared.cover(for: song)
        }
    }
}

private struct SongArtwork: View {
    let image: UIImage?
    let size: CGFloat
    let isCurrent: Bool
    let isPlaying: Bool

    var body: some View {
        ArtworkView(image: image,
                    size: size,
                    placeholderSymbol: isCurrent && isPlaying ? "waveform" : "music.note")
            .overlay(alignment: .bottomTrailing) {
                if image != nil && isCurrent && isPlaying {
                    Circle()
                        .fill(Color.black.opacity(0.62))
                        .frame(width: size * 0.4, height: size * 0.4)
                        .overlay(
                            Image(systemName: "waveform")
                                .font(.system(size: size * 0.17, weight: .semibold))
                                .foregroundStyle(.white)
                        )
                        .offset(x: 3, y: 3)
                }
            }
    }
}

private struct ArtworkView: View {
    let image: UIImage?
    var size: CGFloat
    var placeholderSymbol = "music.note"

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(colors: [Color(red: 0.85, green: 0.42, blue: 0.52),
                                        Color(red: 0.45, green: 0.32, blue: 0.78)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay(Image(systemName: placeholderSymbol)
                        .font(.system(size: size * 0.28, weight: .medium))
                        .foregroundStyle(.white.opacity(0.88)))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
            .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
    }
}

private struct Scrubber: View {
    @EnvironmentObject private var player: Player
    var showLabels = true
    @State private var scrubValue: Double?

    var body: some View {
        VStack(spacing: 6) {
            Slider(value: Binding(get: { scrubValue ?? player.elapsed },
                                  set: { scrubValue = $0 }),
                   in: 0...max(player.duration, 1),
                   onEditingChanged: { editing in
                       guard !editing, let value = scrubValue else { return }
                       player.seek(to: value)
                       scrubValue = nil
                   })
                .tint(Color(red: 0.95, green: 0.55, blue: 0.62))

            if showLabels {
                HStack(spacing: 6) {
                    Text(SongLibrary.formatted(scrubValue ?? player.elapsed))
                        .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                    Spacer()
                    Text(SongLibrary.formatted(player.duration))
                        .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct PlaybackButtons: View {
    @EnvironmentObject private var player: Player
    var iconSize: CGFloat = 20
    var mainSize: CGFloat = 38

    var body: some View {
        HStack(spacing: 34) {
            Button { player.previous() } label: {
                Image(systemName: "backward.fill").font(.system(size: iconSize))
            }
            Button { player.toggle() } label: {
                Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: mainSize))
                    .foregroundStyle(Color(red: 0.95, green: 0.55, blue: 0.62))
            }
            Button { player.next() } label: {
                Image(systemName: "forward.fill").font(.system(size: iconSize))
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}

private struct NowPlayingBar: View {
    @EnvironmentObject private var player: Player
    let song: Song
    @State private var showFull = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    showFull = true
                } label: {
                    HStack(spacing: 10) {
                        FoliaArtwork(image: player.artwork, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("正在播放")
                                .font(.system(size: 10, weight: .medium))
                                .tracking(1.2)
                                .foregroundStyle(.white.opacity(0.42))
                            Text(player.displayTitle.isEmpty ? song.title : player.displayTitle)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(player.displayArtist.isEmpty ? "小鸡音乐" : player.displayArtist)
                                .font(.caption2)
                                .foregroundStyle(.white.opacity(0.48))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                    }
                }
                .buttonStyle(.plain)

                Button {
                    player.toggle()
                } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(.white))
                }
                .buttonStyle(.plain)

                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 32, height: 40)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 2)

            FoliaScrubber()
                .padding(.horizontal, 12)
                .padding(.bottom, 7)
        }
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.ultraThinMaterial)
                RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Color.black.opacity(0.5))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
            .strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
        .fullScreenCover(isPresented: $showFull) {
            FoliaNowPlayingView(song: song)
        }
    }
}

private struct NowPlayingView: View {
    @EnvironmentObject private var player: Player
    @Environment(\.dismiss) private var dismiss
    let song: Song

    private var title: String {
        player.displayTitle.isEmpty ? song.title : player.displayTitle
    }

    private var artist: String {
        player.displayArtist.isEmpty ? "小鸡音乐" : player.displayArtist
    }

    private var currentLineID: Int? {
        guard !player.lyrics.isEmpty else { return nil }
        let time = player.elapsed + 0.15
        var result: Int?
        for line in player.lyrics {
            if line.time <= time { result = line.id } else { break }
        }
        return result
    }

    var body: some View {
        NavigationStack {
            ZStack {
                LinearGradient(colors: [Color(red: 0.06, green: 0.06, blue: 0.09),
                                        Color(red: 0.14, green: 0.09, blue: 0.18)],
                               startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()

                if let artwork = player.artwork {
                    Image(uiImage: artwork)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: 70)
                        .opacity(0.28)
                        .ignoresSafeArea()
                }

                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 20) {
                            ArtworkView(image: player.artwork, size: 260)
                                .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
                                .padding(.top, 10)

                            VStack(spacing: 5) {
                                Text(title)
                                    .font(.title2.weight(.bold))
                                    .multilineTextAlignment(.center)
                                Text(artist)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }

                            lyricsSection
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 150)
                    }
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            scrollToCurrent(proxy, animated: false)
                        }
                    }
                    .onChange(of: player.lyrics.count) { _ in
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            scrollToCurrent(proxy, animated: false)
                        }
                    }
                    .onChange(of: currentLineID) { _ in
                        scrollToCurrent(proxy, animated: true)
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 10) {
                    Scrubber()
                    PlaybackButtons(iconSize: 26, mainSize: 52)
                        .padding(.bottom, 4)
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 6)
                .background(.ultraThinMaterial)
            }
            .navigationTitle("正在播放")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    FavoriteButton(song: song)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private var lyricsSection: some View {
        if !player.lyrics.isEmpty {
            VStack(spacing: 13) {
                ForEach(player.lyrics) { line in
                    LyricLineView(line: line,
                                  isCurrent: line.id == currentLineID,
                                  elapsed: player.elapsed)
                        .id(line.id)
                }
            }
            .padding(.top, 4)
        } else if let plain = player.plainLyrics, !plain.isEmpty {
            Text(plain)
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.72))
                .lineSpacing(7)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(spacing: 10) {
                if player.metadataNote == "正在匹配封面和歌词…" {
                    ProgressView().tint(.white)
                }
                Text(player.metadataNote ?? "暂无歌词")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if player.metadataNote != "正在匹配封面和歌词…" {
                    Button("重新匹配") {
                        player.rematchMetadata()
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)
                }
            }
            .padding(.top, 18)
        }
    }

    private func scrollToCurrent(_ proxy: ScrollViewProxy, animated: Bool) {
        guard let currentLineID else { return }
        if animated {
            withAnimation(.easeInOut(duration: 0.25)) {
                proxy.scrollTo(currentLineID, anchor: .center)
            }
        } else {
            proxy.scrollTo(currentLineID, anchor: .center)
        }
    }
}

private struct LyricLineView: View {
    let line: LyricsLine
    let isCurrent: Bool
    let elapsed: Double

    var body: some View {
        Group {
            if isCurrent && !line.words.isEmpty {
                Text(attributedLine)
            } else {
                Text(line.text)
                    .foregroundStyle(isCurrent
                                     ? Color(red: 0.98, green: 0.60, blue: 0.67)
                                     : Color.white.opacity(0.55))
            }
        }
        .font(.system(size: isCurrent ? 18 : 16,
                      weight: isCurrent ? .semibold : .regular))
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var attributedLine: AttributedString {
        var result = AttributedString()
        for word in line.words {
            var piece = AttributedString(word.text)
            let hasStarted = word.time <= elapsed + 0.04
            let isSinging = hasStarted && elapsed < word.time + max(word.duration, 0.06)
            if isSinging {
                piece.foregroundColor = Color(red: 1.0, green: 0.82, blue: 0.86)
            } else if hasStarted {
                piece.foregroundColor = Color(red: 0.98, green: 0.60, blue: 0.67)
            } else {
                piece.foregroundColor = Color.white.opacity(0.35)
            }
            result.append(piece)
        }
        return result
    }
}
