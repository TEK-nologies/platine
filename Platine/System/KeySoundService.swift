import AppKit
import AVFoundation
import Combine

/// Chaque touche frappée fait le son d'un vrai clavier (sons synthétisés, aucun fichier audio),
/// et « Touche », la petite mascotte, compte vos mots par minute.
final class KeySoundService: ObservableObject {
    static let shared = KeySoundService()

    @Published private(set) var wordsPerMinute = 0

    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var nextPlayer = 0
    private var buffers: [KeySoundProfile: [AVAudioPCMBuffer]] = [:]
    private let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var keyTimes: [Date] = []
    private var cancellables = Set<AnyCancellable>()
    private var idleWork: DispatchWorkItem?
    private var monitorsHaveAccessibility = false

    var mascotFace: String {
        switch wordsPerMinute {
        case 0: return "😴"
        case 1..<25: return "🙂"
        case 25..<50: return "😃"
        case 50..<80: return "😮"
        default: return "🔥"
        }
    }

    func start() {
        for _ in 0..<8 {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: format)
            players.append(p)
        }
        for profile in KeySoundProfile.allCases where profile != .off {
            buffers[profile] = (0..<4).compactMap { makeBuffer(profile, variant: $0) }
        }

        Prefs.shared.$keySoundProfile
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.installMonitors() }
            .store(in: &cancellables)

        let timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 0.3
    }

    private func tick() {
        updateWPM()
        // Une surveillance globale installée avant l'autorisation Accessibilité ne reçoit rien :
        // on la réinstalle dès que l'autorisation arrive, sans redémarrer l'app.
        if AXIsProcessTrusted() != monitorsHaveAccessibility { installMonitors() }
    }

    private func installMonitors() {
        if AXIsProcessTrusted() != monitorsHaveAccessibility, let m = globalMonitor {
            NSEvent.removeMonitor(m)
            globalMonitor = nil
        }
        monitorsHaveAccessibility = AXIsProcessTrusted()
        if globalMonitor == nil {
            // La surveillance globale du clavier nécessite l'autorisation Accessibilité.
            globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in self?.keyPressed(e) }
        }
        if localMonitor == nil {
            localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                self?.keyPressed(e)
                return e
            }
        }
    }

    private func keyPressed(_ event: NSEvent) {
        if !event.isARepeat {
            keyTimes.append(Date())
        }
        play()
    }

    func play() {
        let profile = Prefs.shared.keySoundProfile
        guard profile != .off, let variants = buffers[profile], let buffer = variants.randomElement() else { return }
        if !engine.isRunning { try? engine.start() }
        guard engine.isRunning else { return }
        // Le moteur audio s'arrête après 3 s sans frappe (il consomme sinon un peu de processeur en continu).
        idleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.engine.pause() }
        idleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
        engine.mainMixerNode.outputVolume = Float(Prefs.shared.keySoundVolume)
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.stop()
        player.scheduleBuffer(buffer, at: nil)
        player.play()
    }

    private func updateWPM() {
        guard !keyTimes.isEmpty || wordsPerMinute != 0 else { return }
        let cutoff = Date().addingTimeInterval(-60)
        keyTimes.removeAll { $0 < cutoff }
        let wpm = keyTimes.count / 5
        if wpm != wordsPerMinute { wordsPerMinute = wpm }
    }

    // MARK: - Synthèse

    private func makeBuffer(_ profile: KeySoundProfile, variant: Int) -> AVAudioPCMBuffer? {
        let sr = format.sampleRate
        let duration: Double
        switch profile {
        case .typewriter: duration = 0.09
        case .bubble: duration = 0.07
        default: duration = 0.05
        }
        let frames = AVAudioFrameCount(sr * duration)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
              let data = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = frames

        var rng = SeededRandom(seed: UInt64(variant + 1) &* 2654435761 &+ UInt64(profile.rawValue.count))
        let pitch = 0.9 + 0.2 * rng.next()
        var lowpass: Float = 0
        for i in 0..<Int(frames) {
            let t = Double(i) / sr
            let noise = Float(rng.next() * 2 - 1)
            var s: Float = 0
            switch profile {
            case .office:
                // Clic feutré : bruit filtré + petit choc grave.
                lowpass += (noise - lowpass) * 0.25
                s = lowpass * Float(exp(-t * 90)) * 0.9
                s += Float(sin(2 * .pi * 180 * pitch * t) * exp(-t * 60)) * 0.5
            case .retro:
                // Mécanique « clicky » : deux transitoires, l'appui puis le retour.
                let click1 = noise * Float(exp(-t * 400))
                let t2 = max(0, t - 0.018)
                let click2 = t > 0.018 ? noise * Float(exp(-t2 * 500)) * 0.7 : 0
                s = (click1 + click2) + Float(sin(2 * .pi * 2400 * pitch * t) * exp(-t * 250)) * 0.3
            case .typewriter:
                // Frappe sèche + résonance métallique.
                s = noise * Float(exp(-t * 300)) * 1.1
                s += Float(sin(2 * .pi * 1900 * pitch * t) * exp(-t * 35)) * 0.18
                s += Float(sin(2 * .pi * 95 * t) * exp(-t * 50)) * 0.5
            case .bubble:
                // Petite bulle : sinus dont la fréquence monte.
                let f = 500 * pitch + 2500 * t
                s = Float(sin(2 * .pi * f * t) * exp(-t * 55)) * 0.7
            case .off:
                s = 0
            }
            data[i] = max(-1, min(1, s))
        }
        return buffer
    }
}
