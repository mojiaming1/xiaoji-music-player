import AVFoundation
import MediaPlayer
import UIKit

@MainActor
final class Player: NSObject, ObservableObject {
    @Published var songs: [Song] = []
    @Published var current: Song?
    @Published var isPlaying = false
    @Published var elapsed: Double = 0
    @Published var duration: Double = 0
    @Published var errorText: String?

    private var audio: AVAudioPlayer?
    private var queue: [Song] = []
    private var timer: Timer?

    override init() {
        super.init()
        configureSession()
        configureRemoteCommands()
        loadLibrary()
    }

    func loadLibrary() {
        songs = SongLibrary.load()
    }

    func play(_ song: Song, in list: [Song]) {
        queue = list.isEmpty ? [song] : list
        start(song)
    }

    private func start(_ song: Song) {
        do {
            let player = try AVAudioPlayer(contentsOf: song.url)
            player.delegate = self
            player.prepareToPlay()
            audio = player
            current = song
            duration = player.duration
            elapsed = 0
            player.play()
            isPlaying = true
            errorText = nil
            startTimer()
            updateNowPlaying()
        } catch {
            errorText = "这首歌打不开：\(song.title)"
            isPlaying = false
            current = song
        }
    }

    func toggle() {
        guard let audio else {
            if let current { start(current) }
            return
        }
        if audio.isPlaying {
            audio.pause()
            isPlaying = false
        } else {
            audio.play()
            isPlaying = true
        }
        updateNowPlaying()
    }

    func next() { advance(by: 1) }

    func previous() {
        if elapsed > 3 { seek(to: 0); return }
        advance(by: -1)
    }

    private func advance(by offset: Int) {
        guard let current else { return }
        guard let index = queue.firstIndex(of: current) else { return }
        var nextIndex = index + offset
        if nextIndex < 0 { nextIndex = queue.count - 1 }
        if nextIndex >= queue.count { nextIndex = 0 }
        guard queue.indices.contains(nextIndex) else { return }
        start(queue[nextIndex])
    }

    func seek(to seconds: Double) {
        guard let audio else { return }
        let value = min(max(0, seconds), duration)
        audio.currentTime = value
        elapsed = value
        updateNowPlaying()
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    private func tick() {
        guard let audio else { return }
        elapsed = audio.currentTime
        if duration <= 0 { duration = audio.duration }
    }

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true)
        NotificationCenter.default.addObserver(self, selector: #selector(handleInterruption(_:)),
                                               name: AVAudioSession.interruptionNotification, object: session)
        NotificationCenter.default.addObserver(self, selector: #selector(handleRouteChange(_:)),
                                               name: AVAudioSession.routeChangeNotification, object: session)
    }

    @objc private func handleInterruption(_ note: Notification) {
        guard let info = note.userInfo,
              let raw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
        if type == .began {
            isPlaying = false
            updateNowPlaying()
        } else if type == .ended,
                  let optionsRaw = info[AVAudioSessionInterruptionOptionKey] as? UInt,
                  AVAudioSession.InterruptionOptions(rawValue: optionsRaw).contains(.shouldResume) {
            audio?.play()
            isPlaying = true
            updateNowPlaying()
        }
    }

    @objc private func handleRouteChange(_ note: Notification) {
        guard let info = note.userInfo,
              let raw = info[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: raw) else { return }
        if reason == .oldDeviceUnavailable {
            audio?.pause()
            isPlaying = false
            updateNowPlaying()
        }
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.resume() }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.next() }
            return .success
        }
        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previous() }
            return .success
        }
        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: event.positionTime) }
            return .success
        }
    }

    private func resume() {
        audio?.play()
        isPlaying = true
        updateNowPlaying()
    }

    private func pause() {
        audio?.pause()
        isPlaying = false
        updateNowPlaying()
    }

    func updateNowPlaying() {
        guard let current else { return }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: current.title,
            MPMediaItemPropertyArtist: current.artist.isEmpty ? "小鸡音乐" : current.artist,
            MPMediaItemPropertyAlbumTitle: "手机里的歌",
            MPNowPlayingInfoPropertyElapsedPlaybackTime: elapsed,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        UIApplication.shared.beginReceivingRemoteControlEvents()
    }
}

extension Player: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.advance(by: 1) }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in
            self.errorText = "解码失败：\(self.current?.title ?? "")"
            self.isPlaying = false
        }
    }
}
