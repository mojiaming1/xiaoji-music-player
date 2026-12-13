import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var player: Player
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

                List {
                    ForEach(filtered) { song in
                        Button {
                            player.play(song, in: filtered)
                        } label: {
                            SongRow(song: song, isCurrent: player.current == song, isPlaying: player.isPlaying)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Color.white.opacity(0.04))
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .searchable(text: $search, prompt: "搜索歌曲或歌手")

                if player.songs.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 44))
                            .foregroundStyle(.secondary)
                        Text("还没有歌").font(.title3.weight(.semibold))
                        Text("把音频文件放进「文件 → 小鸡音乐」文件夹，再回来点右上角刷新")
                            .font(.footnote).foregroundStyle(.secondary)
                            .multilineTextAlignment(.center).padding(.horizontal, 40)
                        Button("重新扫描") { player.loadLibrary() }
                            .buttonStyle(.borderedProminent).padding(.top, 4)
                    }
                }
            }
            .navigationTitle("手机里的歌")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let song = player.current { NowPlayingBar(song: song) }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { player.loadLibrary() } label: { Image(systemName: "arrow.clockwise") }
                }
            }
        }
        .task { player.loadLibrary() }
    }
}

private struct SongRow: View {
    let song: Song
    let isCurrent: Bool
    let isPlaying: Bool

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 8)
                .fill(LinearGradient(colors: [Color(red: 0.85, green: 0.42, blue: 0.52),
                                              Color(red: 0.45, green: 0.32, blue: 0.78)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: 42, height: 42)
                .overlay(Image(systemName: isCurrent && isPlaying ? "waveform" : "music.note")
                    .foregroundStyle(.white.opacity(0.9)))

            VStack(alignment: .leading, spacing: 3) {
                Text(song.title)
                    .font(.system(size: 16, weight: isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? Color(red: 0.95, green: 0.55, blue: 0.62) : .white)
                    .lineLimit(1)
                if !song.artist.isEmpty {
                    Text(song.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer()
        }
        .padding(.vertical, 6)
    }
}

private struct NowPlayingBar: View {
    @EnvironmentObject private var player: Player
    let song: Song

    var body: some View {
        VStack(spacing: 8) {
            Slider(value: Binding(get: { player.elapsed },
                                  set: { player.seek(to: $0) }),
                   in: 0...max(player.duration, 1))
                .tint(Color(red: 0.95, green: 0.55, blue: 0.62))

            HStack(spacing: 6) {
                Text(SongLibrary.formatted(player.elapsed))
                    .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Text(SongLibrary.formatted(player.duration))
                    .font(.caption2).monospacedDigit().foregroundStyle(.secondary)
            }

            HStack(spacing: 28) {
                Button { player.previous() } label: {
                    Image(systemName: "backward.fill").font(.system(size: 20))
                }
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(Color(red: 0.95, green: 0.55, blue: 0.62))
                }
                Button { player.next() } label: {
                    Image(systemName: "forward.fill").font(.system(size: 20))
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(song.artist.isEmpty ? "小鸡音乐" : song.artist)
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(.ultraThinMaterial)
        .overlay(Rectangle().frame(height: 0.5).foregroundStyle(.white.opacity(0.15)), alignment: .top)
    }
}
