import AppKit
import Combine

enum PlayerSource: String, Codable {
    case spotify, music, browser

    var label: String {
        switch self {
        case .spotify: return "Spotify"
        case .music: return String(localized: "Musique")
        case .browser: return "YouTube"
        }
    }
}

/// Navigateurs dont on lit les onglets YouTube (uniquement s'ils sont déjà ouverts).
private struct Browser {
    let name: String
    let bundleID: String
    let isSafari: Bool

    static let all = [
        Browser(name: "Safari", bundleID: "com.apple.Safari", isSafari: true),
        Browser(name: "Google Chrome", bundleID: "com.google.Chrome", isSafari: false),
        Browser(name: "Arc", bundleID: "company.thebrowser.Browser", isSafari: false),
        Browser(name: "Brave Browser", bundleID: "com.brave.Browser", isSafari: false),
        Browser(name: "Microsoft Edge", bundleID: "com.microsoft.edgemac", isSafari: false),
    ]
}

struct Track: Equatable {
    var title: String
    var artist: String
    var album: String
    var duration: Double          // 0 = inconnue (vidéo du navigateur)
    var artworkURL: String?
    var source: PlayerSource
    /// App à ouvrir d'un clic sur le titre (navigateur pour une vidéo YouTube).
    var appBundleID: String? = nil

    var id: String { "\(source.rawValue)|\(title)|\(artist)|\(album)" }
    var hasTimeline: Bool { duration > 0 }
}

/// Lit le morceau en cours (Spotify, Musique, vidéo YouTube du navigateur) et pilote la lecture.
final class MusicController: ObservableObject {
    static let shared = MusicController()

    @Published private(set) var track: Track?
    @Published private(set) var isPlaying = false
    @Published private(set) var artwork: NSImage?
    @Published private(set) var palette: [NSColor] = ArtworkColors.defaults
    @Published private(set) var lastError: String?

    /// Position connue au moment `positionDate` ; la position courante est extrapolée.
    private var position: Double = 0
    private var positionDate = Date()

    private let queue = DispatchQueue(label: "platine.applescript", qos: .utility)
    private var scripts: [String: NSAppleScript] = [:]
    private var timer: Timer?
    private var artworkTrackID: String?
    private var refreshPending = false
    private var refreshAgain = false
    /// Incrémenté à chaque commande : une réponse partie avant la commande est périmée.
    private var commandSerial = 0

    var currentPosition: Double {
        guard let t = track, t.hasTimeline else { return 0 }
        let p = position + (isPlaying ? Date().timeIntervalSince(positionDate) : 0)
        return min(max(p, 0), t.duration)
    }

    var progress: Double {
        guard let t = track, t.hasTimeline else { return 0 }
        return currentPosition / t.duration
    }

    var accentColor: NSColor { palette.first ?? .systemBlue }

    func start() {
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(playerChanged(_:)),
                        name: NSNotification.Name("com.spotify.client.PlaybackStateChanged"), object: nil)
        dnc.addObserver(self, selector: #selector(playerChanged(_:)),
                        name: NSNotification.Name("com.apple.Music.playerInfo"), object: nil)
        scheduleTimer()
        refresh()
    }

    /// Interrogation régulière : toutes les 3 s pendant la lecture (resynchronise la position),
    /// toutes les 6 s sinon. Les changements de morceau arrivent instantanément par notification.
    private func scheduleTimer() {
        timer?.invalidate()
        let interval: TimeInterval = isPlaying ? 3 : 6
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 1
    }

    @objc private func playerChanged(_ note: Notification) {
        // La notification arrive parfois avant que l'app ait mis à jour son état.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.refresh() }
    }

    // MARK: - Lecture de l'état

    private struct PlayerState {
        let playing: Bool
        let track: Track?
        let position: Double
    }

    private static func isRunning(_ bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    func refresh() {
        // Une mise à jour est déjà en cours : on en refera une juste après (jamais de demande perdue,
        // sinon l'état affiché garde un temps de retard sur Spotify).
        guard !refreshPending else { refreshAgain = true; return }
        refreshPending = true
        refreshAgain = false
        let serialAtStart = commandSerial
        let preferred = Prefs.shared.preferredPlayer
        let browsersEnabled = Prefs.shared.browserVideosEnabled
        queue.async { [weak self] in
            guard let self else { return }
            // Ne jamais interroger une app fermée : AppleScript la lancerait.
            let spotify = preferred != .music && Self.isRunning("com.spotify.client")
            let music = preferred != .spotify && Self.isRunning("com.apple.Music")
            let browsers = browsersEnabled ? Browser.all.filter { Self.isRunning($0.bundleID) } : []
            Diagnostics.log("Lecteurs ouverts : spotify=\(spotify) musique=\(music) navigateurs=\(browsers.map(\.name))", key: "running")

            var states: [PlayerState] = []
            if spotify, let s = self.queryPlayer(.spotify) { states.append(s) }
            if music, let s = self.queryPlayer(.music) { states.append(s) }

            // Priorité : app qui joue > vidéo du navigateur qui joue > app en pause > vidéo en pause.
            let playingApp = states.first(where: { $0.playing && $0.track != nil })
            let video = playingApp == nil && !browsers.isEmpty ? self.queryBrowsers(browsers) : nil
            let pausedApp = states.first(where: { $0.track != nil && $0.track?.source == self.track?.source })
                ?? states.first(where: { $0.track != nil })
            let chosen = playingApp
                ?? (video?.playing == true ? video : nil)
                ?? pausedApp
                ?? video
            // Lecteur ouvert mais qui n'a pas répondu (lent, ou autorisation en attente) : on garde
            // le dernier état connu plutôt que d'effacer le morceau affiché.
            let noAnswer = chosen == nil && states.isEmpty && (spotify || music)
            DispatchQueue.main.async {
                self.refreshPending = false
                if self.commandSerial != serialAtStart {
                    // Une commande a été envoyée pendant la lecture de l'état : réponse périmée, on relit.
                    self.refresh()
                    return
                }
                if !noAnswer { self.apply(chosen) }
                if self.refreshAgain { self.refresh() }
            }
        }
    }

    private func apply(_ state: PlayerState?) {
        Diagnostics.log("Morceau : \(state?.track.map { "\($0.title) — \($0.artist) [\($0.source.label)]" } ?? "aucun"), lecture=\(state?.playing ?? false)",
                        key: "track")
        guard let state, let newTrack = state.track else {
            if track != nil { track = nil }
            if isPlaying { isPlaying = false; scheduleTimer() }
            artwork = nil
            artworkTrackID = nil
            palette = ArtworkColors.defaults
            return
        }
        if track != newTrack { track = newTrack }
        if isPlaying != state.playing { isPlaying = state.playing; scheduleTimer() }
        position = state.position
        positionDate = Date()
        if artworkTrackID != newTrack.id {
            artworkTrackID = newTrack.id
            loadArtwork(for: newTrack)
        }
    }

    // MARK: - Exécution des scripts

    /// Une file par app : une app qui ne répond pas (ou une demande d'autorisation en attente)
    /// ne bloque qu'elle-même, jamais Spotify ni le reste de Platine.
    private let scriptLock = NSLock()
    private var appQueues: [String: DispatchQueue] = [:]
    private var busyApps = Set<String>()

    private func appQueue(_ app: String) -> DispatchQueue {
        scriptLock.lock()
        defer { scriptLock.unlock() }
        if let q = appQueues[app] { return q }
        let q = DispatchQueue(label: "platine.applescript.\(app)", qos: .utility)
        appQueues[app] = q
        return q
    }

    private final class ScriptResult { var descriptor: NSAppleEventDescriptor?; var error: NSDictionary? }

    /// Exécute un script compilé une fois, avec un délai maximal. Renvoie (nil, nil) si l'app ne répond pas.
    private func run(_ key: String, app: String, _ source: String, timeout: Double = 2) -> (NSAppleEventDescriptor?, NSDictionary?) {
        scriptLock.lock()
        if busyApps.contains(app) { scriptLock.unlock(); return (nil, nil) }   // un script précédent attend encore
        busyApps.insert(app)
        scriptLock.unlock()

        let result = ScriptResult()
        let done = DispatchSemaphore(value: 0)
        appQueue(app).async { [self] in
            scriptLock.lock()
            var script = scripts[key]
            scriptLock.unlock()
            if script == nil, let s = NSAppleScript(source: source) {
                s.compileAndReturnError(nil)
                scriptLock.lock(); scripts[key] = s; scriptLock.unlock()
                script = s
            }
            var err: NSDictionary?
            let d = script?.executeAndReturnError(&err)
            scriptLock.lock()
            result.descriptor = err == nil ? d : nil
            result.error = err
            busyApps.remove(app)
            scriptLock.unlock()
            done.signal()
        }
        if done.wait(timeout: .now() + timeout) == .timedOut {
            Diagnostics.log("\(app) ne répond pas (autorisation en attente ?)", key: "timeout-\(app)")
            return (nil, nil)
        }
        scriptLock.lock()
        defer { scriptLock.unlock() }
        return (result.descriptor, result.error)
    }

    private func queryPlayer(_ source: PlayerSource) -> PlayerState? {
        let app = source == .spotify ? "Spotify" : "Music"
        let durationExpr = source == .spotify ? "(duration of t) / 1000" : "duration of t"
        let artworkExpr = source == .spotify ? ", artwork url of t" : ""
        // Attention : « st » est un mot réservé d'AppleScript (1st, 2nd…), d'où « pState ».
        let text = """
        tell application "\(app)"
            try
                set pState to player state as string
                if pState is "stopped" then return {pState}
                set t to current track
                return {pState, name of t, artist of t, album of t, \(durationExpr), player position\(artworkExpr)}
            on error
                return {"stopped"}
            end try
        end tell
        """
        let (result, err) = run("player-\(source.rawValue)", app: app, text)
        if let err {
            let msg = err[NSAppleScript.errorMessage] as? String ?? "Erreur AppleScript"
            let code = err[NSAppleScript.errorNumber] as? Int ?? 0
            Diagnostics.log("AppleScript \(source.label) erreur \(code) : \(msg)", key: "as-\(source.rawValue)")
            DispatchQueue.main.async {
                self.lastError = code == -1743
                    ? String(localized: "\(source.label) : autorisation refusée. Réglages Système › Confidentialité et sécurité › Automatisation.")
                    : "\(source.label) : \(msg) (\(code))"
            }
            return nil
        }
        guard let result, result.numberOfItems >= 1, let pState = result.atIndex(1)?.stringValue else { return nil }
        Diagnostics.log("AppleScript \(source.label) OK : \(pState)", key: "as-\(source.rawValue)")
        DispatchQueue.main.async { if self.lastError != nil { self.lastError = nil } }

        if pState == "stopped" || result.numberOfItems < 6 {
            return PlayerState(playing: false, track: nil, position: 0)
        }
        let art = result.numberOfItems >= 7 ? result.atIndex(7)?.stringValue : nil
        let track = Track(title: result.atIndex(2)?.stringValue ?? "",
                          artist: result.atIndex(3)?.stringValue ?? "",
                          album: result.atIndex(4)?.stringValue ?? "",
                          duration: result.atIndex(5)?.doubleValue ?? 0,
                          artworkURL: (art?.isEmpty ?? true) ? nil : art,
                          source: source)
        return PlayerState(playing: pState == "playing", track: track, position: result.atIndex(6)?.doubleValue ?? 0)
    }

    /// Cherche un onglet YouTube (vidéo) ouvert dans les navigateurs lancés.
    private func queryBrowsers(_ browsers: [Browser]) -> PlayerState? {
        for b in browsers {
            let tabTitle = b.isSafari ? "name of t" : "title of t"
            let text = """
            tell application "\(b.name)"
                repeat with w in windows
                    repeat with t in tabs of w
                        set u to URL of t
                        if u starts with "https://www.youtube.com/watch" or u starts with "https://youtube.com/watch" or u starts with "https://m.youtube.com/watch" or u starts with "https://music.youtube.com/watch" then return {u, \(tabTitle)}
                    end repeat
                end repeat
                return {}
            end tell
            """
            let (result, err) = run("browser-\(b.bundleID)", app: b.name, text)
            if let err {
                Diagnostics.log("AppleScript \(b.name) erreur \(err[NSAppleScript.errorNumber] ?? "?")", key: "as-\(b.bundleID)")
                continue
            }
            guard let result, result.numberOfItems >= 2,
                  let url = result.atIndex(1)?.stringValue,
                  let rawTitle = result.atIndex(2)?.stringValue else { continue }
            let parsed = Self.parseYouTubeTitle(rawTitle)
            let track = Track(title: parsed.title, artist: parsed.artist, album: "", duration: 0,
                              artworkURL: Self.youTubeThumbnail(for: url), source: .browser, appBundleID: b.bundleID)
            // Pas d'état de lecture fiable : on regarde si du son sort du Mac
            // (la capture reste active tant qu'une vidéo est affichée, voir AudioLevelMonitor).
            let playing = AudioLevelMonitor.shared.hasRecentSound
            return PlayerState(playing: playing, track: track, position: 0)
        }
        return nil
    }

    /// « (3) Daft Punk - One More Time (Official Video) - YouTube » → artiste « Daft Punk », titre « One More Time (Official Video) ».
    static func parseYouTubeTitle(_ raw: String) -> (title: String, artist: String) {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if let r = s.range(of: #"^\(\d+\)\s*"#, options: .regularExpression) { s.removeSubrange(r) }
        if let r = s.range(of: #"\s*-\s*YouTube$"#, options: .regularExpression) { s.removeSubrange(r) }
        s = s.trimmingCharacters(in: .whitespaces)
        if let dash = s.range(of: " - ") {
            let artist = String(s[..<dash.lowerBound]).trimmingCharacters(in: .whitespaces)
            let title = String(s[dash.upperBound...]).trimmingCharacters(in: .whitespaces)
            if !artist.isEmpty && !title.isEmpty { return (title, artist) }
        }
        return (s.isEmpty ? String(localized: "Vidéo YouTube") : s, "YouTube")
    }

    static func youTubeThumbnail(for url: String) -> String? {
        guard let items = URLComponents(string: url)?.queryItems,
              let id = items.first(where: { $0.name == "v" })?.value, !id.isEmpty else { return nil }
        return "https://i.ytimg.com/vi/\(id)/hqdefault.jpg"
    }

    // MARK: - Pochette

    private func loadArtwork(for t: Track) {
        let id = t.id
        let finish: (NSImage?) -> Void = { [weak self] image in
            // La palette est calculée hors du fil principal.
            let palette = image.map(ArtworkColors.palette(from:)) ?? ArtworkColors.defaults
            DispatchQueue.main.async {
                guard let self, self.artworkTrackID == id else { return }
                self.artwork = image
                self.palette = palette
            }
        }
        if let s = t.artworkURL, let url = URL(string: s) {
            URLSession.shared.dataTask(with: url) { data, _, _ in
                finish(data.flatMap(NSImage.init(data:)))
            }.resume()
            return
        }
        if t.source == .music {
            appQueue("Music").async {
                let src = """
                tell application "Music"
                    try
                        return raw data of artwork 1 of current track
                    end try
                end tell
                """
                var err: NSDictionary?
                let d = NSAppleScript(source: src)?.executeAndReturnError(&err)
                if let data = d?.data, !data.isEmpty, let img = NSImage(data: data) {
                    finish(img)
                } else {
                    self.searchITunesArtwork(t, completion: finish)
                }
            }
            return
        }
        searchITunesArtwork(t, completion: finish)
    }

    /// Dernier recours : l'API publique de recherche iTunes.
    private func searchITunesArtwork(_ t: Track, completion: @escaping (NSImage?) -> Void) {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [.init(name: "term", value: "\(t.artist) \(t.album)"),
                        .init(name: "entity", value: "album"),
                        .init(name: "limit", value: "1")]
        URLSession.shared.dataTask(with: c.url!) { data, _, _ in
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let first = (json["results"] as? [[String: Any]])?.first,
                  let small = first["artworkUrl100"] as? String,
                  let url = URL(string: small.replacingOccurrences(of: "100x100", with: "600x600")) else {
                completion(nil); return
            }
            URLSession.shared.dataTask(with: url) { d, _, _ in completion(d.flatMap(NSImage.init(data:))) }.resume()
        }.resume()
    }

    // MARK: - Commandes

    private enum Command {
        case playPause, next, previous, seek(Double)
    }

    private func perform(_ command: Command) {
        commandSerial += 1
        let source = track?.source
            ?? (Self.isRunning("com.spotify.client") ? .spotify : Self.isRunning("com.apple.Music") ? .music : nil)
        guard let source else { return }

        if source == .browser {
            // Les vidéos du navigateur se pilotent avec les touches multimédia du clavier.
            switch command {
            case .playPause: MediaKeys.post(.play)
            case .next: MediaKeys.post(.next)
            case .previous: MediaKeys.post(.previous)
            case .seek: return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.refresh() }
            return
        }

        let verb: String
        switch command {
        case .playPause: verb = "playpause"
        case .next: verb = "next track"
        case .previous: verb = "previous track"
        case .seek(let s): verb = "set player position to " + String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), s)
        }
        let app = source == .spotify ? "Spotify" : "Music"
        appQueue(app).async { [self] in
            let start = Date()
            let key = "cmd-\(app)-\(verb)"
            scriptLock.lock()
            var script = scripts[key]
            scriptLock.unlock()
            if script == nil, let s = NSAppleScript(source: "tell application \"\(app)\" to \(verb)") {
                s.compileAndReturnError(nil)
                // On ne garde que les commandes fixes (pas « aller à 1:23 », différent à chaque fois).
                if case .seek = command {} else { scriptLock.lock(); scripts[key] = s; scriptLock.unlock() }
                script = s
            }
            var err: NSDictionary?
            script?.executeAndReturnError(&err)
            Diagnostics.log("Commande \(verb) → \(app) en \(Int(Date().timeIntervalSince(start) * 1000)) ms\(err.map { " (erreur \($0[NSAppleScript.errorNumber] ?? "?"))" } ?? "")")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.refresh() }
        }
    }

    func playPause() {
        position = currentPosition
        positionDate = Date()
        isPlaying.toggle()
        perform(.playPause)
    }

    /// Ouvre l'app qui joue (Spotify, Musique ou le navigateur de la vidéo).
    func openSourceApp() {
        guard let t = track else { return }
        let id = t.appBundleID ?? (t.source == .spotify ? "com.spotify.client" : "com.apple.Music")
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    func next() { perform(.next) }
    func previous() { perform(.previous) }

    func seek(to seconds: Double) {
        guard track?.hasTimeline == true else { return }
        position = seconds
        positionDate = Date()
        perform(.seek(seconds))
    }
}

/// Touches multimédia (lecture, suivant, précédent), comprises par les navigateurs et la plupart des lecteurs.
enum MediaKeys {
    enum Key: Int { case play = 16, next = 17, previous = 18 }

    static func post(_ key: Key) {
        for down in [true, false] {
            let flags = NSEvent.ModifierFlags(rawValue: down ? 0xA00 : 0xB00)
            let data1 = (key.rawValue << 16) | ((down ? 0xA : 0xB) << 8)
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: flags,
                                           timestamp: 0, windowNumber: 0, context: nil,
                                           subtype: 8, data1: data1, data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
