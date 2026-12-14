import Foundation
import Combine

/// Cale automatiquement les paroles sur la voix réellement entendue.
///
/// Pendant ~40 s de lecture, Platine note l'énergie de la bande des voix (300–3000 Hz), 20 fois par
/// seconde (des niveaux, jamais du son). Il compare les montées d'énergie aux débuts de mots prévus par
/// les paroles, pour des décalages de −1,5 s à +1,5 s, et garde celui qui les aligne le mieux.
/// Le résultat n'est appliqué que s'il est net (pic bien au-dessus du reste) et confirmé par les deux
/// moitiés de l'écoute ; sinon rien ne change. Un réglage manuel du morceau a toujours priorité.
final class LyricsAutoSync: ObservableObject {
    static let shared = LyricsAutoSync()

    enum State: Equatable {
        case idle
        case listening(until: Date)
        case applied(ms: Double)
        case unsure
        case noSound
    }
    @Published private(set) var state: State = .idle

    static let window: Double = 40
    private var cancellables = Set<AnyCancellable>()
    private var work: DispatchWorkItem?
    private var trackKey: String?
    /// (uptime, position du lecteur) relevés chaque seconde : vérifient qu'il n'y a eu ni saut ni pause.
    private var clock: [(uptime: Double, position: Double)] = []
    private var clockTimer: Timer?

    func start() {
        // Nouveau morceau aux paroles synchronisées : on écoute une fois, après l'intro.
        LyricsStore.shared.$status.removeDuplicates()
            .combineLatest(MusicController.shared.$isPlaying.removeDuplicates())
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] status, playing in self?.consider(status: status, playing: playing) }
            .store(in: &cancellables)
    }

    private static func key(_ t: Track?) -> String? { t.map { "\($0.artist.lowercased())|\($0.title.lowercased())" } }

    private func consider(status: LyricsStore.Status, playing: Bool) {
        let key = Self.key(MusicController.shared.track)
        if key != trackKey { cancel(); trackKey = key; state = .idle }
        guard Prefs.shared.lyricsAutoSync, status == .synced, playing, let key,
              !Self.done.contains(key), !Self.manual.contains(key), work == nil else {
            if !playing { cancel() }
            return
        }
        listen(manualRequest: false)
    }

    /// « Recaler maintenant » (menu des paroles) : relance une écoute même si le morceau a déjà été calé.
    func recalibrate() {
        guard let key = Self.key(MusicController.shared.track) else { return }
        Self.manual.remove(key)
        Self.done.remove(key)
        cancel()
        listen(manualRequest: true)
    }

    private func listen(manualRequest: Bool) {
        guard AudioLevelMonitor.shared.isCapturing else {
            Diagnostics.log("Auto-synchro : pas de capture audio (autorisation « Enregistrement audio » ?)", key: "autosync")
            if manualRequest { state = .unsure }
            return
        }
        AudioLevelMonitor.shared.startVoiceRecording()
        clock = []
        let tick = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.clock.append((ProcessInfo.processInfo.systemUptime, MusicController.shared.currentPosition))
        }
        RunLoop.main.add(tick, forMode: .common)
        clockTimer = tick
        state = .listening(until: Date().addingTimeInterval(Self.window))
        let w = DispatchWorkItem { [weak self] in self?.finish() }
        work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.window, execute: w)
    }

    private func cancel() {
        work?.cancel(); work = nil
        clockTimer?.invalidate(); clockTimer = nil
        _ = AudioLevelMonitor.shared.stopVoiceRecording()
        if case .listening = state { state = .idle }
    }

    private func finish() {
        work = nil
        clockTimer?.invalidate(); clockTimer = nil
        let frames = AudioLevelMonitor.shared.stopVoiceRecording()
        guard let key = trackKey, key == Self.key(MusicController.shared.track) else { state = .idle; return }
        // Lecture continue ? (pas de saut, de pause ni de changement de morceau pendant l'écoute)
        let steady = zip(clock, clock.dropFirst()).allSatisfy { a, b in
            abs((b.position - a.position) - (b.uptime - a.uptime)) < 0.35
        }
        guard steady, clock.count >= Int(Self.window) - 3, frames.count > 300, let anchor = clock.last else {
            let jumps = zip(clock, clock.dropFirst()).map { a, b in (b.position - a.position) - (b.uptime - a.uptime) }
            Diagnostics.log("Auto-synchro : écoute interrompue (continu=\(steady), relevés=\(clock.count), tranches=\(frames.count), écarts max=\(String(format: "%.2f", jumps.map(abs).max() ?? 0)) s)")
            state = .idle
            return
        }
        // Silence complet : la musique ne sort pas de ce Mac (Spotify Connect, AirPlay vers un autre appareil…).
        if (frames.map(\.energy).max() ?? 0) < 1e-5 {
            Diagnostics.log("Auto-synchro : aucun son sur ce Mac (lecture sur un autre appareil ?), rien de changé")
            state = .noSound
            return
        }
        // Temps « morceau » de chaque tranche, à partir du dernier relevé de position.
        let start = frames[0].uptime
        let startPos = anchor.position - (anchor.uptime - start)
        let energies = frames.map(\.energy)
        let onsets = LyricsStore.shared.lines.flatMap { line in
            line.words.enumerated().map { i, w in (time: w.start, weight: i == 0 ? 2.0 : 1.0) }
        }
        Self.done.insert(key)
        // Données de réglage (niveaux uniquement, aucune donnée audio) : écrites seulement en mode diagnostic.
        if UserDefaults.standard.bool(forKey: "autosyncDebug") {
            let dump: [String: Any] = ["title": MusicController.shared.track?.title ?? "", "start": startPos, "step": 0.05,
                                       "energies": energies.map(Double.init),
                                       "onsets": onsets.map { [$0.time, $0.weight] },
                                       "spans": LyricsStore.shared.lines.compactMap { l in l.words.last.map { [l.time, $0.end] } }]
            if let d = try? JSONSerialization.data(withJSONObject: dump) {
                let name = "autosync-\(Int(Date().timeIntervalSince1970)).json"
                try? d.write(to: AppFiles.supportDirectory.appendingPathComponent(name))
            }
        }
        let spans = LyricsStore.shared.lines.compactMap { l -> (start: Double, end: Double)? in
            guard let last = l.words.last, !l.text.isEmpty else { return nil }
            return (l.time, max(last.end, l.time + 0.3))
        }
        guard let result = Self.estimateLag(lyricOnsets: onsets, lyricSpans: spans, energies: energies,
                                            startPosition: startPos, frameStep: 0.05) else {
            let guess = Self.estimateLag(lyricOnsets: onsets, lyricSpans: spans, energies: energies,
                                         startPosition: startPos, frameStep: 0.05, minConfidence: 0)
            Diagnostics.log("Auto-synchro : pas assez net pour « \(MusicController.shared.track?.title ?? "") », rien de changé"
                + (guess.map { String(format: String(localized: " (meilleure piste %+.2f s, netteté %.1f)"), -$0.lag, $0.confidence) } ?? String(localized: " (moitiés en désaccord)")))
            state = .unsure
            return
        }
        // La voix arrive `lag` s après les paroles prévues → il faut avancer la position des paroles d'autant.
        let totalMs = -result.lag * 1000
        let songMs = (totalMs - Prefs.shared.lyricsOffsetMs).rounded()
        Diagnostics.log(String(format: "Auto-synchro : décalage %+.0f ms (netteté %.1f)", songMs, result.confidence))
        if abs(songMs - LyricsStore.shared.songOffsetMs) >= 100 {
            LyricsStore.shared.setSongOffset(songMs, manual: false)
        }
        state = .applied(ms: LyricsStore.shared.songOffsetMs)
    }

    /// Marque le morceau comme réglé à la main : l'auto-synchro ne le touchera plus.
    static func markManual() {
        if let k = key(MusicController.shared.track) { manual.insert(k) }
    }

    // MARK: - Mémoire

    private static func set(_ name: String) -> Set<String> { Set(UserDefaults.standard.stringArray(forKey: name) ?? []) }
    private static var done: Set<String> {
        get { set("lyricsAutoSynced") }
        set { UserDefaults.standard.set(Array(newValue.suffix(2000)), forKey: "lyricsAutoSynced") }
    }
    private static var manual: Set<String> {
        get { set("lyricsManualSync") }
        set { UserDefaults.standard.set(Array(newValue.suffix(2000)), forKey: "lyricsManualSync") }
    }

    // MARK: - Calcul (fonction pure, testée)

    /// - lyricOnsets : débuts de mots prévus (temps du morceau, en s) et leur poids (début de ligne = 2).
    /// - lyricSpans : intervalles où l'on chante (du début au dernier mot de chaque ligne).
    /// - energies : énergie de la bande des voix, une valeur toutes les `frameStep` s, la première à `startPosition`.
    /// - Retour : `lag` (s) = de combien la voix entendue arrive APRÈS les paroles prévues, et la netteté du pic.
    ///
    /// Deux indices combinés : les attaques (débuts de mots) et l'activité (chant / silences entre les lignes,
    /// lissée sur 0,5 s pour gommer la batterie). Chacun est ramené en écarts-types, puis additionné.
    static func estimateLag(lyricOnsets: [(time: Double, weight: Double)], lyricSpans: [(start: Double, end: Double)] = [],
                            energies: [Float], startPosition: Double, frameStep: Double,
                            maxLag: Double = 1.5, minConfidence: Double = 2.8) -> (lag: Double, confidence: Double)? {
        let n = energies.count
        guard n > 100 else { return nil }
        let maxK = Int(maxLag / frameStep)
        let gridStart = startPosition - Double(maxK) * frameStep
        let m = n + 2 * maxK
        func centered(_ v: [Double]) -> [Double] { let mu = v.reduce(0, +) / Double(max(v.count, 1)); return v.map { $0 - mu } }

        // Voix : attaques et activité.
        let logE = energies.map { log(Double($0) + 1e-5) }
        var flux = [Double](repeating: 0, count: n)
        for i in 3..<n { flux[i] = max(0, logE[i] - (logE[i - 1] + logE[i - 2] + logE[i - 3]) / 3) }
        flux = centered(flux).map { max(0, $0) }
        let win = max(1, Int(0.5 / frameStep))
        var activity = [Double](repeating: 0, count: n)
        var acc = 0.0
        for i in 0..<n {
            acc += logE[i]
            if i >= win { acc -= logE[i - win] }
            activity[max(0, i - win / 2)] = acc / Double(min(i + 1, win))
        }
        activity = centered(activity)

        // Paroles : impulsions aux débuts de mots, créneaux pendant le chant.
        var onsetGrid = [Double](repeating: 0, count: m)
        var counted = 0
        for o in lyricOnsets {
            let x = (o.time - gridStart) / frameStep
            guard x > 2, x < Double(m - 3) else { continue }
            counted += 1
            let c = Int(x.rounded())
            for j in max(0, c - 3)...min(m - 1, c + 3) {
                let d = (Double(j) - x) * frameStep / 0.06
                onsetGrid[j] += o.weight * exp(-0.5 * d * d)
            }
        }
        guard counted >= 12 else { return nil }
        let spans = lyricSpans.isEmpty ? Self.spans(from: lyricOnsets) : lyricSpans
        var singGrid = [Double](repeating: 0, count: m)
        for sp in spans {
            let a = max(0, Int(((sp.start - gridStart) / frameStep).rounded()))
            let b = min(m - 1, Int(((sp.end - gridStart) / frameStep).rounded()))
            if a <= b { for j in a...b { singGrid[j] = 1 } }
        }
        singGrid = centered(singGrid)

        func correlate(_ a: [Double], _ g: [Double], _ range: Range<Int>) -> [Double] {
            (-maxK...maxK).map { k in
                var s = 0.0
                for i in range { s += a[i] * g[i + maxK - k] }
                return s
            }
        }
        func zscores(_ c: [Double]) -> [Double] {
            let mu = c.reduce(0, +) / Double(c.count)
            let sd = sqrt(c.map { ($0 - mu) * ($0 - mu) }.reduce(0, +) / Double(c.count))
            return c.map { sd > 0 ? ($0 - mu) / sd : 0 }
        }
        func best(_ range: Range<Int>) -> (k: Int, z: Double) {
            let a = zscores(correlate(flux, onsetGrid, range))
            let b = zscores(correlate(activity, singGrid, range))
            let c = zscores(zip(a, b).map { $0 + $1 })
            let i = c.indices.max(by: { c[$0] < c[$1] })!
            return (i - maxK, c[i])
        }
        let whole = best(0..<n)
        let first = best(0..<n / 2)
        let second = best(n / 2..<n)
        // Pic net, et les deux moitiés d'accord (à 200 ms près).
        guard whole.z >= minConfidence, abs(first.k - whole.k) <= 4, abs(second.k - whole.k) <= 4,
              abs(whole.k) < maxK else { return nil }
        return (Double(whole.k) * frameStep, whole.z)
    }

    /// Sans intervalles fournis : une ligne = un groupe de mots séparés de moins de 0,6 s (début de ligne = poids > 1).
    static func spans(from onsets: [(time: Double, weight: Double)]) -> [(start: Double, end: Double)] {
        var out: [(start: Double, end: Double)] = []
        for o in onsets.sorted(by: { $0.time < $1.time }) {
            if o.weight > 1 || out.isEmpty || o.time - out[out.count - 1].end > 0.6 {
                out.append((o.time, o.time + 0.3))
            } else {
                out[out.count - 1].end = o.time + 0.3
            }
        }
        return out
    }
}
