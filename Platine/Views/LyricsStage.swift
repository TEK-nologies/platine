import SwiftUI
import AppKit

/// Style du mode « Scène » (paroles en grand, plein écran).
enum StageStyle: String, CaseIterable, Identifiable {
    case scroll, constellations, karaoke
    var id: String { rawValue }
    var label: String {
        switch self {
        case .scroll: return "Défilement"
        case .constellations: return "Constellations"
        case .karaoke: return "Karaoké géant"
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
                            starry: prefs.stageStyle == .constellations)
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
        case .loading: return "Recherche des paroles…"
        case .instrumental: return "♪ Instrumental"
        case .plain: return "Paroles non synchronisées pour ce morceau"
        default: return music.track == nil ? "Rien en lecture" : "Pas de paroles pour ce morceau"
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
                .help("Fermer (Échap)")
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
                    stageButton("backward.fill", 22) { music.previous() }
                    stageButton(music.isPlaying ? "pause.fill" : "play.fill", 30) { music.playPause() }
                    stageButton("forward.fill", 22) { music.next() }
                }
                Spacer()
                Text("Espace : pause · ← → : morceau · S : style · Échap : fermer")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.4))
            }
            .padding(.horizontal, 40).padding(.bottom, 36)
        }
        .foregroundStyle(.white)
    }

    private func stageButton(_ symbol: String, _ size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size)).frame(width: size * 1.6, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
    }
}

// MARK: - Fond : pochette floutée qui dérive lentement (ou ciel étoilé)

private struct StageBackground: View {
    let artwork: NSImage?
    let palette: [NSColor]
    let playing: Bool
    let starry: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                if let artwork {
                    TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !playing)) { ctx in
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
                    .opacity(starry ? 0.35 : 0.85)
                }
                // Assombrir pour la lisibilité, plus fort en mode ciel.
                Color.black.opacity(starry ? 0.55 : 0.35)
                if starry { StarField().opacity(0.9) }
            }
            .clipped()
        }
    }
}

private struct StarField: View {
    var body: some View {
        Canvas { ctx, size in
            var r = SeededRandom(seed: 2024)
            for _ in 0..<260 {
                let p = CGPoint(x: r.next() * size.width, y: r.next() * size.height)
                let s = 0.4 + r.next() * 1.4
                ctx.fill(Path(ellipseIn: CGRect(x: p.x, y: p.y, width: s, height: s)),
                         with: .color(.white.opacity(0.15 + r.next() * 0.5)))
            }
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
                    .scaleEffect(1 + pulse * 0.025)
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

/// Chaque ligne est une constellation ; ses étoiles (les mots) s'allument quand ils sont chantés
/// et restent allumées. La caméra glisse en continu d'une constellation à la suivante.
private struct StageSky: View {
    let lines: [LyricLine]
    let index: Int?
    let pos: Double
    let accent: Color

    private struct Star { let point: CGPoint; let word: LyricWord }

    /// Position (dans le « ciel ») de chaque mot. Stable pour une ligne donnée.
    /// Les mots sont posés de gauche à droite selon leur longueur (les étiquettes ne se chevauchent pas),
    /// sur une ou plusieurs rangées si la ligne est longue, avec un peu de hasard en hauteur.
    private static func stars(for line: LyricLine, column: Int, spacing: CGFloat, height: CGFloat) -> [Star] {
        var r = SeededRandom(seed: UInt64(line.id &* 2654435761 &+ 99))
        let widths = line.words.map { CGFloat($0.text.count) * 16 + 28 }
        let maxRow = spacing * 0.86
        var rows: [[Int]] = [[]]
        var used: CGFloat = 0
        for (i, w) in widths.enumerated() {
            if used + w > maxRow, !rows[rows.count - 1].isEmpty { rows.append([]); used = 0 }
            rows[rows.count - 1].append(i)
            used += w
        }
        let cx = CGFloat(column) * spacing
        let rowGap = height * 0.16
        let top = height * (0.5 + 0.08 * (r.next() - 0.5)) - rowGap * CGFloat(rows.count - 1) / 2
        var out: [Star] = []
        for (ri, row) in rows.enumerated() {
            let rowWidth = row.reduce(0) { $0 + widths[$1] }
            var x = cx - rowWidth / 2
            for i in row {
                let y = top + CGFloat(ri) * rowGap + CGFloat(r.next() - 0.5) * height * 0.09
                out.append(Star(point: CGPoint(x: x + widths[i] / 2, y: y), word: line.words[i]))
                x += widths[i]
            }
        }
        return out
    }

    var body: some View {
        Canvas { ctx, size in
            let spacing = size.width * 0.8
            let i = index ?? 0
            // Caméra : glisse de la ligne i vers la suivante au fil de la ligne.
            var cam = CGFloat(i) * spacing
            if lines.indices.contains(i) {
                let l = lines[i]
                let p = l.end > l.time ? min(1, max(0, (pos - l.time) / (l.end - l.time))) : 0
                let ease = p < 0.75 ? 0 : (p - 0.75) / 0.25
                cam += CGFloat(ease * ease * (3 - 2 * ease)) * spacing
            }
            let dx = size.width / 2 - cam
            let pulse = CGFloat(AudioLevelMonitor.shared.sample().beat)

            for j in max(0, i - 2)...min(lines.count - 1, i + 2) where !lines.isEmpty {
                let line = lines[j]
                let stars = Self.stars(for: line, column: j, spacing: spacing, height: size.height)
                    .map { Star(point: CGPoint(x: $0.point.x + dx, y: $0.point.y), word: $0.word) }
                let focus = j == i
                // Traits entre étoiles allumées.
                var path = Path()
                var started = false
                for s in stars where pos >= s.word.start {
                    if started { path.addLine(to: s.point) } else { path.move(to: s.point); started = true }
                }
                ctx.stroke(path, with: .color(accent.opacity(focus ? 0.8 : 0.35)),
                           style: StrokeStyle(lineWidth: focus ? 1.6 : 1, lineCap: .round))
                for s in stars {
                    let lit = pos >= s.word.start
                    let glow = lit ? min(1, (pos - s.word.start) / 0.35) : 0
                    let r = (focus ? 3.5 : 2.5) + 3.5 * glow + (focus && lit ? pulse * 2 : 0)
                    if lit {
                        let halo = Path(ellipseIn: CGRect(x: s.point.x - r * 5, y: s.point.y - r * 5, width: r * 10, height: r * 10))
                        ctx.fill(halo, with: .radialGradient(Gradient(colors: [accent.opacity(0.55 * glow), .clear]),
                                                             center: s.point, startRadius: 0, endRadius: r * 5))
                    }
                    ctx.fill(Path(ellipseIn: CGRect(x: s.point.x - r, y: s.point.y - r, width: r * 2, height: r * 2)),
                             with: .color(lit ? .white : .white.opacity(0.22)))
                    if focus || j == i + 1 {
                        let text = Text(s.word.text)
                            .font(.system(size: focus ? 30 : 20, weight: .bold, design: .rounded))
                            .foregroundColor(.white.opacity(focus ? (lit ? 1 : 0.3) : 0.18))
                        ctx.draw(text, at: CGPoint(x: s.point.x, y: s.point.y - (focus ? 34 : 24)))
                    }
                }
            }
        }
    }
}
