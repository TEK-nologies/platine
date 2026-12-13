import AppKit
import SwiftUI

extension DesktopStyle {
    /// Classe de la vue pour les appareils dessinés (nil : platine, pochette, fonds).
    var deviceClass: DeckView.Type? {
        switch self {
        case .cassette: return CassetteDeckView.self
        case .cd: return CDPlayerView.self
        case .wheel: return WheelPlayerView.self
        case .portableCD: return PortableCDView.self
        case .reel: return ReelRecorderView.self
        case .radio: return RadioSetView.self
        case .minidisc: return MiniDiscView.self
        case .stick: return StickPlayerView.self
        case .jukebox: return JukeboxView.self
        case .off, .turntable, .sleeve, .aura, .scene: return nil
        }
    }
    /// Les appareils à finition : la platine et tous les lecteurs dessinés.
    var hasFinish: Bool { self == .turntable || deviceClass != nil }
}

struct DeckRepresentable: NSViewRepresentable {
    let style: DesktopStyle
    @ObservedObject var music = MusicController.shared
    @ObservedObject var prefs = Prefs.shared

    func makeNSView(context: Context) -> DeckView {
        let v = (style.deviceClass ?? CassetteDeckView.self).init(frame: .zero)
        v.onAction = {
            switch $0 {
            case .previous: MusicController.shared.previous()
            case .playPause: MusicController.shared.playPause()
            case .next: MusicController.shared.next()
            case .seek(let f):
                if let d = MusicController.shared.track?.duration, d > 0 { MusicController.shared.seek(to: f * d) }
            }
        }
        return v
    }

    func updateNSView(_ view: DeckView, context: Context) {
        view.update(DeckView.State(title: music.track?.title ?? "", artist: music.track?.artist ?? "",
                                   artwork: music.artwork, playing: music.isPlaying, progress: music.progress,
                                   position: music.currentPosition, duration: music.track?.duration ?? 0,
                                   finish: prefs.deviceFinish))
    }
}
