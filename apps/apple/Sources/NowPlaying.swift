import MediaPlayer
import Foundation

@MainActor final class SystemPlayback {
    static let shared = SystemPlayback()
    private weak var player: Player?
    private var targets: [(MPRemoteCommand,Any)] = []

    func attach(_ player: Player) {
        guard player !== self.player else { return }
        self.player = player
        for (command, target) in targets { command.removeTarget(target) }
        targets = []
        let center = MPRemoteCommandCenter.shared()
        func bind(_ command:MPRemoteCommand, _ perform:@escaping @MainActor (Player, Double?) -> Void) {
            let handle = command.addTarget { [weak player] event in
                guard let player else { return .noSuchContent }
                let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime
                Task { @MainActor in perform(player, position) }
                return .success
            }
            targets.append((command,handle))
        }
        bind(center.playCommand) { p,_ in if !p.playing && !p.resolving { p.toggle() } }
        bind(center.pauseCommand) { p,_ in p.pause() }
        bind(center.togglePlayPauseCommand) { p,_ in p.toggle() }
        bind(center.previousTrackCommand) { p,_ in p.step(-1) }
        bind(center.nextTrackCommand) { p,_ in p.step(1) }
        bind(center.changePlaybackPositionCommand) { p,time in
            if let time, time.isFinite { p.seek(time); p.save() }
        }
        update()
    }

    func update() {
        guard let player else { return }
        let center = MPNowPlayingInfoCenter.default()
        for (command,_) in targets { command.isEnabled = player.selected != nil }
        guard let song = player.selected else {
            center.nowPlayingInfo = nil
            #if os(macOS)
            center.playbackState = .stopped
            #endif
            return
        }
        center.nowPlayingInfo = [
            MPMediaItemPropertyTitle:song.name,
            MPMediaItemPropertyArtist:song.singer,
            MPMediaItemPropertyAlbumTitle:song.albumName,
            MPMediaItemPropertyPlaybackDuration:player.duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime:player.liveTime,
            MPNowPlayingInfoPropertyPlaybackRate:player.playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyPlaybackQueueCount:player.library.queue.count,
            MPNowPlayingInfoPropertyPlaybackQueueIndex:player.library.queue.firstIndex(of:song.id) ?? 0
        ]
        #if os(macOS)
        center.playbackState = player.playing ? .playing : .paused
        #endif
    }
}
