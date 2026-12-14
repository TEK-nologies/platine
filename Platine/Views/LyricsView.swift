import SwiftUI
import AppKit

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
                status(String(localized: "Paroles non synchronisées pour ce morceau"))
            case .notFound where showStatus:
                status(String(localized: "Pas de paroles pour ce morceau"))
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
                ConstellationView(line: lines[i], previous: lines[..<i].last { !$0.words.isEmpty },
                                  position: pos, fontSize: fontSize, accent: accent)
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

// MARK: - Constellations : mise en place des mots

/// Figure d'un vers : une étoile et une étiquette par mot, plus quelques étoiles compagnes.
/// Coordonnées dans la zone demandée, origine en haut à gauche.
struct ConstellationFigure {
    struct Node {
        var star: CGPoint
        /// Place réservée au mot à sa plus grande taille (celle du mot chanté).
        var label: CGRect
        /// Rangée de lecture, de haut en bas.
        var row: Int
    }
    struct Ornament {
        var point: CGPoint
        /// Mot auquel l'étoile compagne est rattachée (nil : rattachée à l'ornement précédent).
        var anchor: Int?
        var size: CGFloat
    }
    var nodes: [Node] = []
    var ornaments: [Ornament] = []
    /// Réduction appliquée aux mots pour que la figure tienne.
    var scale: CGFloat = 1
    var starRadius: CGFloat = 4

    /// Encombrement de l'étoile seule.
    func starRect(_ i: Int) -> CGRect {
        let r = starRadius * 1.5
        return CGRect(x: nodes[i].star.x - r, y: nodes[i].star.y - r, width: r * 2, height: r * 2)
    }

    var bounds: CGRect {
        var all = CGRect.null
        for i in nodes.indices { all = all.union(nodes[i].label).union(starRect(i)) }
        for o in ornaments { all = all.union(CGRect(x: o.point.x - 2, y: o.point.y - 2, width: 4, height: 4)) }
        return all.isNull ? .zero : all
    }
}

/// Dispose les mots en figures à deux dimensions, variées mais toujours les mêmes pour un même vers.
/// Lecture garantie : de gauche à droite dans une rangée, puis rangée du dessous.
enum ConstellationLayout {
    static let shapeCount = 8
    /// Le mot chanté grossit de ce facteur : la place est réservée d'avance.
    static let emphasis: CGFloat = 1.22

    static func seed(id: Int, text: String) -> UInt64 {
        var h: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { h = (h ^ UInt64(byte)) &* 0x100000001b3 }
        return (h ^ UInt64(truncatingIfNeeded: id &* 2654435761)) | 1
    }

    /// Hauteur de la figure en (u : position dans la rangée, 0…1), entre -1 (haut) et 1 (bas).
    private static func height(shape: Int, u: CGFloat, index: Int) -> CGFloat {
        switch shape {
        case 0: return 1 - 2 * sin(.pi * u)                        // arche
        case 1: return 2 * sin(.pi * u) - 1                        // coupe
        case 2: return sin(2 * .pi * u + 0.5)                      // vague
        case 3: return 1 - 4 * abs(u - 0.5)                        // chevron
        case 4: return 0.6 - 1.2 * u + (index % 2 == 0 ? 0.5 : -0.5) // envol brisé
        case 5: return cos(4 * .pi * u) * 0.85                     // double pointe
        case 6: return index % 2 == 0 ? 0.75 : -0.75               // zigzag
        default: return u < 0.62 ? -0.6 + 0.9 * u : 2.6 - 4.2 * u  // crochet
        }
    }

    static func make(labels: [CGSize], starRadius: CGFloat, area: CGSize, seed: UInt64, line: Int) -> ConstellationFigure {
        guard !labels.isEmpty, area.width > 8, area.height > 8 else { return ConstellationFigure() }
        var shape = ((line &* 3 &+ 1) % shapeCount + shapeCount) % shapeCount
        // Avec deux ou trois mots, seules les figures franches se lisent.
        if labels.count <= 3 { shape = [4, 0, 1, 7, 4, 3, 1, 0][shape] }
        var scale: CGFloat = 1
        while true {
            for relief in [CGFloat(1), 0.65, 0.35, 0.12] {
                if var f = attempt(labels: labels, starRadius: starRadius, area: area, seed: seed,
                                   shape: shape, scale: scale, relief: relief) {
                    addOrnaments(&f, area: area, seed: seed)
                    return f
                }
            }
            scale *= 0.9
            if scale < 0.02 { return ConstellationFigure() }
        }
    }

    private static func attempt(labels: [CGSize], starRadius: CGFloat, area: CGSize, seed: UInt64,
                                shape: Int, scale: CGFloat, relief: CGFloat) -> ConstellationFigure? {
        var r = SeededRandom(seed: seed)
        func next() -> CGFloat { CGFloat(r.next()) }
        for _ in 0..<4 { _ = r.next() }

        let n = labels.count
        let star = max(1.2, starRadius * scale)
        let sizes = labels.map { CGSize(width: $0.width * scale, height: $0.height * scale) }
        let widths = sizes.map { max($0.width, star * 3) }
        let lineHeight = (sizes.map(\.height).max() ?? 0) + star * 3
        let gap = lineHeight * 0.34
        let maxRow = area.width - 8
        guard widths.max()! <= maxRow else { return nil }

        // Rangées équilibrées.
        let total = widths.reduce(0, +) + gap * CGFloat(n - 1)
        var count = max(1, Int(ceil(total / (maxRow * 0.9))))
        // Un vers moyen se plie parfois en deux pour former une vraie figure.
        if count == 1, n >= 5, total > maxRow * 0.6, area.height > lineHeight * 4, next() < 0.6 { count = 2 }
        var rows: [[Int]] = []
        while true {
            let target = total / CGFloat(count)
            rows = [[]]
            var used: CGFloat = 0
            for i in 0..<n {
                let w = widths[i]
                let wouldBe = used + (rows[rows.count - 1].isEmpty ? 0 : gap) + w
                let full = wouldBe > maxRow || (used + gap + w / 2 > target && rows.count < count)
                if full, !rows[rows.count - 1].isEmpty { rows.append([]); used = 0 }
                used += (rows[rows.count - 1].isEmpty ? 0 : gap) + w
                rows[rows.count - 1].append(i)
            }
            if rows.count <= count + 1 { break }
            count += 1
        }

        let amplitude = min(area.height * 0.30, lineHeight * 1.9) * relief / (rows.count > 2 ? 1.25 : 1)
        let stretch = max(amplitude, lineHeight * 2.2 * relief)

        // D'abord les abscisses de toutes les rangées…
        var columns: [[CGFloat]] = []
        for row in rows {
            let tight = row.reduce(0) { $0 + widths[$1] } + gap * CGFloat(row.count - 1)
            // Les vers courts s'étirent pour dessiner leur figure.
            var spare = max(0, maxRow - tight)
            var xs: [CGFloat] = []
            var x: CGFloat = 0
            for (k, i) in row.enumerated() {
                if k > 0 {
                    let extra = min(spare / CGFloat(row.count - k), stretch * (0.15 + 1.1 * next()))
                    spare -= extra
                    x += gap + extra
                }
                xs.append(x + widths[i] / 2)
                x += widths[i]
            }
            let shift = (next() - 0.5) * min(spare, maxRow * 0.14) - x / 2
            columns.append(xs.map { $0 + shift })
        }
        // … puis une seule courbe pour tout le vers : les rangées restent parallèles et s'emboîtent.
        let left = columns.compactMap(\.first).min()!, right = columns.compactMap(\.last).max()!
        let span = max(1, right - left)

        var nodes = [ConstellationFigure.Node](repeating: .init(star: .zero, label: .zero, row: 0), count: n)
        var placed: [CGRect] = []
        var previousMean: CGFloat = 0
        for (ri, row) in rows.enumerated() {
            let xs = columns[ri]
            var ys: [CGFloat] = []
            for (k, i) in row.enumerated() {
                let u = n == 1 ? 0.5 : (xs[k] - left) / span
                let jitter = (next() - 0.5) * (rows.count > 1 ? 0.35 : 0.55)
                ys.append((height(shape: shape, u: u, index: i) + jitter) * amplitude)
            }
            var rects: [CGRect] = []
            for (k, i) in row.enumerated() {
                let p = CGPoint(x: xs[k], y: ys[k])
                // Sur une seule rangée, le mot passe sous l'étoile dans les creux, à l'opposé des traits.
                // Sur plusieurs, toujours au-dessus : les rangées s'emboîtent serré.
                let around = [k > 0 ? ys[k - 1] : nil, k + 1 < row.count ? ys[k + 1] : nil].compactMap { $0 }
                let mean = around.isEmpty ? ys[k] : around.reduce(0, +) / CGFloat(around.count)
                let below = rows.count == 1 && ys[k] > mean + lineHeight * 0.3
                let size = sizes[i]
                let label = CGRect(x: p.x - size.width / 2,
                                   y: below ? p.y + star * 1.7 : p.y - star * 1.7 - size.height,
                                   width: size.width, height: size.height)
                nodes[i] = .init(star: p, label: label, row: ri)
                let dot = CGRect(x: p.x - star * 1.5, y: p.y - star * 1.5, width: star * 3, height: star * 3)
                rects.append(label.union(dot))
            }
            // La rangée descend juste assez pour ne toucher aucun mot des précédentes.
            var delta: CGFloat = 0
            let mean = ys.reduce(0, +) / CGFloat(ys.count)
            if ri > 0 {
                delta = previousMean + lineHeight * 0.9 - mean
                for a in placed {
                    for b in rects where b.minX < a.maxX + gap * 0.5 && b.maxX > a.minX - gap * 0.5 {
                        delta = max(delta, a.maxY + lineHeight * 0.18 - b.minY)
                    }
                }
            }
            for (k, i) in row.enumerated() {
                nodes[i].star.y += delta
                nodes[i].label.origin.y += delta
                placed.append(rects[k].offsetBy(dx: 0, dy: delta))
            }
            previousMean = mean + delta
        }

        var figure = ConstellationFigure(nodes: nodes, ornaments: [], scale: scale, starRadius: star)
        let box = figure.bounds
        guard box.width <= area.width - 4, box.height <= area.height - 4 else { return nil }
        // Centrage, avec un léger décalage propre à chaque vers.
        let dx = (area.width - box.width) / 2 - box.minX + (next() - 0.5) * min(area.width * 0.05, area.width - box.width - 4)
        let dy = (area.height - box.height) / 2 - box.minY + (next() - 0.5) * min(area.height * 0.08, area.height - box.height - 4)
        for i in figure.nodes.indices {
            figure.nodes[i].star.x += dx; figure.nodes[i].star.y += dy
            figure.nodes[i].label = figure.nodes[i].label.offsetBy(dx: dx, dy: dy)
        }
        return figure
    }

    /// Étoiles compagnes, dans les vides : elles donnent une silhouette de constellation même aux vers d'un mot.
    private static func addOrnaments(_ f: inout ConstellationFigure, area: CGSize, seed: UInt64) {
        var r = SeededRandom(seed: seed &* 31 | 1)
        for _ in 0..<4 { _ = r.next() }
        let n = f.nodes.count
        let wanted = n == 1 ? 4 : (n <= 4 ? 3 : 2)
        let reach = f.starRadius * 9
        var last: (CGPoint, Int)?
        for _ in 0..<90 where f.ornaments.count < wanted {
            let chain = last != nil && r.next() < 0.4
            let anchor = chain ? last!.1 : min(n - 1, Int(r.next() * Double(n)))
            let from = chain ? last!.0 : f.nodes[anchor].star
            let a = r.next() * 2 * .pi, d = reach * CGFloat(1 + 1.6 * r.next())
            let p = CGPoint(x: from.x + CGFloat(cos(a)) * d * 1.3, y: from.y + CGFloat(sin(a)) * d)
            let room = CGRect(x: p.x, y: p.y, width: 0, height: 0).insetBy(dx: -f.starRadius * 3, dy: -f.starRadius * 3)
            guard CGRect(origin: .zero, size: area).contains(room),
                  !f.nodes.contains(where: { $0.label.intersects(room) }),
                  !f.nodes.contains(where: { hypot($0.star.x - p.x, $0.star.y - p.y) < reach * 0.8 }),
                  !f.ornaments.contains(where: { hypot($0.point.x - p.x, $0.point.y - p.y) < reach })
            else { continue }
            f.ornaments.append(.init(point: p, anchor: chain ? nil : anchor, size: CGFloat(0.35 + 0.35 * r.next())))
            last = (p, anchor)
        }
    }

    // MARK: Mesure des mots et mémoire des figures

    static func font(_ size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .semibold)
        return base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? base
    }

    static func labelSizes(_ words: [String], fontSize: CGFloat) -> [CGSize] {
        let attributes: [NSAttributedString.Key: Any] = [.font: font(fontSize * emphasis)]
        return words.map {
            let s = ($0 as NSString).size(withAttributes: attributes)
            return CGSize(width: ceil(s.width) + 4, height: ceil(s.height))
        }
    }

    private static var memory: [String: ConstellationFigure] = [:]

    /// Figure d'un vers, calculée une fois (le dessin, lui, est refait à chaque image).
    static func figure(for line: LyricLine, fontSize: CGFloat, area: CGSize) -> ConstellationFigure {
        let key = "\(line.id)|\(line.text)|\(line.words.count)|\(fontSize)|\(Int(area.width))x\(Int(area.height))"
        if let f = memory[key] { return f }
        let f = make(labels: labelSizes(line.words.map(\.text), fontSize: fontSize),
                     starRadius: max(2, fontSize * 0.15), area: area,
                     seed: seed(id: line.id, text: line.text), line: line.id)
        if memory.count > 160 { memory.removeAll() }
        memory[key] = f
        return f
    }
}

// MARK: - Dessin d'un vers

enum ConstellationPainter {
    /// Dessine la figure dans le repère de sa zone. `words` de 0 à 1 : visibilité des mots ;
    /// `strength` : éclat général (les vers passés sont pâles).
    static func draw(_ base: GraphicsContext, figure f: ConstellationFigure, line: LyricLine, position: Double,
                     fontSize: CGFloat, accent: Color, strength: Double, words: Double, pulse: CGFloat = 0) {
        guard f.nodes.count == line.words.count, !f.nodes.isEmpty else { return }
        var r = SeededRandom(seed: ConstellationLayout.seed(id: line.id, text: line.text) &* 131 | 1)
        for _ in 0..<4 { _ = r.next() }
        // Les mots les plus longs (souvent les mots forts) reçoivent les étoiles les plus vives.
        let longest = line.words.map(\.text.count).max() ?? 0
        let looks = line.words.map { StarLook(&r, boost: $0.text.count == longest ? 0.22 : 0) }
        let gap = { (i: Int) in f.starRadius * looks[i].magnitude * 2.4 }

        // Les traits ne barrent jamais un mot.
        var lines = base
        if words > 0.05 {
            var holes = Path()
            for node in f.nodes { holes.addRect(node.label.insetBy(dx: -2, dy: 1)) }
            lines.clip(to: holes, options: .inverse)
        }
        let width = max(0.6, min(1.4, f.starRadius / 4))

        // Étoiles compagnes.
        var previous = CGPoint.zero
        var lastAnchor = 0
        for (k, o) in f.ornaments.enumerated() {
            let from: CGPoint
            if let a = o.anchor { from = f.nodes[a].star; lastAnchor = a } else { from = previous }
            previous = o.point
            let lit = position >= line.words[lastAnchor].start
            StarArt.link(lines, from: from, to: o.point, gapA: o.anchor.map(gap) ?? f.starRadius * 1.6,
                         gapB: f.starRadius * 1.6, drawn: 1, accent: accent,
                         strength: strength * (lit ? 0.5 : 0.2), width: width * 0.8)
            var look = looks[(k &* 3) % looks.count]
            look.magnitude = o.size; look.spikes = 0; look.phase += Double(k) * 2
            StarArt.star(base, at: o.point, radius: f.starRadius, look: look, glow: lit ? 0.7 : 0, flare: 0,
                         accent: accent, strength: strength * 0.85, time: Motion.reduced ? 0 : position)
        }

        // Tracé : un filet discret annonce la figure, puis la lumière avance avec le chant.
        for i in f.nodes.indices.dropFirst() {
            let a = f.nodes[i - 1], b = f.nodes[i], w = line.words[i]
            // Le retour à la rangée suivante reste un simple filet.
            let turn: Double = a.row == b.row ? 1 : 0.28
            StarArt.link(lines, from: a.star, to: b.star, gapA: gap(i - 1), gapB: gap(i), drawn: 1,
                         accent: accent, strength: strength * 0.20 * turn, width: width * 0.8)
            guard position >= w.start - 0.25 else { continue }
            StarArt.link(lines, from: a.star, to: b.star, gapA: gap(i - 1), gapB: gap(i),
                         drawn: CGFloat((position - w.start + 0.25) / 0.25), accent: accent,
                         strength: strength * turn, width: width)
        }

        let big = fontSize * ConstellationLayout.emphasis
        let time = Motion.reduced ? 0 : position
        for (i, w) in line.words.enumerated() {
            let node = f.nodes[i]
            let lit = position >= w.start
            let glow = lit ? min(1, (position - w.start) / 0.3) : 0
            // Mise en valeur du mot chanté : monte vite, redescend en douceur.
            let rise = min(1, max(0, (position - w.start) / 0.12))
            let fall = min(1, max(0, (w.end + 0.35 - position) / 0.3))
            let sing = lit ? rise * fall : 0
            StarArt.star(base, at: node.star, radius: f.starRadius * (1 + 0.2 * pulse * CGFloat(sing)), look: looks[i],
                         glow: glow, flare: sing, accent: accent, strength: strength, time: time)
            guard words > 0.01 else { continue }
            let opacity = lit ? 0.70 + 0.30 * sing : 0.40
            var text = base
            text.addFilter(.shadow(color: sing > 0.05 ? accent.opacity(0.9 * sing) : .black.opacity(0.95),
                                   radius: sing > 0.05 ? fontSize * 0.30 : 4))
            if sing > 0.05 { text.addFilter(.shadow(color: .black.opacity(0.9), radius: 3)) }
            text.translateBy(x: node.label.midX, y: node.label.midY)
            let s = f.scale * (1 + (ConstellationLayout.emphasis - 1) * CGFloat(sing)) / ConstellationLayout.emphasis
            text.scaleBy(x: s, y: s)
            text.draw(Text(w.text)
                .font(.system(size: big, weight: .semibold, design: .serif))
                .foregroundColor(.white.opacity(opacity * words)), at: .zero)
        }
    }
}

/// Style « Constellations » : chaque mot devient une étoile qui s'allume quand il est chanté,
/// reliée à la précédente. Le vers d'avant reste en constellation pâle dans un coin libre.
struct ConstellationView: View {
    let line: LyricLine
    var previous: LyricLine? = nil
    let position: Double
    let fontSize: CGFloat
    let accent: Color

    var body: some View {
        Canvas { ctx, size in
            guard !line.words.isEmpty else { return }
            let font = fontSize * 0.55
            let figure = ConstellationLayout.figure(for: line, fontSize: font, area: size)
            if let previous { drawPrevious(ctx, previous, current: figure, size: size, font: font) }
            ConstellationPainter.draw(ctx, figure: figure, line: line, position: position, fontSize: font,
                                      accent: accent, strength: 1, words: 1)
        }
        .frame(height: fontSize * 3.55)
    }

    private func drawPrevious(_ ctx: GraphicsContext, _ old: LyricLine, current: ConstellationFigure,
                              size: CGSize, font: CGFloat) {
        let figure = ConstellationLayout.figure(for: old, fontSize: font, area: size)
        let box = figure.bounds
        guard box.width > 1, box.height > 1 else { return }
        var t = Motion.reduced ? 1 : min(1, max(0, (position - line.time) / 0.6))
        t = t * t * (3 - 2 * t)
        let scale = min(0.34, size.width * 0.17 / box.width, size.height * 0.34 / box.height)
        let w = box.width * scale, h = box.height * scale
        let corner = [CGPoint(x: 2, y: 2), CGPoint(x: size.width - w - 2, y: 2),
                      CGPoint(x: 2, y: size.height - h - 2), CGPoint(x: size.width - w - 2, y: size.height - h - 2)]
            .first { origin in
                let rect = CGRect(origin: origin, size: CGSize(width: w, height: h))
                return !current.nodes.indices.contains {
                    current.nodes[$0].label.intersects(rect) || current.starRect($0).intersects(rect)
                }
            }
        var c = ctx
        // Rien du vers d'avant ne passe sur les mots en cours, même pendant son départ.
        var holes = Path()
        for node in current.nodes { holes.addRect(node.label.insetBy(dx: -3, dy: -1)) }
        c.clip(to: holes, options: .inverse)
        let strength: Double
        if let corner {
            let drift = Motion.reduced ? 0 : CGFloat(sin(position / 5)) * 3
            let k = 1 + (scale - 1) * CGFloat(t)
            c.translateBy(x: box.minX + (corner.x + drift - box.minX) * CGFloat(t),
                          y: box.minY + (corner.y - box.minY) * CGFloat(t))
            c.scaleBy(x: k, y: k)
            c.translateBy(x: -box.minX, y: -box.minY)
            strength = 0.30 + 0.05 * t
        } else {
            strength = 0.35 * (1 - t)
        }
        ConstellationPainter.draw(c, figure: figure, line: old, position: old.end + 10, fontSize: font,
                                  accent: accent, strength: strength, words: 0)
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
