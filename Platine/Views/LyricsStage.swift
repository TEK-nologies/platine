import SwiftUI
import AppKit

/// Style du mode « Scène » (paroles en grand, plein écran).
enum StageStyle: String, CaseIterable, Identifiable {
    case scroll, constellations, karaoke
    var id: String { rawValue }
    var label: String {
        switch self {
        case .scroll: return String(localized: "Défilement")
        case .constellations: return String(localized: "Constellations")
        case .karaoke: return String(localized: "Karaoké géant")
        }
    }
    var symbol: String {
        switch self {
        case .scroll: return "text.alignleft"
        case .constellations: return "sparkles"
        case .karaoke: return "music.mic"
        }
    }
}

// MARK: - Fenêtre

/// Fenêtre plein écran des paroles. Échap, ⌃⌥L ou un clic sur ✕ la ferment.
/// Elle passe au-dessus du Dock mais sous l'île (qui reste utilisable).
final class LyricsStageController: NSObject, NSWindowDelegate {
    static let shared = LyricsStageController()
    private var window: NSWindow?
    var isOpen: Bool { window != nil }

    func toggle() { isOpen ? close() : open() }

    func open() {
        guard window == nil else { return }
        let screen = NSScreen.named(Prefs.shared.islandScreen)
        let w = StageWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.level = NSWindow.Level(rawValue: NSWindow.Level.dock.rawValue + 1)
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.isReleasedWhenClosed = false
        w.backgroundColor = .black
        w.hasShadow = false
        w.delegate = self
        w.contentView = NSHostingView(rootView: LyricsStageView(close: { [weak self] in self?.close() }))
        w.setFrame(screen.frame, display: true)
        w.alphaValue = 0
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.45; w.animator().alphaValue = 1 }
        window = w
        NSCursor.setHiddenUntilMouseMoves(true)
        Diagnostics.log("Scène ouverte (\(Prefs.shared.stageStyle.rawValue))")
    }

    func close() {
        guard let w = window else { return }
        window = nil
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; w.animator().alphaValue = 0 }) {
            w.orderOut(nil)
            w.contentView = nil
        }
    }

    /// Captures de contrôle.
    var windowForSnapshot: NSWindow? { window }
}

private final class StageWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    override func cancelOperation(_ sender: Any?) { LyricsStageController.shared.close() }
    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 49: MusicController.shared.playPause()                       // Espace
        case 123: MusicController.shared.previous()                       // ←
        case 124: MusicController.shared.next()                           // →
        case 1: Prefs.shared.stageStyle = Prefs.shared.stageStyle.next     // S : style suivant
        default: super.keyDown(with: event)
        }
    }
}

private extension StageStyle {
    var next: StageStyle {
        let all = Self.allCases
        return all[(all.firstIndex(of: self)! + 1) % all.count]
    }
}

// MARK: - Vue

struct LyricsStageView: View {
    var close: () -> Void = {}
    var preview = false
    @ObservedObject var music = MusicController.shared
    @ObservedObject var store = LyricsStore.shared
    @ObservedObject var prefs = Prefs.shared
    @State private var chromeVisible = true
    @State private var hideWork: DispatchWorkItem?
    @Namespace private var pill

    private var accent: Color { Color(nsColor: music.accentColor) }

    var body: some View {
        ZStack {
            StageBackground(artwork: music.artwork, palette: music.palette, playing: music.isPlaying,
                            starry: prefs.stageStyle == .constellations, offscreen: preview)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !music.isPlaying && !preview)) { _ in
                let pos = store.position
                let index = store.index(at: pos)
                Group {
                    if store.status == .synced {
                        switch prefs.stageStyle {
                        case .scroll: StageScroll(lines: store.lines, index: index, pos: pos, accent: accent)
                        case .constellations: StageSky(lines: store.lines, index: index, pos: pos, accent: accent)
                        case .karaoke: StageKaraoke(lines: store.lines, index: index, pos: pos)
                        }
                    } else {
                        Text(statusText)
                            .font(.system(size: 34, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                }
            }
            chrome.opacity(chromeVisible ? 1 : 0)
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .onContinuousHover { phase in
            if case .active = phase { showChrome() }
        }
        .onAppear { showChrome() }
    }

    private var statusText: String {
        switch store.status {
        case .loading: return String(localized: "Recherche des paroles…")
        case .instrumental: return "♪ Instrumental"
        case .plain: return String(localized: "Paroles non synchronisées pour ce morceau")
        default: return music.track == nil ? String(localized: "Rien en lecture") : String(localized: "Pas de paroles pour ce morceau")
        }
    }

    private func showChrome() {
        withAnimation(.easeOut(duration: 0.2)) { chromeVisible = true }
        hideWork?.cancel()
        let work = DispatchWorkItem { withAnimation(.easeInOut(duration: 0.8)) { chromeVisible = false } }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
    }

    /// Commandes : n'apparaissent que quand la souris bouge.
    private var chrome: some View {
        VStack {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    ForEach(StageStyle.allCases) { style in
                        Button {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { prefs.stageStyle = style }
                        } label: {
                            Label(style.label, systemImage: style.symbol)
                                .font(.system(size: 13, weight: .semibold))
                                .padding(.horizontal, 14).padding(.vertical, 8)
                                .background {
                                    if prefs.stageStyle == style {
                                        Capsule().fill(.white.opacity(0.22)).matchedGeometryEffect(id: "pill", in: pill)
                                    }
                                }
                                .contentShape(Capsule())
                        }
                        .buttonStyle(PressScaleStyle())
                        .foregroundStyle(.white.opacity(prefs.stageStyle == style ? 1 : 0.6))
                    }
                }
                .padding(4)
                .background(Capsule().fill(.white.opacity(0.08)))
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .bold))
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(.white.opacity(0.14)))
                }
                .buttonStyle(PressScaleStyle())
                .help(String(localized: "Fermer (Échap)"))
                .accessibilityLabel("Fermer")
            }
            .padding(.horizontal, 36).padding(.top, 50)
            Spacer()
            HStack(spacing: 16) {
                ArtworkView(image: music.artwork, cornerRadius: 10).frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 3) {
                    Text(music.track?.title ?? "").font(.system(size: 18, weight: .bold)).lineLimit(1)
                    Text(music.track?.artist ?? "").font(.system(size: 15)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
                }
                Spacer()
                HStack(spacing: 30) {
                    stageButton("backward.fill", 22, String(localized: "Morceau précédent")) { music.previous() }
                    stageButton(music.isPlaying ? "pause.fill" : "play.fill", 30, String(localized: "Lecture ou pause")) { music.playPause() }
                    stageButton("forward.fill", 22, String(localized: "Morceau suivant")) { music.next() }
                }
                Spacer()
                Text(String(localized: "Espace : pause · ← → : morceau · S : style · Échap : fermer"))
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
            }
            .padding(.horizontal, 40).padding(.bottom, 36)
        }
        .foregroundStyle(.white)
    }

    private func stageButton(_ symbol: String, _ size: CGFloat, _ label: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).frame(width: size * 1.6, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(label)
    }
}

// MARK: - Fond : pochette floutée qui dérive lentement (ou ciel étoilé)

private struct StageBackground: View {
    let artwork: NSImage?
    let palette: [NSColor]
    let playing: Bool
    let starry: Bool
    var offscreen = false

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if starry {
                    DeepSkyView(animated: playing, synchronous: offscreen)
                    // Une touche de la couleur de la pochette, fixe : rien à flouter à chaque image.
                    if let tint = palette.first {
                        RadialGradient(colors: [Color(nsColor: tint).opacity(0.16), .clear], center: .center,
                                       startRadius: 0, endRadius: geo.size.width * 0.55)
                            .blendMode(.screen)
                    }
                } else if let artwork {
                    TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !playing || Motion.reduced)) { ctx in
                        let t = ctx.date.timeIntervalSinceReferenceDate
                        ZStack {
                            Image(nsImage: artwork).resizable().scaledToFill()
                                .frame(width: geo.size.width * 1.3, height: geo.size.width * 1.3)
                                .rotationEffect(.degrees(t.truncatingRemainder(dividingBy: 360) * 3))
                                .offset(x: sin(t / 9) * 60, y: cos(t / 11) * 40)
                            Image(nsImage: artwork).resizable().scaledToFill()
                                .frame(width: geo.size.width * 0.9, height: geo.size.width * 0.9)
                                .rotationEffect(.degrees(-t.truncatingRemainder(dividingBy: 360) * 5))
                                .offset(x: cos(t / 7) * 120, y: sin(t / 8) * 90)
                                .blendMode(.screen).opacity(0.6)
                        }
                        .blur(radius: 90)
                        .saturation(1.4)
                        .frame(width: geo.size.width, height: geo.size.height)
                    }
                    .opacity(0.85)
                }
                // Assombrir pour la lisibilité (le ciel est déjà sombre).
                Color.black.opacity(starry ? 0 : 0.35)
            }
            .clipped()
        }
    }
}

// MARK: - Défilement (façon Musique d'Apple), clic sur une ligne pour y aller

private struct StageScroll: View {
    let lines: [LyricLine]
    let index: Int?
    let pos: Double
    let accent: Color

    var body: some View {
        GeometryReader { geo in
            let lineHeight: CGFloat = 84
            let current = index ?? -1
            VStack(alignment: .leading, spacing: 0) {
                ForEach(lines) { line in
                    let d = line.id - current
                    StageLine(line: line, pos: pos, isCurrent: d == 0, distance: d)
                        .frame(height: lineHeight, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture { MusicController.shared.seek(to: max(0, line.time - 0.05)) }
                }
            }
            .padding(.horizontal, geo.size.width * 0.12)
            .frame(width: geo.size.width, alignment: .leading)
            .offset(y: geo.size.height * 0.42 - CGFloat(max(current, 0)) * lineHeight)
            .animation(.spring(response: 0.6, dampingFraction: 0.85), value: current)
        }
        .clipped()
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0.05), .init(color: .black, location: 0.25),
                                     .init(color: .black, location: 0.7), .init(color: .clear, location: 0.86)],
                             startPoint: .top, endPoint: .bottom))
    }
}

private struct StageLine: View {
    let line: LyricLine
    let pos: Double
    let isCurrent: Bool
    let distance: Int

    var body: some View {
        Group {
            if line.text.isEmpty {
                Text("• • •")
            } else if isCurrent {
                Text(StageKaraoke.fill(line, pos: pos))
            } else {
                Text(line.text)
            }
        }
        .font(.system(size: 52, weight: .heavy, design: .rounded))
        .lineLimit(1)
        .minimumScaleFactor(0.45)
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(.white.opacity(isCurrent ? 1 : (distance < 0 ? 0.28 : 0.42)))
        .blur(radius: isCurrent ? 0 : min(4, CGFloat(abs(distance)) * 1.2))
        .scaleEffect(isCurrent ? 1 : 0.94, anchor: .leading)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: isCurrent)
    }
}

// MARK: - Karaoké géant

private struct StageKaraoke: View {
    let lines: [LyricLine]
    let index: Int?
    let pos: Double

    static func fill(_ line: LyricLine, pos: Double) -> AttributedString {
        var result = AttributedString()
        for (n, w) in line.words.enumerated() {
            var part = AttributedString(w.text + (n < line.words.count - 1 ? " " : ""))
            let p = w.end > w.start ? (pos - w.start) / (w.end - w.start) : 1
            part.foregroundColor = .white.opacity(p >= 1 ? 1 : (p <= 0 ? 0.3 : 0.3 + 0.7 * p))
            result += part
        }
        return result
    }

    var body: some View {
        let i = index ?? -1
        let pulse = Double(AudioLevelMonitor.shared.sample().beat)
        VStack(spacing: 36) {
            if lines.indices.contains(i) {
                Text(lines[i].text.isEmpty ? "♪" : Self.fill(lines[i], pos: pos))
                    .font(.system(size: 92, weight: .black, design: .rounded))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.4)
                    .scaleEffect(1 + (Motion.reduced ? 0 : pulse * 0.025))
                    .id(lines[i].id)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.92)),
                                            removal: .opacity.combined(with: .offset(y: -40))))
            }
            if lines.indices.contains(i + 1) {
                Text(lines[i + 1].text)
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.35))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .id("next-\(lines[i + 1].id)")
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 120)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: i)
    }
}

// MARK: - Constellations : tout le morceau devient une carte du ciel

/// Chaque vers est une constellation. Celle qu'on chante occupe le centre ; la suivante attend en bas ;
/// les précédentes partent au bord du ciel, où elles restent, pâles, en dérivant lentement.
struct StageSky: View {
    let lines: [LyricLine]
    let index: Int?
    let pos: Double
    let accent: Color

    /// Place d'une figure à l'écran : centre et grossissement.
    private struct Place {
        var center: CGPoint
        var scale: CGFloat

        func mixed(with other: Place, _ t: CGFloat) -> Place {
            Place(center: CGPoint(x: center.x + (other.center.x - center.x) * t,
                                  y: center.y + (other.center.y - center.y) * t),
                  scale: scale + (other.scale - scale) * t)
        }
    }

    /// Emplacements des vers passés, tout autour de la zone de lecture.
    private static let slots: [CGPoint] = [CGPoint(x: 0.13, y: 0.16), CGPoint(x: 0.87, y: 0.81),
                                           CGPoint(x: 0.63, y: 0.12), CGPoint(x: 0.12, y: 0.80),
                                           CGPoint(x: 0.87, y: 0.17), CGPoint(x: 0.38, y: 0.11)]

    var body: some View {
        Canvas { ctx, size in
            let sung = lines.filter { !$0.words.isEmpty }
            guard !sung.isEmpty else { return }
            let font = max(18, min(52, min(size.width * 0.023, size.height * 0.037)))
            let area = CGSize(width: size.width * 0.76, height: size.height * 0.46)
            let main = CGPoint(x: size.width * 0.5, y: size.height * 0.48)
            let below = CGPoint(x: size.width * 0.5, y: size.height * 0.805)
            let pulse = Motion.reduced ? 0 : CGFloat(AudioLevelMonitor.shared.sample().beat)

            // Dernier vers commencé. Pendant un intermède, sa constellation terminée reste au centre.
            let line = index.flatMap { lines.indices.contains($0) ? lines[$0] : nil }
            let last = line.flatMap { l in sung.lastIndex { $0.id <= l.id } } ?? -1
            var t: CGFloat = 1
            if last >= 0, !Motion.reduced { t = min(1, max(0, CGFloat((pos - sung[last].time) / 0.9))) }
            t = t * t * (3 - 2 * t)

            func draw(_ k: Int, at place: (ConstellationFigure) -> Place, strength: Double, words: Double) {
                let l = sung[k]
                let figure = ConstellationLayout.figure(for: l, fontSize: font, area: area)
                let box = figure.bounds
                let p = place(figure)
                var c = ctx
                c.translateBy(x: p.center.x, y: p.center.y)
                c.scaleBy(x: p.scale, y: p.scale)
                c.translateBy(x: -box.midX, y: -box.midY)
                ConstellationPainter.draw(c, figure: figure, line: l, position: k <= last ? max(pos, l.time) : l.time - 1,
                                          fontSize: font, accent: accent, strength: strength, words: words,
                                          pulse: pulse)
            }
            func middle(_ f: ConstellationFigure) -> Place { Place(center: main, scale: 1) }
            func waiting(_ f: ConstellationFigure) -> Place {
                let box = f.bounds
                return Place(center: below, scale: min(0.66, size.width * 0.56 / max(1, box.width),
                                                       size.height * 0.175 / max(1, box.height)))
            }
            func slot(_ k: Int) -> (ConstellationFigure) -> Place {
                { f in
                    let box = f.bounds
                    let s = Self.slots[k % Self.slots.count]
                    let drift = Motion.reduced ? .zero
                        : CGPoint(x: sin(pos / 13 + Double(k) * 1.7) * 14, y: cos(pos / 17 + Double(k) * 2.3) * 9)
                    return Place(center: CGPoint(x: size.width * s.x + drift.x, y: size.height * s.y + drift.y),
                                 scale: min(0.34, size.width * 0.17 / max(1, box.width),
                                            size.height * 0.13 / max(1, box.height)))
                }
            }

            // Vers passés, du plus ancien au plus récent.
            let newestPast = last - 1
            if newestPast >= 0 {
                for k in max(0, newestPast - Self.slots.count)...newestPast {
                    let age = newestPast - k
                    var strength = 0.62 - 0.065 * Double(age)
                    // Le plus ancien s'éteint pour céder sa place.
                    if age == Self.slots.count { strength *= 1 - Double(t) }
                    if age == 0 {
                        let from = slot(k)
                        draw(k, at: { middle($0).mixed(with: from($0), t) },
                             strength: 1 - (1 - strength) * Double(t), words: max(0, 1 - 2.5 * Double(t)))
                    } else {
                        draw(k, at: slot(k), strength: strength, words: 0)
                    }
                }
            }
            if last >= 0 {
                draw(last, at: { waiting($0).mixed(with: middle($0), t) },
                     strength: 0.55 + 0.45 * Double(t), words: 0.7 + 0.3 * Double(t))
            }
            if last + 1 < sung.count {
                draw(last + 1, at: waiting, strength: 0.80 * Double(t), words: 0.90 * Double(t))
            }
        }
    }
}
