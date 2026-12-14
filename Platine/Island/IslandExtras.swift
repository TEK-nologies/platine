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

/// Onglet Minuteur, façon Apple : gros chiffres orange, bouton pause orange et bouton annuler gris ;
/// au repos, des durées rondes à toucher.
struct TimerTab: View {
    @ObservedObject var store = TimerStore.shared
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        if store.isActive {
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
                roundButton(store.isRunning ? "pause.fill" : "play.fill", fg: .orange, bg: Color.orange.opacity(0.25)) {
                    store.isRunning ? store.pause() : store.resume()
                }
                roundButton("xmark", fg: .white, bg: .white.opacity(0.18)) { store.cancel() }
            }
            .frame(maxHeight: .infinity)
        } else {
            HStack(spacing: 10) {
                ForEach([1, 5, 10, 25, 45], id: \.self) { m in
                    Button { store.start(minutes: Double(m)) } label: {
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
                }
                Spacer(minLength: 0)
                // Minuteur de sommeil : la musique s'arrête à la fin du compte à rebours.
                Button { prefs.timerStopsMusic.toggle() } label: {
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
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func roundButton(_ symbol: String, fg: Color, bg: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(fg)
                .frame(width: 46, height: 46)
                .background(Circle().fill(bg))
                .contentShape(Circle())
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PressScaleStyle())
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
