import AppKit
import SwiftUI
import Combine
import CoreAudio
import AudioToolbox
import IOKit.ps
import UniformTypeIdentifiers

// MARK: - Étagère (fichiers mis de côté, AirDrop)

final class ShelfStore: ObservableObject {
    static let shared = ShelfStore()
    @Published private(set) var files: [URL] = []

    func add(_ urls: [URL]) {
        for url in urls where !files.contains(url) { files.append(url) }
        if files.count > 12 { files.removeFirst(files.count - 12) }
    }

    func remove(_ url: URL) { files.removeAll { $0 == url } }
    func clear() { files = [] }

    func airDrop(_ urls: [URL]) {
        NSSharingService(named: .sendViaAirDrop)?.perform(withItems: urls)
    }
}

struct ShelfTab: View {
    @ObservedObject var shelf = ShelfStore.shared

    var body: some View {
        if shelf.files.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "tray.and.arrow.down").font(.system(size: 22)).foregroundStyle(.white.opacity(0.5))
                Text(String(localized: "Glissez des fichiers sur l'île pour les garder sous la main"))
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(shelf.files, id: \.self) { url in
                            VStack(spacing: 4) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                    .resizable().frame(width: 38, height: 38)
                                Text(url.lastPathComponent).font(.system(size: 9)).lineLimit(1).frame(width: 62)
                            }
                            .foregroundStyle(.white)
                            .onDrag { NSItemProvider(object: url as NSURL) }   // ressortir le fichier en le glissant
                            .contextMenu {
                                Button("Ouvrir") { NSWorkspace.shared.open(url) }
                                Button(String(localized: "Afficher dans le Finder")) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                                Button("AirDrop") { shelf.airDrop([url]) }
                                Button(String(localized: "Retirer de l'étagère")) { shelf.remove(url) }
                            }
                        }
                    }
                }
                HStack {
                    Button { shelf.airDrop(shelf.files) } label: { Label("AirDrop", systemImage: "airplayaudio") }
                    Spacer()
                    Button("Vider") { shelf.clear() }
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
            }
        }
    }
}

// MARK: - Minuteur

/// Minuteur : une seule minuterie programmée pour l'heure de fin (rien ne tourne entre-temps ;
/// l'affichage des secondes est fait par Text(timerInterval:), géré par le système).
final class TimerStore: ObservableObject {
    static let shared = TimerStore()
    @Published private(set) var endDate: Date?                    // en cours
    @Published private(set) var pausedRemaining: TimeInterval?    // en pause
    @Published private(set) var total: TimeInterval = 0
    private var finishTimer: Timer?

    var isActive: Bool { endDate != nil || pausedRemaining != nil }
    var isRunning: Bool { endDate != nil }

    func remaining(at now: Date = Date()) -> TimeInterval {
        if let p = pausedRemaining { return p }
        return max(0, (endDate ?? now).timeIntervalSince(now))
    }

    func fraction(at now: Date = Date()) -> Double { total > 0 ? remaining(at: now) / total : 0 }

    func start(minutes: Double) {
        total = minutes * 60
        pausedRemaining = nil
        schedule(end: Date().addingTimeInterval(total))
    }

    func pause() {
        guard let end = endDate else { return }
        finishTimer?.invalidate()
        pausedRemaining = max(0, end.timeIntervalSinceNow)
        endDate = nil
    }

    func resume() {
        guard let p = pausedRemaining else { return }
        pausedRemaining = nil
        schedule(end: Date().addingTimeInterval(p))
    }

    func cancel() {
        finishTimer?.invalidate()
        finishTimer = nil
        endDate = nil
        pausedRemaining = nil
    }

    private func schedule(end: Date) {
        finishTimer?.invalidate()
        endDate = end
        let t = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in self?.finish() }
        RunLoop.main.add(t, forMode: .common)
        finishTimer = t
    }

    private func finish() {
        cancel()
        // Minuteur de sommeil : on coupe la musique doucement plutôt que de sonner par-dessus.
        if Prefs.shared.timerStopsMusic && MusicController.shared.isPlaying {
            MusicController.shared.playPause()
        } else {
            NSSound(named: "Glass")?.play()
        }
        IslandController.shared.showPeek(.timerDone, duration: 4)
    }
}

/// Chronomètre : un instant de départ et un temps cumulé, rien ne tourne entre deux affichages.
final class StopwatchStore: ObservableObject {
    static let shared = StopwatchStore()
    @Published private(set) var startedAt: Date?          // en marche
    @Published private(set) var accumulated: TimeInterval = 0
    @Published private(set) var laps: [TimeInterval] = []   // temps cumulés à chaque tour

    var isRunning: Bool { startedAt != nil }
    var isActive: Bool { isRunning || accumulated > 0 }

    func elapsed(at now: Date = Date()) -> TimeInterval { accumulated + (startedAt.map { now.timeIntervalSince($0) } ?? 0) }

    func toggle() {
        if let s = startedAt { accumulated += Date().timeIntervalSince(s); startedAt = nil } else { startedAt = Date() }
    }
    func lap() { guard isRunning else { return }; laps.append(elapsed()) }
    func reset() { startedAt = nil; accumulated = 0; laps = [] }

    /// Durée du dernier tour (ou du temps écoulé s'il n'y en a pas encore).
    func lastLap(at now: Date = Date()) -> (number: Int, duration: TimeInterval) {
        let total = elapsed(at: now), previous = laps.last ?? 0
        return (laps.count + 1, total - previous)
    }

    static func format(_ t: TimeInterval) -> String {
        let cs = Int((t * 100).rounded(.down)), m = cs / 6000, s = (cs / 100) % 60
        return String(format: "%02d:%02d,%02d", m, s, cs % 100)
    }
}

/// Compte à rebours qui se met à jour tout seul (aucun redessin de l'île chaque seconde).
struct TimerCountdown: View {
    @ObservedObject var store = TimerStore.shared
    var font: Font

    var body: some View {
        Group {
            if let end = store.endDate, end > Date() {
                Text(timerInterval: Date()...end, countsDown: true, showsHours: false)
            } else {
                Text(formatTime(store.remaining()))
            }
        }
        .font(font.monospacedDigit())
        .contentTransition(.numericText(countsDown: true))
        .multilineTextAlignment(.trailing)
    }
}

/// Bulle détachée du minuteur (deuxième activité), comme sur l'iPhone : anneau orange qui se vide.
struct TimerBubble: View {
    @ObservedObject var store = TimerStore.shared
    var diameter: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Color.black)
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Circle()
                    .trim(from: 0, to: store.fraction(at: ctx.date))
                    .stroke(Color.orange, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(5)
                    .animation(.linear(duration: 1), value: store.fraction(at: ctx.date))
            }
            Image(systemName: store.isRunning ? "timer" : "pause.fill")
                .font(.system(size: diameter * 0.3, weight: .semibold))
                .foregroundStyle(.orange)
        }
        .frame(width: diameter, height: diameter)
    }
}

/// Onglet Minuteur et Chrono, façon Apple : gros chiffres orange, boutons ronds ; au repos, des durées rondes à toucher.
struct TimerTab: View {
    @ObservedObject var store = TimerStore.shared
    @ObservedObject var watch = StopwatchStore.shared
    @ObservedObject var prefs = Prefs.shared
    @AppStorage("timerTabMode") private var chrono = false

    var body: some View {
        // Un minuteur en cours reste affiché même si le chrono était choisi, et inversement.
        let showChrono = store.isActive ? false : (chrono || watch.isActive)
        Group {
            if showChrono { chronoBody } else if store.isActive { runningBody } else { idleBody }
        }
        .frame(maxHeight: .infinity)
        .animation(Motion.reduced ? .easeOut(duration: 0.2) : IslandController.morph, value: showChrono)
    }

    // MARK: Minuteur

    private var runningBody: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(store.isRunning ? (prefs.timerStopsMusic ? String(localized: "Arrêt de la musique dans") : "Minuteur") : String(localized: "En pause"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.orange.opacity(0.85))
                TimerCountdown(font: .system(size: 40, weight: .regular))
                    .foregroundStyle(.orange)
                    .fixedSize()
            }
            Spacer(minLength: 0)
            roundButton(store.isRunning ? "pause.fill" : "play.fill", fg: .orange, bg: Color.orange.opacity(0.25),
                        label: store.isRunning ? String(localized: "Mettre en pause") : String(localized: "Reprendre")) {
                store.isRunning ? store.pause() : store.resume()
            }
            roundButton("xmark", fg: .white, bg: .white.opacity(0.18), label: String(localized: "Annuler le minuteur")) { store.cancel() }
        }
    }

    private var idleBody: some View {
        HStack(spacing: 10) {
            ForEach([1, 5, 10, 25], id: \.self) { m in
                Button { Haptics.tap(); store.start(minutes: Double(m)) } label: {
                    VStack(spacing: -1) {
                        Text("\(m)").font(.system(size: 16, weight: .semibold))
                        Text("min").font(.system(size: 8, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                    }
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(.white.opacity(0.13)))
                    .contentShape(Circle())
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel(String(localized: "Minuteur de \(m) minutes"))
            }
            Spacer(minLength: 0)
            // Minuteur de sommeil : la musique s'arrête à la fin du compte à rebours.
            Button { Haptics.tap(); prefs.timerStopsMusic.toggle() } label: {
                Image(systemName: prefs.timerStopsMusic ? "moon.zzz.fill" : "moon.zzz")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(prefs.timerStopsMusic ? .black : .orange)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(prefs.timerStopsMusic ? Color.orange : Color.orange.opacity(0.22)))
                    .contentShape(Circle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(PressScaleStyle())
            .help(prefs.timerStopsMusic ? String(localized: "La musique s'arrêtera à la fin du minuteur") : String(localized: "Arrêter la musique à la fin du minuteur"))
            .accessibilityLabel(String(localized: "Arrêter la musique à la fin du minuteur"))
            .accessibilityValue(prefs.timerStopsMusic ? String(localized: "activé") : String(localized: "désactivé"))
            roundButton("stopwatch", fg: .white, bg: .white.opacity(0.13), label: String(localized: "Passer au chronomètre")) { chrono = true }
        }
    }

    // MARK: Chrono

    private var chronoBody: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !watch.isRunning)) { ctx in
                    VStack(alignment: .leading, spacing: 0) {
                    Text(watch.laps.isEmpty && !watch.isActive ? String(localized: "Chronomètre") : "Tour \(watch.lastLap(at: ctx.date).number) · \(StopwatchStore.format(watch.lastLap(at: ctx.date).duration))")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.55))
                    Text(StopwatchStore.format(watch.elapsed(at: ctx.date)))
                        .font(.system(size: 40, weight: .regular).monospacedDigit())
                        .foregroundStyle(.white)
                        .fixedSize()
                    }
                }
            }
            Spacer(minLength: 0)
            if watch.isRunning {
                roundButton("flag", fg: .white, bg: .white.opacity(0.18), label: String(localized: "Tour")) { watch.lap() }
            } else if watch.isActive {
                roundButton("arrow.counterclockwise", fg: .white, bg: .white.opacity(0.18), label: String(localized: "Remettre à zéro")) { watch.reset() }
            } else {
                roundButton("timer", fg: .white, bg: .white.opacity(0.13), label: String(localized: "Passer au minuteur")) { chrono = false }
            }
            roundButton(watch.isRunning ? "pause.fill" : "play.fill", fg: watch.isRunning ? .orange : .black,
                        bg: watch.isRunning ? Color.orange.opacity(0.25) : .orange,
                        label: watch.isRunning ? String(localized: "Arrêter le chronomètre") : String(localized: "Démarrer le chronomètre")) { watch.toggle() }
        }
    }

    private func roundButton(_ symbol: String, fg: Color, bg: Color, label: String, action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(fg)
                .frame(width: 46, height: 46)
                .background(Circle().fill(bg))
                .contentShape(Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(label)
    }
}

// MARK: - Événements système : volume, alimentation

/// Écoute le volume de la sortie audio et le branchement du chargeur pour animer l'île.
final class SystemEvents {
    static let shared = SystemEvents()
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var listenedDevice = AudioObjectID(kAudioObjectUnknown)
    private var powerSource: CFRunLoopSource?
    private var wasOnAC: Bool?
    private var lastVolume: Float?

    func start() {
        attachVolumeListener()
        // Changement de sortie audio : on suit le nouveau périphérique.
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &addr, .main) { [weak self] _, _ in
            self?.attachVolumeListener()
        }

        let context = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        if let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<SystemEvents>.fromOpaque(ctx).takeUnretainedValue().powerChanged()
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            powerSource = source
        }
        wasOnAC = Self.powerState()?.onAC
    }

    private var volumeAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain)

    private func attachVolumeListener() {
        if let listener = volumeListener, listenedDevice != kAudioObjectUnknown {
            AudioObjectRemovePropertyListenerBlock(listenedDevice, &volumeAddress, .main, listener)
        }
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr else { return }
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.volumeChanged() }
        if AudioObjectAddPropertyListenerBlock(device, &volumeAddress, .main, listener) == noErr {
            listenedDevice = device
            volumeListener = listener
            lastVolume = SystemControls.volume
        }
    }

    private func volumeChanged() {
        guard Prefs.shared.islandSystemHUD, let v = SystemControls.volume, v != lastVolume else { return }
        lastVolume = v
        IslandController.shared.showPeek(.volume(v), duration: 1.6)
    }

    private func powerChanged() {
        guard let state = Self.powerState() else { return }
        defer { wasOnAC = state.onAC }
        if state.onAC, wasOnAC == false, Prefs.shared.islandSystemHUD {
            IslandController.shared.showPeek(.charging(state.percent), duration: 3)
        }
    }

    private static func powerState() -> (onAC: Bool, percent: Int)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef],
              let first = list.first,
              let desc = IOPSGetPowerSourceDescription(info, first)?.takeUnretainedValue() as? [String: Any]
        else { return nil }   // pas de batterie (Mac de bureau)
        let onAC = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
        let current = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
        let max = desc[kIOPSMaxCapacityKey] as? Int ?? 100
        return (onAC, max > 0 ? current * 100 / max : current)
    }
}
