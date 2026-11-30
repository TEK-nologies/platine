import SwiftUI

/// Affiche les paroles synchronisées dans l'un des cinq styles.
struct LyricsView: View {
    @ObservedObject var store = LyricsStore.shared
    @ObservedObject var music = MusicController.shared
    var style: LyricsStyle
    var fontSize: CGFloat
    var accent: Color
    var alignment: TextAlignment = .center
    var showStatus = true
    /// Rafraîchie de l'extérieur (écran verrouillé, où macOS met les TimelineView en pause).
    var driven = false
    /// Change à chaque tic de l'horloge externe : force le redessin de la vue pilotée.
    var tick: Date? = nil

    var body: some View {
        Group {
            switch store.status {
            case .synced:
                if driven {
                    content(pos: store.position, index: store.index(at: store.position))
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 12, paused: !music.isPlaying)) { _ in
                        let pos = store.position
                        content(pos: pos, index: store.index(at: pos))
                    }
                }
            case .instrumental where showStatus:
                status("♪ Instrumental")
            case .plain where showStatus:
                status("Paroles non synchronisées pour ce morceau")
            case .notFound where showStatus:
                status("Pas de paroles pour ce morceau")
            default:
                EmptyView()
            }
        }
        .multilineTextAlignment(alignment)
    }

    private func status(_ text: String) -> some View {
        Text(text)
            .font(.system(size: fontSize * 0.5, weight: .medium))
            .foregroundStyle(.white.opacity(0.5))
    }

    @ViewBuilder
    private func content(pos: Double, index: Int?) -> some View {
        let lines = store.lines
        switch style {
        case .karaoke:
            if let i = index, !lines[i].text.isEmpty {
                Text(karaoke(lines[i], pos: pos))
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .id(lines[i].id)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        case .highlight:
            VStack(spacing: fontSize * 0.35) {
                ForEach(neighbours(index, in: lines), id: \.0) { offset, line in
                    Text(line.text.isEmpty ? "♪" : line.text)
                        .font(.system(size: offset == 0 ? fontSize : fontSize * 0.7,
                                      weight: offset == 0 ? .bold : .medium, design: .rounded))
                        .foregroundStyle(offset == 0 ? Color.white : Color.white.opacity(0.4))
                }
            }
            .animation(.easeInOut(duration: 0.3), value: index)
        case .fade:
            if let i = index {
                let line = lines[i]
                let fadeIn = min(1, (pos - line.time) / 0.4)
                let fadeOut = min(1, max(0, (line.end - pos) / 0.4))
                Text(line.text)
                    .font(.system(size: fontSize, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .opacity(min(fadeIn, fadeOut))
                    .blur(radius: (1 - min(fadeIn, fadeOut)) * 6)
            }
        case .stars:
            if let i = index {
                ConstellationView(line: lines[i], position: pos, fontSize: fontSize, accent: accent)
            }
        case .minimal:
            if let i = index {
                Text(lines[i].text)
                    .font(.system(size: fontSize * 0.6, weight: .regular))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
    }

    private func neighbours(_ index: Int?, in lines: [LyricLine]) -> [(Int, LyricLine)] {
        guard let i = index else { return lines.prefix(1).map { (1, $0) } }
        return [-1, 0, 1].compactMap { o in
            let j = i + o
            return lines.indices.contains(j) ? (o, lines[j]) : nil
        }
    }

    /// Mots déjà chantés en couleur pleine, mot en cours qui se remplit, mots à venir estompés.
    private func karaoke(_ line: LyricLine, pos: Double) -> AttributedString {
        var result = AttributedString()
        for (n, w) in line.words.enumerated() {
            var part = AttributedString(w.text + (n < line.words.count - 1 ? " " : ""))
            let p = w.end > w.start ? (pos - w.start) / (w.end - w.start) : 1
            // Chantés : blanc plein. À venir : blanc estompé. Mot en cours : se remplit progressivement.
            let opacity = p >= 1 ? 1 : (p <= 0 ? 0.38 : 0.38 + 0.62 * p)
            part.foregroundColor = Color.white.opacity(opacity)
            result += part
        }
        return result
    }
}

/// Style « Constellations » : chaque mot devient une étoile qui s'allume quand il est chanté,
/// reliée à la précédente.
struct ConstellationView: View {
    let line: LyricLine
    let position: Double
    let fontSize: CGFloat
    let accent: Color

    var body: some View {
        Canvas { ctx, size in
            let words = line.words
            guard !words.isEmpty else { return }
            var generator = SeededRandom(seed: UInt64(line.id &* 7919 &+ 17))
            var points: [CGPoint] = []
            for i in words.indices {
                let x = size.width * (0.08 + 0.84 * (Double(i) + 0.5) / Double(words.count))
                let y = size.height * (0.3 + 0.4 * generator.next())
                points.append(CGPoint(x: x, y: y))
            }
            // Liens entre étoiles déjà allumées.
            var path = Path()
            for i in words.indices where position >= words[i].start {
                if i == 0 { path.move(to: points[i]) } else { path.addLine(to: points[i]) }
            }
            ctx.stroke(path, with: .color(accent.opacity(0.55)), lineWidth: 1)

            for (i, w) in words.enumerated() {
                let lit = position >= w.start
                let glow = lit ? min(1, (position - w.start) / 0.3) : 0
                let r = 2.5 + 2.5 * glow
                let star = Path(ellipseIn: CGRect(x: points[i].x - r, y: points[i].y - r, width: r * 2, height: r * 2))
                ctx.fill(star, with: .color(lit ? .white : .white.opacity(0.25)))
                if lit {
                    ctx.drawLayer { layer in
                        layer.addFilter(.blur(radius: 6))
                        layer.fill(star, with: .color(accent))
                    }
                }
                let text = Text(w.text)
                    .font(.system(size: fontSize * 0.55, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(lit ? 1 : 0.2))
                ctx.draw(text, at: CGPoint(x: points[i].x, y: points[i].y - fontSize * 0.6))
            }
        }
        .frame(height: fontSize * 3.2)
    }
}

/// Générateur pseudo-aléatoire déterministe (positions stables pour une même ligne).
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 0x9E3779B97F4A7C15 : seed }
    mutating func next() -> Double {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return Double(state % 10_000) / 10_000
    }
}
