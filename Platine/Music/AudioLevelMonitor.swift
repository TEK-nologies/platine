import Foundation
import CoreAudio
import AudioToolbox
import Combine
import os

/// Mesure le niveau sonore du Mac via un « process tap » Core Audio (macOS 14.2+), pour animer
/// le visualiseur, le Beat Glow et les fonds au rythme réel de la musique.
///
/// - Une seule autorisation : « Audio du système » (pas d'enregistrement de l'écran).
/// - Le tap ne tourne que lorsqu'un morceau est en cours ; il s'arrête 20 s après la pause.
/// - Sans autorisation (ou sans son), un rythme simulé prend le relais.
final class AudioLevelMonitor: ObservableObject {
    static let shared = AudioLevelMonitor()

    @Published private(set) var isCapturing = false
    @Published private(set) var captureError: String?

    private struct Analysis {
        var smoothed: Float = 0
        var peak: Float = 0.05
        var average: Float = 0
        var beat: Float = 0
        var lastBeat: Double = 0
        var lastSound: Double = 0      // dernier instant où du son a été entendu
        var lastUpdate: Double = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: Analysis())
    private let ioQueue = DispatchQueue(label: "platine.audio.io", qos: .userInteractive)
    /// Création / destruction du tap : jamais sur le fil principal. La première fois, macOS attend
    /// la réponse à la demande d'autorisation audio, ce qui figerait toute l'app.
    private let controlQueue = DispatchQueue(label: "platine.audio.control", qos: .utility)
    private var wantsCapture = false   // fil principal uniquement

    // Les trois identifiants ci-dessous ne sont touchés que sur `controlQueue`.
    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private var stopWork: DispatchWorkItem?
    private var outputListener: AudioObjectPropertyListenerBlock?
    private var cancellables = Set<AnyCancellable>()

    func start() {
        MusicController.shared.$track
            .combineLatest(MusicController.shared.$isPlaying, Prefs.shared.$useAudioCapture)
            .receive(on: RunLoop.main)
            .sink { [weak self] track, playing, enabled in self?.update(track: track, playing: playing, enabled: enabled) }
            .store(in: &cancellables)

        // Si la sortie audio change (AirPods, écran…), on recrée le tap sur la nouvelle sortie.
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self, self.wantsCapture else { return }
                self.stopCapture()
                self.startCapture()
            }
        }
        outputListener = listener
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main, listener)
    }

    private func update(track: Track?, playing: Bool, enabled: Bool) {
        Diagnostics.log("Écoute : morceau=\(track != nil) lecture=\(playing) activée=\(enabled) capture=\(isCapturing)", key: "capture-update")
        guard enabled else { stopCapture(); return }
        let hasTrack = track != nil
        // Pour une vidéo du navigateur, c'est le son qui indique si elle joue : on garde l'écoute active.
        if playing || track?.source == .browser {
            stopWork?.cancel()
            if !wantsCapture { startCapture() }
        } else if wantsCapture {
            stopWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.stopCapture() }
            stopWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (hasTrack ? 20 : 2), execute: work)
        }
    }

    // MARK: - Tap Core Audio

    func startCapture() {
        guard !wantsCapture else { return }
        wantsCapture = true
        // Si macOS ne répond pas (demande d'autorisation sans réponse, service des autorisations bloqué),
        // on le dit au lieu d'attendre en silence ; le rythme simulé prend le relais en attendant.
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.wantsCapture, !self.isCapturing else { return }
            self.captureError = "macOS n'a pas encore autorisé l'écoute du son. Acceptez la demande « Enregistrement audio » si elle est affichée ; sinon redémarrer le Mac débloque souvent les autorisations."
            Diagnostics.log("Capture audio : en attente de l'autorisation de macOS", key: "capture")
        }
        controlQueue.async { [weak self] in
            guard let self else { return }
            do {
                try self.createTap()
                Diagnostics.log("Capture audio active (Core Audio tap)", key: "capture")
                DispatchQueue.main.async {
                    // Un arrêt a pu être demandé pendant la création : ne pas afficher « actif » à tort.
                    guard self.wantsCapture else { return }
                    self.isCapturing = true
                    self.captureError = nil
                }
            } catch {
                self.destroyTap()
                Diagnostics.log("Capture audio impossible : \(error)", key: "capture")
                DispatchQueue.main.async {
                    self.wantsCapture = false
                    self.captureError = "Capture audio impossible (\(error.localizedDescription)). Vérifiez Réglages Système › Confidentialité et sécurité › Enregistrement audio."
                }
            }
        }
    }

    func stopCapture() {
        stopWork?.cancel()
        guard wantsCapture else { return }
        wantsCapture = false
        isCapturing = false
        controlQueue.async { [weak self] in
            self?.destroyTap()
            Diagnostics.log("Capture audio arrêtée", key: "capture")
        }
    }

    private struct CAError: LocalizedError {
        let step: String
        let status: OSStatus
        var errorDescription: String? { "\(step) : \(status)" }
    }

    private func check(_ status: OSStatus, _ step: String) throws {
        if status != noErr { throw CAError(step: step, status: status) }
    }

    private func createTap() throws {
        // Exclure le son de Platine lui-même (sons du clavier).
        var excluded: [AudioObjectID] = []
        if let me = Self.ownProcessObject() { excluded.append(me) }

        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: excluded)
        description.uuid = UUID()
        description.isPrivate = true
        try check(AudioHardwareCreateProcessTap(description, &tapID), "Création du tap")

        guard let outputUID = Self.defaultOutputUID() else { throw CAError(step: "Sortie audio introuvable", status: -1) }
        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Platine",
            kAudioAggregateDeviceUIDKey: "local.platine.tap.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[
                kAudioSubTapDriftCompensationKey: true,
                kAudioSubTapUIDKey: description.uuid.uuidString,
            ]],
        ]
        try check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &aggregateID), "Création du périphérique")

        try check(AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateID, ioQueue) { [weak self] _, input, _, _, _ in
            self?.process(input)
        }, "Création du flux")
        try check(AudioDeviceStart(aggregateID, ioProcID), "Démarrage")
    }

    private func destroyTap() {
        if aggregateID != kAudioObjectUnknown {
            if let ioProcID {
                AudioDeviceStop(aggregateID, ioProcID)
                AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tapID) }
        ioProcID = nil
        aggregateID = kAudioObjectUnknown
        tapID = kAudioObjectUnknown
    }

    /// Appelé sur la file audio à chaque tampon (~10 ms). Toute l'analyse se fait ici, une seule fois.
    private func process(_ input: UnsafePointer<AudioBufferList>) {
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        var sum: Float = 0
        var count = 0
        for buffer in buffers {
            guard let data = buffer.mData else { continue }
            let n = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
            let samples = data.assumingMemoryBound(to: Float.self)
            var i = 0
            while i < n { sum += samples[i] * samples[i]; i += 2 }
            count += (n + 1) / 2
        }
        let rms = count > 0 ? sqrt(sum / Float(count)) : 0
        let now = ProcessInfo.processInfo.systemUptime

        state.withLock { s in
            let dt = Float(s.lastUpdate > 0 ? min(now - s.lastUpdate, 0.1) : 0.01)
            s.lastUpdate = now
            if rms > 0.002 { s.lastSound = now }
            s.peak = max(rms, s.peak * (1 - 0.4 * dt), 0.02)
            let normalized = min(rms / s.peak, 1)
            s.smoothed += (normalized - s.smoothed) * (normalized > s.smoothed ? 0.6 : 0.15)
            s.average += (normalized - s.average) * min(1, 4 * dt)
            if normalized > s.average * 1.35 && normalized > 0.35 && now - s.lastBeat > 0.22 {
                s.beat = 1
                s.lastBeat = now
            } else {
                s.beat *= exp(-9 * dt)
            }
        }
    }

    // MARK: - Lecture par les vues (aucun calcul lourd ici)

    /// Vrai si du son est sorti du Mac dans les 3 dernières secondes (sert à savoir si une vidéo joue).
    var hasRecentSound: Bool {
        guard isCapturing else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        return state.withLock { now - $0.lastSound < 3 }
    }

    /// Niveau (0…1) et impulsion de battement (0…1).
    func sample() -> (level: Float, beat: Float) {
        guard MusicController.shared.isPlaying else { return (0, 0) }
        let now = ProcessInfo.processInfo.systemUptime
        if isCapturing {
            let s = state.withLock { $0 }
            // Le tap renvoie du silence si l'autorisation n'est pas donnée : on garde un rythme simulé.
            if now - s.lastSound < 4 { return (s.smoothed, s.beat) }
        }
        let phase = now.truncatingRemainder(dividingBy: 0.5) / 0.5
        let beat = Float(exp(-phase * 6))
        let level = Float(0.45 + 0.2 * sin(now * 2.1) + 0.15 * sin(now * 5.3)) + beat * 0.2
        return (min(max(level, 0), 1), beat)
    }

    // MARK: - Utilitaires Core Audio

    private static func ownProcessObject() -> AudioObjectID? {
        var pid = getpid()
        var object = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr,
                                                UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object)
        return status == noErr && object != kAudioObjectUnknown ? object : nil
    }

    private static func defaultOutputUID() -> String? {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr else { return nil }

        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        addr.mSelector = kAudioDevicePropertyDeviceUID
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &uid) == noErr, let uid else { return nil }
        return uid.takeRetainedValue() as String
    }
}
