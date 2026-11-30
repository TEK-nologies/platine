import AppKit

/// Petits sons d'interface, synthétisés au lancement (aucun fichier son, rien de copié).
/// Volume volontairement bas : on doit les sentir plus que les entendre. Désactivables dans Réglages › Général.
enum UISound {
    enum Effect: CaseIterable {
        /// Clic de bouton : un « tic » très court, comme un interrupteur physique.
        case click
        /// L'île s'ouvre : petit souffle aigu qui monte.
        case open
        /// L'île se ferme : le même, qui descend.
        case close
        /// Le diamant se pose sur le disque : un « toc » sourd puis quelques craquements.
        case needleDrop
        /// Action réussie (autorisation accordée, visage reconnu).
        case success
    }

    private static let sampleRate = 44_100.0
    private static var cache: [Effect: NSSound] = [:]
    private static var lastPlay: [Effect: Date] = [:]

    static func play(_ effect: Effect) {
        guard Prefs.shared.uiSoundsEnabled, !AppDelegate.isRunningTests else { return }
        // Pas de mitraillage si l'événement se répète (survol rapide de l'île, clics en rafale).
        if let last = lastPlay[effect], Date().timeIntervalSince(last) < 0.12 { return }
        lastPlay[effect] = Date()
        let sound = cache[effect] ?? make(effect)
        cache[effect] = sound
        sound?.stop()
        sound?.play()
    }

    private static func make(_ effect: Effect) -> NSSound? {
        let samples: [Float]
        switch effect {
        case .click: samples = click()
        case .open: samples = sweep(from: 620, to: 1180, duration: 0.09, gain: 0.05)
        case .close: samples = sweep(from: 1050, to: 560, duration: 0.08, gain: 0.04)
        case .needleDrop: samples = needleDrop()
        case .success: samples = chime()
        }
        guard let sound = NSSound(data: wav(samples)) else { return nil }
        return sound
    }

    // MARK: - Synthèse

    private static func click() -> [Float] {
        let n = Int(sampleRate * 0.012)
        var rng = SeededRandom(seed: 7)
        return (0..<n).map { i in
            let t = Double(i) / sampleRate
            let env: Double = exp(-t * 900)
            let sine: Double = sin(2 * Double.pi * 2400 * t) * 0.6
            let noise: Double = (rng.next() * 2 - 1) * 0.4
            return Float((sine + noise) * env * 0.09)
        }
    }

    private static func sweep(from f0: Double, to f1: Double, duration: Double, gain: Double) -> [Float] {
        let n = Int(sampleRate * duration)
        var phase = 0.0
        return (0..<n).map { i in
            let x = Double(i) / Double(n)
            let f = f0 + (f1 - f0) * x * x * (3 - 2 * x)
            phase += 2 * .pi * f / sampleRate
            // Attaque douce, chute douce : pas de clic au début ni à la fin.
            let env = sin(.pi * x) * sin(.pi * x)
            return Float(sin(phase) * env * gain)
        }
    }

    private static func needleDrop() -> [Float] {
        let n = Int(sampleRate * 0.75)
        var out = [Float](repeating: 0, count: n)
        // Toc sourd du bras qui se pose.
        for i in 0..<Int(sampleRate * 0.09) {
            let t = Double(i) / sampleRate
            out[i] += Float(sin(2 * .pi * 70 * t) * exp(-t * 45) * 0.22)
        }
        // Souffle du sillon et craquements, qui s'estompent.
        var rng = SeededRandom(seed: 33)
        var lp = 0.0
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let white = rng.next() * 2 - 1
            lp += (white - lp) * 0.08
            out[i] += Float(lp * 0.035 * exp(-t * 3.5))
            if rng.next() < 0.0009 {
                let amp = (0.08 + rng.next() * 0.12) * exp(-t * 2.5)
                for k in 0..<min(40, n - i) { out[i + k] += Float(amp * exp(-Double(k) / 6) * (k % 2 == 0 ? 1 : -1)) }
            }
        }
        return out
    }

    private static func chime() -> [Float] {
        let n = Int(sampleRate * 0.35)
        return (0..<n).map { i in
            let t = Double(i) / sampleRate
            let a = sin(2 * .pi * 1046.5 * t) * exp(-t * 9)
            let b = t > 0.07 ? sin(2 * .pi * 1568 * (t - 0.07)) * exp(-(t - 0.07) * 8) : 0
            return Float((a + b) * 0.07)
        }
    }

    /// Fichier WAV 16 bits mono en mémoire.
    private static func wav(_ samples: [Float]) -> Data {
        var d = Data()
        func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
        let rate = UInt32(sampleRate)
        d.append("RIFF".data(using: .ascii)!); u32(UInt32(36 + samples.count * 2))
        d.append("WAVEfmt ".data(using: .ascii)!); u32(16); u16(1); u16(1); u32(rate); u32(rate * 2); u16(2); u16(16)
        d.append("data".data(using: .ascii)!); u32(UInt32(samples.count * 2))
        for s in samples {
            var v = Int16(max(-1, min(1, s)) * 32_767).littleEndian
            d.append(Data(bytes: &v, count: 2))
        }
        return d
    }
}
