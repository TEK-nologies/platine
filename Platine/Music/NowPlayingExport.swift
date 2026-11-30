import Foundation
import Combine

/// Pour les scripts : ~/Library/Application Support/Platine/now-playing.json, réécrit quand le morceau,
/// la lecture ou la ligne de paroles change (barre d'état tmux, SketchyBar, Übersicht, Raycast…).
/// Désactivé par défaut (Réglages › Général).
final class NowPlayingExport {
    static let shared = NowPlayingExport()
    static var fileURL: URL { AppFiles.supportDirectory.appendingPathComponent("now-playing.json") }
    private var cancellables = Set<AnyCancellable>()
    private var timer: Timer?
    private var lastPayload = ""

    func start() {
        Prefs.shared.$exportNowPlaying.removeDuplicates()
            .sink { [weak self] on in self?.apply(on) }
            .store(in: &cancellables)
    }

    private func apply(_ on: Bool) {
        timer?.invalidate(); timer = nil
        guard on else { try? FileManager.default.removeItem(at: Self.fileURL); lastPayload = ""; return }
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.write() }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
        write()
    }

    private func write() {
        let music = MusicController.shared
        let lyrics = LyricsStore.shared
        var dict: [String: Any] = ["playing": music.isPlaying]
        if let t = music.track {
            dict["title"] = t.title
            dict["artist"] = t.artist
            dict["album"] = t.album
            dict["source"] = t.source.label
            dict["duration"] = t.duration
            if lyrics.status == .synced, let i = lyrics.index(at: lyrics.position) {
                dict["lyric"] = lyrics.lines[i].text
            }
        }
        // La position change sans cesse : on ne réécrit que si autre chose a changé (ou toutes les 5 s).
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]),
              let key = String(data: data, encoding: .utf8) else { return }
        let now = Date().timeIntervalSince1970
        if key == lastPayload && Int(now * 2) % 10 != 0 { return }
        lastPayload = key
        dict["position"] = (music.currentPosition * 10).rounded() / 10
        dict["updated"] = Int(now)
        if let out = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys]) {
            try? out.write(to: Self.fileURL, options: .atomic)
        }
    }
}
