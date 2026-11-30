import Foundation
import Combine
import CryptoKit

struct LyricWord {
    let text: String
    let start: Double
    let end: Double
}

struct LyricLine: Identifiable {
    let id: Int
    let time: Double
    let end: Double
    let text: String
    let words: [LyricWord]
}

/// Paroles synchronisées depuis LRCLIB (lrclib.net), avec cache disque.
/// LRCLIB donne le temps de chaque ligne ; le temps de chaque mot est réparti dans la ligne selon sa longueur.
final class LyricsStore: ObservableObject {
    static let shared = LyricsStore()

    enum Status: Equatable { case idle, loading, synced, plain, instrumental, notFound }

    @Published private(set) var lines: [LyricLine] = []
    @Published private(set) var plainText: String = ""
    @Published private(set) var status: Status = .idle

    private var cancellables = Set<AnyCancellable>()
    private var currentID: String?

    private struct LRCLibResponse: Codable {
        var syncedLyrics: String?
        var plainLyrics: String?
        var instrumental: Bool?
    }

    func start() {
        MusicController.shared.$track.removeDuplicates()
            .combineLatest(Prefs.shared.$lyricsEnabled.removeDuplicates())
            // Attendre que le morceau soit stable : pas de téléchargement pour les morceaux sautés.
            .debounce(for: .milliseconds(600), scheduler: RunLoop.main)
            .sink { [weak self] t, _ in self?.load(t) }
            .store(in: &cancellables)
    }

    /// Position utilisée pour les paroles (avec le décalage réglable).
    var position: Double {
        MusicController.shared.currentPosition + (Prefs.shared.lyricsOffsetMs + songOffsetMs) / 1000
    }

    // MARK: Décalage mémorisé pour chaque morceau

    private static let songOffsetsKey = "lyricsSongOffsets"
    private static func songKey(_ t: Track?) -> String? {
        guard let t else { return nil }
        return "\(t.artist.lowercased())|\(t.title.lowercased())"
    }

    /// Décalage propre au morceau en cours (en plus du réglage général), retenu pour la prochaine écoute.
    var songOffsetMs: Double {
        get {
            guard let k = Self.songKey(MusicController.shared.track),
                  let d = UserDefaults.standard.dictionary(forKey: Self.songOffsetsKey) as? [String: Double] else { return 0 }
            return d[k] ?? 0
        }
        set {
            guard let k = Self.songKey(MusicController.shared.track) else { return }
            var d = (UserDefaults.standard.dictionary(forKey: Self.songOffsetsKey) as? [String: Double]) ?? [:]
            d[k] = abs(newValue) < 1 ? nil : max(-5000, min(5000, newValue))
            UserDefaults.standard.set(d, forKey: Self.songOffsetsKey)
            objectWillChange.send()
        }
    }

    /// « Les paroles arrivent trop tard » → les avancer (et inversement). Réglage manuel : prioritaire.
    func nudge(_ ms: Double) { setSongOffset(songOffsetMs + ms, manual: true) }

    func setSongOffset(_ ms: Double, manual: Bool) {
        if manual { LyricsAutoSync.markManual() }
        songOffsetMs = ms
    }

    func index(at t: Double) -> Int? { Self.index(in: lines, at: t) }

    /// Dernière ligne commencée à l'instant `t` (recherche dichotomique).
    static func index(in lines: [LyricLine], at t: Double) -> Int? {
        guard !lines.isEmpty, t >= lines[0].time else { return nil }
        var lo = 0, hi = lines.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lines[mid].time <= t { lo = mid } else { hi = mid - 1 }
        }
        return lo
    }

    // MARK: - Chargement

    private func load(_ track: Track?) {
        lines = []
        plainText = ""
        // Les vidéos du navigateur n'ont pas de minutage : pas de paroles synchronisées possibles.
        guard let track, Prefs.shared.lyricsEnabled, track.hasTimeline else { status = .idle; currentID = nil; return }
        currentID = track.id
        status = .loading

        if let cached = readCache(track) {
            applyResponse(cached, for: track)
            return
        }

        Task {
            let response = await fetch(track)
            if let response { writeCache(response, track) }
            await MainActor.run {
                guard self.currentID == track.id else { return }
                if let response {
                    self.applyResponse(response, for: track)
                } else {
                    self.status = .notFound
                    Diagnostics.log("Paroles : introuvables pour « \(track.title) »", key: "lyrics")
                }
            }
        }
    }

    private func applyResponse(_ r: LRCLibResponse, for track: Track) {
        guard currentID == track.id else { return }
        if r.instrumental == true { status = .instrumental; return }
        if let synced = r.syncedLyrics, !synced.isEmpty {
            lines = Self.parseLRC(synced, duration: track.duration)
            status = lines.isEmpty ? .notFound : .synced
            Diagnostics.log("Paroles : \(lines.count) lignes synchronisées pour « \(track.title) »", key: "lyrics")
            return
        }
        if let plain = r.plainLyrics, !plain.isEmpty {
            plainText = plain
            status = .plain
            return
        }
        status = .notFound
    }

    private func fetch(_ t: Track) async -> LRCLibResponse? {
        var c = URLComponents(string: "https://lrclib.net/api/get")!
        c.queryItems = [
            .init(name: "artist_name", value: t.artist),
            .init(name: "track_name", value: t.title),
            .init(name: "album_name", value: t.album),
            .init(name: "duration", value: String(Int(t.duration.rounded()))),
        ]
        if let r = await request(c.url!), (r.syncedLyrics != nil || r.plainLyrics != nil || r.instrumental == true) {
            return r
        }
        // Recherche plus souple si la correspondance exacte échoue.
        var s = URLComponents(string: "https://lrclib.net/api/search")!
        s.queryItems = [.init(name: "track_name", value: t.title), .init(name: "artist_name", value: t.artist)]
        guard let data = await rawData(s.url!),
              let list = try? JSONDecoder().decode([LRCLibResponse].self, from: data) else { return nil }
        return list.first(where: { $0.syncedLyrics != nil }) ?? list.first
    }

    private func request(_ url: URL) async -> LRCLibResponse? {
        guard let data = await rawData(url) else { return nil }
        return try? JSONDecoder().decode(LRCLibResponse.self, from: data)
    }

    private func rawData(_ url: URL) async -> Data? {
        var req = URLRequest(url: url)
        req.setValue("Platine/1.0 (app personnelle macOS)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 10
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }

    // MARK: - Cache

    private func cacheURL(_ t: Track) -> URL {
        let digest = SHA256.hash(data: Data(t.id.utf8)).map { String(format: "%02x", $0) }.joined()
        return AppFiles.subdirectory("Lyrics").appendingPathComponent(String(digest.prefix(32)) + ".json")
    }

    private func readCache(_ t: Track) -> LRCLibResponse? {
        guard let data = try? Data(contentsOf: cacheURL(t)) else { return nil }
        return try? JSONDecoder().decode(LRCLibResponse.self, from: data)
    }

    private func writeCache(_ r: LRCLibResponse, _ t: Track) {
        if let data = try? JSONEncoder().encode(r) { try? data.write(to: cacheURL(t)) }
        Self.trimCache()
    }

    /// Garde le cache sous 400 fichiers (quelques Mo au plus) en supprimant les plus anciens.
    private static func trimCache() {
        let dir = AppFiles.subdirectory("Lyrics")
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]),
              files.count > 400 else { return }
        let sorted = files.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return a < b
        }
        sorted.prefix(files.count - 300).forEach { try? fm.removeItem(at: $0) }
    }

    // MARK: - Analyse LRC

    /// Lit un fichier LRC. Gère :
    /// - les balises de ligne `[mm:ss.xx]` (plusieurs par ligne possibles) ;
    /// - le LRC « enrichi » `<mm:ss.xx>mot` : le temps exact de chaque mot quand la source le donne ;
    /// - la balise `[offset:±ms]`.
    /// Sans minutage par mot, chaque mot reçoit une durée estimée d'après ses syllabes et la ponctuation.
    static func parseLRC(_ text: String, duration: Double) -> [LyricLine] {
        let lineTag = try! NSRegularExpression(pattern: #"\[(\d+):(\d+(?:[.:]\d+)?)\]"#)
        let wordTag = try! NSRegularExpression(pattern: #"<(\d+):(\d+(?:[.:]\d+)?)>"#)
        var offset = 0.0
        var raw: [(time: Double, text: String, timedWords: [(Double, String)])] = []

        func seconds(_ ns: NSString, _ m: NSTextCheckingResult) -> Double {
            let min = Double(ns.substring(with: m.range(at: 1))) ?? 0
            let sec = Double(ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ":", with: ".")) ?? 0
            return min * 60 + sec
        }

        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("[offset:") {
                let v = trimmed.dropFirst(8).dropLast().trimmingCharacters(in: .whitespaces)
                offset = (Double(v) ?? 0) / 1000
                continue
            }
            let ns = line as NSString
            let matches = lineTag.matches(in: line, range: NSRange(location: 0, length: ns.length))
            guard let last = matches.last else { continue }
            let body = ns.substring(from: last.range.location + last.range.length)

            // Mots minutés (LRC enrichi).
            let bns = body as NSString
            let wm = wordTag.matches(in: body, range: NSRange(location: 0, length: bns.length))
            var timed: [(Double, String)] = []
            for (k, m) in wm.enumerated() {
                let from = m.range.location + m.range.length
                let to = k + 1 < wm.count ? wm[k + 1].range.location : bns.length
                let word = bns.substring(with: NSRange(location: from, length: to - from)).trimmingCharacters(in: .whitespaces)
                timed.append((seconds(bns, m), word))
            }
            let plain = wordTag.stringByReplacingMatches(in: body, range: NSRange(location: 0, length: bns.length), withTemplate: "")
                .replacingOccurrences(of: "  ", with: " ")
                .trimmingCharacters(in: .whitespaces)
            for m in matches {
                raw.append((seconds(ns, m), plain, timed))
            }
        }
        // `[offset:+500]` = paroles en avance de 0,5 s : on les affiche plus tôt.
        raw = raw.map { ($0.time - offset, $0.text, $0.timedWords.map { ($0.0 - offset, $0.1) }) }
        raw.sort { $0.time < $1.time }

        var result: [LyricLine] = []
        for (i, item) in raw.enumerated() {
            let nextTime = i + 1 < raw.count ? raw[i + 1].time : max(duration, item.time + 5)
            let words: [LyricWord]
            if item.timedWords.count >= 2 {
                words = timedWords(item.timedWords, lineEnd: nextTime)
            } else {
                words = estimateWords(item.text, start: item.time, next: nextTime)
            }
            result.append(LyricLine(id: i, time: item.time, end: nextTime, text: item.text, words: words))
        }
        return result
    }

    private static func timedWords(_ list: [(Double, String)], lineEnd: Double) -> [LyricWord] {
        var words: [LyricWord] = []
        for (k, w) in list.enumerated() where !w.1.isEmpty {
            // La dernière balise peut être un temps de fin sans mot : elle borne le mot précédent.
            let end = k + 1 < list.count ? list[k + 1].0 : min(lineEnd, w.0 + 1.2)
            words.append(LyricWord(text: w.1, start: w.0, end: max(end, w.0 + 0.05)))
        }
        return words
    }

    /// Nombre de syllabes approximatif (groupes de voyelles), suffisant pour répartir le temps.
    static func syllables(_ word: String) -> Int {
        let vowels = Set("aeiouyàâäéèêëîïôöùûüœæáíóúãõ")
        var count = 0, inVowel = false
        for ch in word.lowercased() {
            let v = vowels.contains(ch)
            if v && !inVowel { count += 1 }
            inVowel = v
        }
        // Cas des écritures sans voyelles latines (japonais, coréen…) : un « temps » par caractère.
        if count == 0 { count = max(1, word.filter { $0.isLetter }.count) }
        // E muet final en français/anglais (« chante », « time ») : ne compte pas.
        if count > 1, word.lowercased().hasSuffix("e") { count -= 1 }
        return count
    }

    /// Estimation du temps de chaque mot quand la source ne le donne pas :
    /// un débit chanté d'environ 4,5 syllabes/s, une virgule = petite respiration,
    /// et la ligne ne déborde jamais sur la suivante.
    static func estimateWords(_ text: String, start: Double, next: Double) -> [LyricWord] {
        let parts = text.split(separator: " ").map(String.init)
        guard !parts.isEmpty else { return [] }
        let weights: [Double] = parts.map { p in
            var w = Double(syllables(p))
            if let last = p.last, ",;:".contains(last) { w += 0.6 }
            if let last = p.last, ".!?…".contains(last) { w += 0.9 }
            return w
        }
        let total = weights.reduce(0, +)
        let gap = max(0.4, next - start)
        // Durée chantée : le débit estimé, sans dépasser 92 % de l'écart avant la ligne suivante.
        let sung = min(gap * 0.92, max(0.8, total / 4.5 + 0.35))
        var t = start
        return zip(parts, weights).map { p, w in
            let d = sung * w / total
            defer { t += d }
            return LyricWord(text: p, start: t, end: t + d)
        }
    }
}
