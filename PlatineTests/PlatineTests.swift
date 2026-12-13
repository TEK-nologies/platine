import Vision
import CoreImage
import XCTest
import AppKit
@testable import Platine

final class LyricsParsingTests: XCTestCase {
    func testParsesTimestampsAndSortsLines() {
        let lrc = """
        [00:12.50]Deuxième ligne
        [00:05.00]Première ligne
        [01:02.25]Troisième ligne
        """
        let lines = LyricsStore.parseLRC(lrc, duration: 120)
        XCTAssertEqual(lines.map(\.text), ["Première ligne", "Deuxième ligne", "Troisième ligne"])
        XCTAssertEqual(lines[0].time, 5, accuracy: 0.001)
        XCTAssertEqual(lines[2].time, 62.25, accuracy: 0.001)
    }

    func testRepeatedTagsCreateOneLinePerTimestamp() {
        let lines = LyricsStore.parseLRC("[00:10.00][00:40.00]Refrain", duration: 60)
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines.map(\.time), [10, 40])
    }

    func testIgnoresMetadataAndBlankLines() {
        let lines = LyricsStore.parseLRC("[ar:Artiste]\n[ti:Titre]\n\n[00:01.00]Bonjour", duration: 30)
        XCTAssertEqual(lines.map(\.text), ["Bonjour"])
    }

    func testWordTimingsStayInsideTheLine() {
        let lines = LyricsStore.parseLRC("[00:10.00]un deux trois quatre\n[00:14.00]suite", duration: 30)
        let words = lines[0].words
        XCTAssertEqual(words.map(\.text), ["un", "deux", "trois", "quatre"])
        XCTAssertEqual(words.first!.start, 10, accuracy: 0.001)
        XCTAssertLessThanOrEqual(words.last!.end, 14 + 0.001)
        for (a, b) in zip(words, words.dropFirst()) {
            XCTAssertEqual(a.end, b.start, accuracy: 0.001, "les mots doivent se suivre sans trou")
        }
    }

    func testEmptyLineHasNoWords() {
        let lines = LyricsStore.parseLRC("[00:03.00]\n[00:05.00]Texte", duration: 10)
        XCTAssertTrue(lines[0].words.isEmpty)
    }

    func testIndexLookup() {
        let lines = LyricsStore.parseLRC("[00:05.00]A\n[00:10.00]B\n[00:20.00]C", duration: 30)
        XCTAssertNil(LyricsStore.index(in: lines, at: 2))
        XCTAssertEqual(LyricsStore.index(in: lines, at: 5), 0)
        XCTAssertEqual(LyricsStore.index(in: lines, at: 9.99), 0)
        XCTAssertEqual(LyricsStore.index(in: lines, at: 10), 1)
        XCTAssertEqual(LyricsStore.index(in: lines, at: 500), 2)
        XCTAssertNil(LyricsStore.index(in: [], at: 3))
    }
}

final class YouTubeTests: XCTestCase {
    func testSplitsArtistAndTitle() {
        let r = MusicController.parseYouTubeTitle("(3) Daft Punk - One More Time (Official Video) - YouTube")
        XCTAssertEqual(r.artist, "Daft Punk")
        XCTAssertEqual(r.title, "One More Time (Official Video)")
    }

    func testTitleWithoutArtist() {
        let r = MusicController.parseYouTubeTitle("Lofi hip hop radio - YouTube")
        XCTAssertEqual(r.artist, "YouTube")
        XCTAssertEqual(r.title, "Lofi hip hop radio")
    }

    func testKeepsYouTubeInsideTitle() {
        XCTAssertEqual(MusicController.parseYouTubeTitle("Best of YouTube").title, "Best of YouTube")
    }

    func testEmptyTitle() {
        XCTAssertEqual(MusicController.parseYouTubeTitle(" - YouTube").title, "Vidéo YouTube")
    }

    func testThumbnail() {
        XCTAssertEqual(MusicController.youTubeThumbnail(for: "https://www.youtube.com/watch?v=abc123&t=42"),
                       "https://i.ytimg.com/vi/abc123/hqdefault.jpg")
        XCTAssertNil(MusicController.youTubeThumbnail(for: "https://www.youtube.com/watch?list=xyz"))
    }

    func testBrowserTrackHasNoTimeline() {
        let t = Track(title: "x", artist: "y", album: "", duration: 0, artworkURL: nil, source: .browser)
        XCTAssertFalse(t.hasTimeline)
    }
}

final class HelperTests: XCTestCase {
    func testHexRoundTrip() {
        let c = NSColor(hex: "#5D8FC7")
        XCTAssertNotNil(c)
        XCTAssertEqual(c?.hexString, "#5D8FC7")
        XCTAssertNil(NSColor(hex: "pas une couleur"))
        XCTAssertNil(NSColor(hex: "#12345"))
    }

    func testFormatTime() {
        XCTAssertEqual(formatTime(0), "0:00")
        XCTAssertEqual(formatTime(75.9), "1:15")
        XCTAssertEqual(formatTime(-3), "0:00")
        XCTAssertEqual(formatTime(.nan), "0:00")
    }

    func testAirPodsSummary() {
        XCTAssertEqual(AirPodsInfo(name: "a", left: 80, right: 75).summary, "G 80% · D 75%")
        XCTAssertEqual(AirPodsInfo(name: "a", single: 90).summary, "90%")
        XCTAssertEqual(AirPodsInfo(name: "a").summary, "Connectés")
    }

    func testVividColorsStayBright() {
        var b: CGFloat = 0, s: CGFloat = 0, h: CGFloat = 0, a: CGFloat = 0
        ArtworkColors.vivid(NSColor(srgbRed: 0.05, green: 0.05, blue: 0.06, alpha: 1)).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        XCTAssertGreaterThanOrEqual(b, 0.85 - 0.001)
        XCTAssertGreaterThanOrEqual(s, 0.45 - 0.001)
    }

    func testPaletteFromImageHasThreeColors() {
        let image = NSImage(size: NSSize(width: 40, height: 40), flipped: false) { r in
            NSColor.red.setFill(); NSRect(x: 0, y: 0, width: 20, height: 40).fill()
            NSColor.blue.setFill(); NSRect(x: 20, y: 0, width: 20, height: 40).fill()
            return true
        }
        XCTAssertEqual(ArtworkColors.palette(from: image).count, 3)
    }

    func testSeededRandomIsDeterministic() {
        var a = SeededRandom(seed: 42), b = SeededRandom(seed: 42)
        for _ in 0..<20 {
            let x = a.next()
            XCTAssertEqual(x, b.next())
            XCTAssertTrue((0..<1).contains(x))
        }
    }

    func testWeatherCodes() {
        XCTAssertEqual(WeatherService.symbol(for: 0, isDay: true), "sun.max.fill")
        XCTAssertEqual(WeatherService.symbol(for: 0, isDay: false), "moon.stars.fill")
        XCTAssertEqual(WeatherService.label(for: 95), "Orage")
        XCTAssertEqual(WeatherService.label(for: 12345), "—")
    }

    func testKeychainRoundTrip() {
        let account = "test-\(UUID().uuidString)"
        Keychain.set(Data("secret".utf8), for: account)
        XCTAssertEqual(Keychain.get(account), Data("secret".utf8))
        Keychain.delete(account)
        XCTAssertNil(Keychain.get(account))
    }

    /// Seul le cas vide est testé : un faux mot de passe compterait comme une tentative de connexion ratée.
    func testEmptyPasswordIsRejectedWithoutAsking() {
        XCTAssertFalse(FaceUnlockService.verifyMacPassword(""))
    }

    // MARK: - Paroles mot à mot

    func testEnhancedLRCUsesExactWordTimes() {
        let lines = LyricsStore.parseLRC("[00:10.00]<00:10.00>Hello <00:10.80>my <00:11.50>friend <00:13.00>", duration: 30)
        XCTAssertEqual(lines.count, 1)
        XCTAssertEqual(lines[0].text, "Hello my friend")
        XCTAssertEqual(lines[0].words.map(\.text), ["Hello", "my", "friend"])
        XCTAssertEqual(lines[0].words[1].start, 10.8, accuracy: 0.001)
        XCTAssertEqual(lines[0].words[2].end, 13.0, accuracy: 0.001)
    }

    func testOffsetTagShiftsLines() {
        let lines = LyricsStore.parseLRC("[offset:+500]\n[00:10.00]Texte", duration: 30)
        XCTAssertEqual(lines.first?.time ?? 0, 9.5, accuracy: 0.001)
    }

    func testEstimatedWordsFollowSyllablesAndStayInLine() {
        let words = LyricsStore.estimateWords("je t'attendrai toujours", start: 5, next: 20)
        XCTAssertEqual(words.count, 3)
        // « t'attendrai » (3 syllabes) dure plus longtemps que « je » (1).
        XCTAssertGreaterThan(words[1].end - words[1].start, words[0].end - words[0].start)
        XCTAssertLessThanOrEqual(words.last!.end, 20)
        // Débit chanté réaliste : la ligne ne s'étire pas sur les 15 s d'écart.
        XCTAssertLessThan(words.last!.end, 8)
    }

    func testSyllableCount() {
        XCTAssertEqual(LyricsStore.syllables("chante"), 1)
        XCTAssertEqual(LyricsStore.syllables("musique"), 2)
        XCTAssertEqual(LyricsStore.syllables("愛してる"), 4)
    }

    // MARK: - Ce Mac

    func testFriendlyCameraName() {
        XCTAssertEqual(SystemInfo.friendlyCameraName("USB Camera VID:1133 PID:2075"), "Webcam Logitech (USB Camera VID:1133 PID:2075)")
        XCTAssertEqual(SystemInfo.friendlyCameraName("Caméra FaceTime HD"), "Caméra FaceTime HD")
    }

    /// Les empreintes du visage doivent se relire après un redémarrage (bug : dictionnaires imbriqués refusés).
    func testFacePrintsSurviveArchiving() throws {
        let ci = CIImage(color: CIColor(red: 0.5, green: 0.3, blue: 0.2)).cropped(to: CGRect(x: 0, y: 0, width: 128, height: 128))
        let cg = try XCTUnwrap(CIContext().createCGImage(ci, from: ci.extent))
        let req = VNGenerateImageFeaturePrintRequest()
        try VNImageRequestHandler(cgImage: cg).perform([req])
        let fp = try XCTUnwrap(req.results?.first)
        let data = try NSKeyedArchiver.archivedData(withRootObject: [fp], requiringSecureCoding: true)
        let back = try XCTUnwrap(FaceUnlockService.decodePrints(data))
        XCTAssertEqual(back.count, 1)
        var d: Float = 1
        try back[0].computeDistance(&d, to: fp)
        XCTAssertEqual(d, 0, accuracy: 0.0001)
    }

    // MARK: Auto-synchro des paroles

    /// Morceau simulé : batterie régulière (ne doit pas tromper), bruit, et voix qui commence chaque mot
    /// `vocalLag` s après le temps prévu par les paroles.
    private func simulated(vocalLag: Double, voice: Bool = true, seed: UInt64 = 7, jitter: Double = 0, voiceLevel: Double = 0.06)
        -> (onsets: [(time: Double, weight: Double)], energies: [Float]) {
        var r = SeededRandom(seed: seed)
        var onsets: [(time: Double, weight: Double)] = []
        var t = 31.0
        while t < 72 {
            let words = 4 + Int(r.next() * 5)
            for w in 0..<words {
                onsets.append((t, w == 0 ? 2 : 1))
                t += 0.22 + r.next() * 0.35
            }
            t += 0.6 + r.next() * 1.6
        }
        let step = 0.05, start = 30.0
        var e = [Float](repeating: 0, count: 800)
        for i in e.indices {
            let time = start + Double(i) * step
            var v = 0.02 + 0.01 * r.next()
            let beat = time.truncatingRemainder(dividingBy: 0.5)
            v += 0.05 * exp(-beat / 0.06)                       // grosse caisse
            if voice {
                for (n, o) in onsets.enumerated() {
                    // Les mots (pas les débuts de ligne) sont chantés un peu à côté du temps estimé.
                    let wobble = o.weight > 1 ? 0 : jitter * (2 * Double((n * 7919) % 101) / 100 - 1)
                    let d = time - (o.time + vocalLag + wobble)
                    if d >= 0 && d < 0.25 { v += voiceLevel * exp(-d / 0.12) }
                }
            }
            e[i] = Float(v)
        }
        return (onsets, e)
    }

    func testAutoSyncFindsLateVoice() throws {
        let s = simulated(vocalLag: 0.6)
        let r = try XCTUnwrap(LyricsAutoSync.estimateLag(lyricOnsets: s.onsets, energies: s.energies, startPosition: 30, frameStep: 0.05))
        XCTAssertEqual(r.lag, 0.6, accuracy: 0.051)
    }

    func testAutoSyncFindsEarlyVoice() throws {
        let s = simulated(vocalLag: -0.45, seed: 11)
        let r = try XCTUnwrap(LyricsAutoSync.estimateLag(lyricOnsets: s.onsets, energies: s.energies, startPosition: 30, frameStep: 0.05))
        XCTAssertEqual(r.lag, -0.45, accuracy: 0.051)
    }

    func testAutoSyncFindsZero() throws {
        let s = simulated(vocalLag: 0, seed: 3)
        let r = try XCTUnwrap(LyricsAutoSync.estimateLag(lyricOnsets: s.onsets, energies: s.energies, startPosition: 30, frameStep: 0.05))
        XCTAssertEqual(r.lag, 0, accuracy: 0.051)
    }

    /// Sans voix (batterie seule), rien ne doit être appliqué.
    func testAutoSyncRefusesWithoutVoice() {
        let s = simulated(vocalLag: 0, voice: false)
        XCTAssertNil(LyricsAutoSync.estimateLag(lyricOnsets: s.onsets, energies: s.energies, startPosition: 30, frameStep: 0.05))
    }

    func testAutoSyncToleratesRoughWordTiming() throws {
        let s = simulated(vocalLag: 0.35, seed: 21, jitter: 0.15, voiceLevel: 0.035)
        let r = try XCTUnwrap(LyricsAutoSync.estimateLag(lyricOnsets: s.onsets, energies: s.energies, startPosition: 30, frameStep: 0.05))
        XCTAssertEqual(r.lag, 0.35, accuracy: 0.101)
    }

    /// Paroles d'un autre morceau : ne doit rien appliquer.
    func testAutoSyncRefusesWrongLyrics() {
        let other = simulated(vocalLag: 0, seed: 905)
        let mine = simulated(vocalLag: 0, seed: 1305)
        XCTAssertNil(LyricsAutoSync.estimateLag(lyricOnsets: other.onsets, energies: mine.energies, startPosition: 30, frameStep: 0.05))
    }
}

/// Saisie sur l'écran verrouillé : les touches sont capturées, jamais envoyées.
final class KeystrokeInjectorTests: XCTestCase {
    /// Codes des touches enfoncées, dans l'ordre. `locked` reçoit le nombre d'événements déjà envoyés.
    private func keysTyped(_ password: String, locked: (Int) -> Bool) -> (done: Bool, down: [Int64], all: [CGEvent]) {
        var events: [CGEvent] = []
        let done = KeystrokeInjector.type(password, canContinue: { locked(events.count) }) { events.append($0) }
        let down = events.filter { $0.type == .keyDown }.map { $0.getIntegerValueField(.keyboardEventKeycode) }
        return (done, down, events)
    }

    func testTypesNothingWhenUnlocked() {
        let r = keysTyped("secret") { _ in false }
        XCTAssertFalse(r.done)
        XCTAssertTrue(r.all.isEmpty)
    }

    func testNoReturnIfUnlockedWhileTyping() {
        // Déverrouillage juste après le texte : Entrée ne doit pas partir.
        let full = keysTyped("secret") { _ in true }
        let r = keysTyped("secret") { $0 < full.all.count - 2 }
        XCTAssertFalse(r.done)
        XCTAssertFalse(r.down.contains(0x24))
    }

    func testClearsFieldWithLayoutIndependentKeys() {
        let r = keysTyped("secret") { _ in true }
        XCTAssertTrue(r.done)
        // ⌘→, ⌘⌫, le texte, Entrée. Jamais ⌘ + touche 0 (⌘Q sur un clavier AZERTY).
        XCTAssertEqual(r.down.filter { $0 != 0x37 }, [0x7C, 0x33, 0, 0x24])
        XCTAssertFalse(r.all.contains { $0.getIntegerValueField(.keyboardEventKeycode) == 0 && $0.flags.contains(.maskCommand) })
    }

    func testBatchesNeverSplitACharacter() {
        let text = String(repeating: "a", count: 19) + "🔑" + String(repeating: "b", count: 25)
        let batches = KeystrokeInjector.batches(text)
        XCTAssertTrue(batches.allSatisfy { $0.count <= 20 && !UTF16.isLeadSurrogate($0.last!) })
        XCTAssertEqual(String(decoding: batches.flatMap { $0 }, as: UTF16.self), text)
    }
}

private final class FakeAmbianceHost: AmbianceHost {
    var style = "turntable"
    var finish = "walnut"
    var wallpapers: [String: URL] = ["1": URL(fileURLWithPath: "/origine.heic")]
    func setWallpapers(_ urls: [String: URL]) { wallpapers = urls }
    func setWallpaperEverywhere(_ url: URL) { wallpapers = wallpapers.mapValues { _ in url } }
}

final class AmbianceEngineTests: XCTestCase {
    private func makeEngine() -> (AmbianceEngine, FakeAmbianceHost) {
        let suite = "platine.tests.ambiance"
        UserDefaults().removePersistentDomain(forName: suite)
        let host = FakeAmbianceHost()
        return (AmbianceEngine(host: host, store: UserDefaults(suiteName: suite)!), host)
    }

    func testEndingAFocusRestoresEverything() {
        let (engine, host) = makeEngine()
        engine.apply(Ambiance(style: "cd", finish: "ivory", wallpaper: URL(fileURLWithPath: "/nuit.jpg")))
        XCTAssertEqual(host.style, "cd")
        XCTAssertEqual(host.wallpapers["1"]?.path, "/nuit.jpg")
        engine.apply(Ambiance())
        XCTAssertEqual(host.style, "turntable")
        XCTAssertEqual(host.finish, "walnut")
        XCTAssertEqual(host.wallpapers["1"]?.path, "/origine.heic")
        XCTAssertNil(engine.baseline)
    }

    func testSwitchingFocusKeepsTheOriginalSettings() {
        let (engine, host) = makeEngine()
        engine.apply(Ambiance(style: "cd", wallpaper: URL(fileURLWithPath: "/travail.jpg")))
        engine.apply(Ambiance(style: "cassette"))
        XCTAssertEqual(host.style, "cassette")
        XCTAssertEqual(host.wallpapers["1"]?.path, "/origine.heic", "ce mode ne demande pas de fond d'écran")
        engine.apply(Ambiance())
        XCTAssertEqual(host.style, "turntable")
    }

    func testEmptyFilterWithoutAmbianceChangesNothing() {
        let (engine, host) = makeEngine()
        host.style = "aura"
        engine.apply(Ambiance())
        XCTAssertEqual(host.style, "aura")
    }
}

final class LivenessChallengeTests: XCTestCase {
    func testTheAskedTurnPasses() {
        var c = LivenessChallenge(gesture: .turnLeft)
        XCTAssertEqual(c.update(turn: 0.01, eyes: nil), .pending)
        XCTAssertEqual(c.update(turn: 0.15, eyes: nil), .passed)
    }

    func testTheWrongTurnFails() {
        var c = LivenessChallenge(gesture: .turnRight)
        c.update(turn: 0, eyes: nil)
        XCTAssertEqual(c.update(turn: 0.15, eyes: nil), .failed)
    }

    func testStartingAlreadyTurnedProvesNothing() {
        var c = LivenessChallenge(gesture: .turnLeft)
        XCTAssertEqual(c.update(turn: 0.2, eyes: nil), .pending)
    }

    func testBlinkNeedsOpenThenClosedEyes() {
        var c = LivenessChallenge(gesture: .blink)
        XCTAssertEqual(c.update(turn: 0, eyes: 0.05), .pending)
        XCTAssertEqual(c.update(turn: 0, eyes: 0.3), .pending)
        XCTAssertEqual(c.update(turn: 0, eyes: 0.05), .passed)
    }
}
