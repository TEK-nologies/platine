import AppKit
import SwiftUI

/// Platine vinyle interactive à entraînement par courroie, dessinée par le code (grille 460 × 360,
/// origine en bas à gauche). Le moteur, sa poulie, le sous-plateau et la courroie sont SOUS le plateau :
/// comme sur une vraie platine de ce type, on ne les voit pas (et il n'y a donc pas de stroboscope,
/// qui appartient à l'entraînement direct).
///
/// Pièces : socle épais sur pieds, capot fumé ouvert sur ses deux charnières, plateau à tranche,
/// couvre-plateau (feutre ou liège selon la finition), disque, adaptateur 45 tours dans son logement,
/// marche/arrêt, touches 33 et 45, bras en S avec contrepoids à bague graduée, molette d'antipatinage,
/// levier de relevage et barre de levage sous le bras, repose-bras à fourche, porte-cellule à levier de doigt.
///
/// Comportement d'une vraie platine :
/// - le bras suit la lecture : il avance du bord (début du morceau) vers l'étiquette (fin) ;
/// - lecture : le plateau prend sa vitesse (courroie : départ doux), le bras se lève, vient au-dessus
///   du sillon et descend lentement (relevage amorti) ;
/// - pause : le bras se lève, le plateau ralentit longtemps sur son élan (plateau lourd) ;
/// - changement de morceau : retour au début du disque ;
/// - le disque n'est jamais parfaitement plat : le bras ondule très légèrement à chaque tour ;
/// - les reflets de la lampe restent fixes pendant que les sillons tournent.
///
/// Souris : faire tourner le disque à la main (avance/recul, la courroie patine), poser le bras
/// n'importe où sur le disque, le reposer sur son support (pause), molette (±), levier de relevage
/// (pause/lecture), marche/arrêt, 33/45.
final class TurntableView: NSView {
    // Calques : un décor fixe (une seule image), puis les seules pièces qui bougent.
    private let body = CALayer()                   // capot, pieds, socle, tranche du plateau, commandes fixes
    private let record = CALayer()                 // plateau + couvre-plateau + disque : tourne
    private let sheen = CAGradientLayer()          // reflets sur les sillons : fixes
    private let sheenMask = CALayer()
    private let rim = CAGradientLayer()            // reflets sur le chanfrein du plateau : fixes
    private let rimMask = CAShapeLayer()
    private let spindle = CALayer()                // axe central
    private let cueLever = CALayer()
    private let armRoot = CALayer()                // pivot du bras (rotation = position)
    private let armWobble = CALayer()              // ondulation du disque voilé
    private let armBody = CALayer()                // contrepoids + tube + porte-cellule
    private let startButton = CALayer()
    private let speedButtons = [CALayer(), CALayer()]

    // MARK: Géométrie (unités de grille)

    static let grid = CGSize(width: 460, height: 360)
    static let platterCenter = CGPoint(x: 170, y: 185)
    static let platterRadius: CGFloat = 141
    static let matRadius: CGFloat = 137
    static let recordRadius: CGFloat = 130
    static let armPivot = CGPoint(x: 380, y: 275)
    static let armLength: CGFloat = 240            // pivot → pointe du diamant (un peu plus que pivot → axe)
    static let startCenter = CGPoint(x: 40, y: 60)
    static let speedCenters = [CGPoint(x: 413, y: 90), CGPoint(x: 437, y: 90)]
    static let cueCenter = CGPoint(x: 420, y: 236)
    static let adapterCenter = CGPoint(x: 44, y: 302)
    static let antiSkateCenter = CGPoint(x: 328, y: 292)
    private static let headOffset: CGFloat = -0.38 // coude du porte-cellule vers l'axe
    private static let headLength: CGFloat = 25

    /// Tube en S, dans le repère du bras (pivot en 0, bras pointant vers −y).
    private static var tubeCurve: (p0: CGPoint, c1: CGPoint, c2: CGPoint, p3: CGPoint) {
        let dir = CGPoint(x: sin(headOffset), y: -cos(headOffset))
        let end = CGPoint(x: -dir.x * headLength, y: -armLength - dir.y * headLength)
        return (.zero, CGPoint(x: -8, y: -armLength * 0.34),
                CGPoint(x: end.x - dir.x * 58, y: end.y - dir.y * 58), end)
    }

    /// Ligne médiane du bras (tube puis porte-cellule), pour le repose-bras et les clics.
    static var armPath: [CGPoint] {
        let c = tubeCurve
        var points = (0...40).map { i -> CGPoint in
            let t = CGFloat(i) / 40, u = 1 - t
            let a = u * u * u, b = 3 * u * u * t, cc = 3 * u * t * t, d = t * t * t
            return CGPoint(x: a * c.p0.x + b * c.c1.x + cc * c.c2.x + d * c.p3.x,
                           y: a * c.p0.y + b * c.c1.y + cc * c.c2.y + d * c.p3.y)
        }
        points.append(CGPoint(x: 0, y: -armLength))
        return points
    }

    /// Le repose-bras est placé exactement sous le tube quand le bras est au repos.
    static var restPoint: CGPoint {
        let y = -armLength * 0.6
        let path = armPath
        var x: CGFloat = 0
        for (a, b) in zip(path, path.dropFirst()) where a.y >= y && b.y <= y && a.y != b.y {
            x = a.x + (b.x - a.x) * (a.y - y) / (a.y - b.y)
        }
        return CGPoint(x: armPivot.x + x, y: armPivot.y + y)
    }

    /// Position de la pointe (grille) pour un angle de bras donné (0 = au repos).
    static func stylus(angle phi: CGFloat) -> CGPoint {
        CGPoint(x: armPivot.x - armLength * sin(phi), y: armPivot.y - armLength * cos(phi))
    }

    /// Angle pour que la pointe soit à `radius` de l'axe du plateau.
    static func armAngle(forRadius target: CGFloat) -> CGFloat {
        // Le rayon diminue jusqu'à l'angle où le bras pointe vers l'axe : on cherche avant.
        var lo: CGFloat = 0, hi = atan2(armPivot.x - platterCenter.x, armPivot.y - platterCenter.y)
        for _ in 0..<40 {
            let mid = (lo + hi) / 2, tip = stylus(angle: mid)
            if hypot(tip.x - platterCenter.x, tip.y - platterCenter.y) > target { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }

    static let leadInAngle = armAngle(forRadius: recordRadius * 0.955)   // début du morceau
    static let endAngle = armAngle(forRadius: recordRadius * 0.41)       // fin du morceau

    // État
    private var artwork: NSImage?
    private var finish: DeviceFinish = .walnut
    private var drawnKey = ""
    private var recordKey = ""
    private var playing = false
    private var progress: Double = 0
    private var trackID: String?
    private var rpm: Double = 33.3
    private(set) var armAngle: CGFloat = 0      // 0 = au repos
    private(set) var armLifted = true
    private var rampTimer: Timer?
    private var creepTimer: Timer?

    // Souris
    private enum Drag { case none, disc(discAngle: CGFloat, total: CGFloat, last: CGFloat), arm(grab: CGFloat) }
    private var drag: Drag = .none
    private var scrollAccumulator: CGFloat = 0
    private var scrollWork: DispatchWorkItem?

    var onPlayPause: (() -> Void)?
    var onSeek: ((Double) -> Void)?             // secondes absolues
    var onSetRPM: ((Double) -> Void)?
    var currentPosition: () -> Double = { 0 }
    var duration: () -> Double = { 0 }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        buildLayers()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate],
                                       owner: self, userInfo: nil))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    deinit {
        rampTimer?.invalidate()
        creepTimer?.invalidate()
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: - Construction

    private static func gray(_ w: CGFloat, _ a: CGFloat = 1) -> CGColor { Materials.gray(w, a) }

    private func buildLayers() {
        guard let root = layer else { return }
        body.shadowColor = NSColor.black.cgColor
        body.shadowOpacity = 0.5
        root.addSublayer(body)
        root.addSublayer(record)

        // Reflets de la lampe : deux éventails opposés, comme sur un vrai vinyle photographié.
        sheen.type = .conic
        sheen.startPoint = CGPoint(x: 0.5, y: 0.5)
        sheen.endPoint = CGPoint(x: 0.5, y: 0)
        let c = { (a: CGFloat) in NSColor.white.withAlphaComponent(a).cgColor }
        sheen.colors = [c(0), c(0.06), c(0.27), c(0.06), c(0), c(0), c(0.05), c(0.2), c(0.05), c(0), c(0)]
        sheen.locations = [0, 0.05, 0.1, 0.15, 0.23, 0.5, 0.55, 0.6, 0.65, 0.73, 1]
        // Le masque est fait de sillons concentriques : le reflet se casse en fines lignes.
        sheen.mask = sheenMask
        root.addSublayer(sheen)

        rim.type = .conic
        rim.startPoint = CGPoint(x: 0.5, y: 0.5)
        rim.endPoint = CGPoint(x: 0.5, y: 1)
        let light = { (a: CGFloat) in Self.gray(1, a) }, dark = { (a: CGFloat) in Self.gray(0, a) }
        rim.colors = [light(0.15), dark(0.2), dark(0.45), light(0.1), dark(0.3), light(0.25), light(0.7), light(0.2), light(0.15)]
        rimMask.fillRule = .evenOdd
        rim.mask = rimMask
        root.addSublayer(rim)

        root.addSublayer(spindle)
        root.addSublayer(cueLever)
        root.addSublayer(startButton)
        speedButtons.forEach { root.addSublayer($0) }

        root.addSublayer(armRoot)
        armRoot.addSublayer(armWobble)
        armWobble.addSublayer(armBody)
        armRoot.shadowColor = NSColor.black.cgColor
    }

    // MARK: - Matières par finition

    /// Métal du plateau, du bras et des boutons : teinte (r, v, b) du ton moyen.
    private struct Palette {
        let platter: (CGFloat, CGFloat, CGFloat)
        let arm: (CGFloat, CGFloat, CGFloat)
        let mat: (CGFloat, CGFloat, CGFloat)
        let fitting: CGFloat                    // gris des pièces noires ou anodisées
        let cartridge: (CGFloat, CGFloat, CGFloat)

        static func of(_ f: DeviceFinish) -> Palette {
            switch f {
            case .satin:     // aluminium clair, feutre anthracite, cellule rouge
                return Palette(platter: (0.70, 0.71, 0.73), arm: (0.74, 0.75, 0.77), mat: (0.20, 0.20, 0.21),
                               fitting: 0.17, cartridge: (0.76, 0.12, 0.10))
            case .walnut:    // laiton brossé, liège, cellule ivoire
                return Palette(platter: (0.72, 0.60, 0.38), arm: (0.80, 0.69, 0.45), mat: (0.62, 0.46, 0.29),
                               fitting: 0.13, cartridge: (0.90, 0.86, 0.74))
            case .aluminium: // anodisé noir, feutre bleu ardoise, cellule orange
                return Palette(platter: (0.24, 0.25, 0.27), arm: (0.26, 0.27, 0.29), mat: (0.22, 0.30, 0.38),
                               fitting: 0.14, cartridge: (0.93, 0.42, 0.08))
            case .ivory:     // chrome, feutre terre cuite, cellule bordeaux
                return Palette(platter: (0.82, 0.83, 0.85), arm: (0.84, 0.85, 0.87), mat: (0.68, 0.31, 0.21),
                               fitting: 0.30, cartridge: (0.55, 0.09, 0.14))
            }
        }
    }

    private static func tone(_ c: (CGFloat, CGFloat, CGFloat), _ m: CGFloat, _ a: CGFloat = 1) -> CGColor {
        // m < 1 assombrit, m > 1 éclaircit vers le blanc.
        let f = { (v: CGFloat) in m <= 1 ? v * m : v + (1 - v) * min(m - 1, 1) }
        return Materials.rgb(f(c.0), f(c.1), f(c.2), a)
    }

    /// Dégradé de cylindre métallique (lumière d'en haut à gauche).
    private static func cylinder(_ c: (CGFloat, CGFloat, CGFloat)) -> ([CGColor], [CGFloat]) {
        ([tone(c, 0.55), tone(c, 1.75), tone(c, 1.05), tone(c, 0.6), tone(c, 0.38)], [0, 0.24, 0.5, 0.82, 1])
    }

    // MARK: - Mise à jour depuis la musique

    func update(artwork: NSImage?, playing: Bool, progress: Double, trackID: String?, rpm: Double,
                finish: DeviceFinish = .walnut) {
        let newTrack = trackID != self.trackID
        let hadTrack = self.trackID != nil
        let finishChanged = finish != self.finish
        let artworkChanged = artwork !== self.artwork
        self.finish = finish
        self.artwork = artwork
        self.trackID = trackID
        self.progress = progress
        if finishChanged { redraw() }
        if artworkChanged { recordKey = "" }
        renderRecord()
        if rpm != self.rpm {
            self.rpm = rpm
            installSpin(keepAngle: true)
            drawButtons()
        }
        if trackID == nil && hadTrack { parkArm() }   // plus rien ne joue : bras sur son support

        if newTrack && self.playing && playing {
            // Changement de morceau : le bras se lève et revient au début du disque.
            cueArm(to: angle(for: 0), lowerAfter: true)
        }
        if playing != self.playing {
            self.playing = playing
            drawButtons()
            if playing {
                rampPlatter(to: 1, duration: 1.1)          // courroie : le plateau lourd prend sa vitesse
                cueArm(to: angle(for: progress), lowerAfter: true)
                startCreep()
            } else {
                stopCreep()
                if armAngle > 0.01 { liftArm() } else { stopWobble() }   // posé sur son support : il y reste
                rampPlatter(to: 0, duration: 2.2)          // le plateau ralentit longtemps sur son élan
            }
        }
    }

    private func angle(for progress: Double) -> CGFloat {
        Self.leadInAngle + (Self.endAngle - Self.leadInAngle) * CGFloat(min(max(progress, 0), 1))
    }

    // MARK: - Mise en page

    private var k: CGFloat { min(bounds.width / Self.grid.width, bounds.height / Self.grid.height) }
    private var screenScale: CGFloat { window?.backingScaleFactor ?? 2 }
    private func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * k, y: p.y * k) }
    private func box(_ c: CGPoint, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: (c.x - w / 2) * k, y: (c.y - h / 2) * k, width: w * k, height: h * k)
    }

    /// Image dessinée en unités de grille ; `px` convertit les ombres (CoreGraphics les compte en pixels).
    private func gridImage(_ size: CGSize, draw: (CGContext, _ px: CGFloat) -> Void) -> CGImage? {
        let k = self.k, scale = screenScale
        return Materials.image(CGSize(width: size.width * k, height: size.height * k), scale: scale) { ctx in
            ctx.scaleBy(x: k, y: k)
            draw(ctx, k * scale)
        }
    }

    override func layout() {
        super.layout()
        guard k > 0.05 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let R = Self.platterRadius, c = Self.platterCenter

        body.frame = bounds
        body.shadowPath = Materials.roundedRect(CGRect(x: 8 * k, y: 12 * k, width: 444 * k, height: 320 * k), 15 * k)
        body.shadowRadius = 9 * k
        body.shadowOffset = CGSize(width: 2 * k, height: -5 * k)

        record.bounds = CGRect(x: 0, y: 0, width: R * 2 * k, height: R * 2 * k)
        record.position = pt(c)
        sheen.bounds = record.bounds
        sheen.position = pt(c)
        sheen.setAffineTransform(CGAffineTransform(rotationAngle: 0.55))
        sheenMask.frame = sheen.bounds
        sheenMask.contents = Self.grooveMask(size: R * 2 * k, outer: Self.recordRadius * 0.96 * k, scale: screenScale)
        rim.bounds = record.bounds
        rim.position = pt(c)
        let ring = CGMutablePath()
        let full = CGRect(origin: .zero, size: record.bounds.size)
        ring.addEllipse(in: full)
        ring.addEllipse(in: full.insetBy(dx: (R - Self.matRadius) * k, dy: (R - Self.matRadius) * k))
        rimMask.frame = rim.bounds
        rimMask.path = ring

        spindle.frame = box(CGPoint(x: c.x + 4, y: c.y - 4), 24, 24)

        cueLever.bounds = CGRect(x: 0, y: 0, width: 14 * k, height: 32 * k)
        cueLever.anchorPoint = CGPoint(x: 0.5, y: 28.0 / 32)
        cueLever.position = pt(Self.cueCenter)
        cueLever.shadowColor = NSColor.black.cgColor
        cueLever.shadowOpacity = 0.5
        cueLever.shadowRadius = 2 * k
        cueLever.shadowOffset = CGSize(width: 2 * k, height: -3 * k)

        startButton.frame = box(Self.startCenter, 36, 36)
        for (i, b) in speedButtons.enumerated() { b.frame = box(Self.speedCenters[i], 20, 30) }

        armRoot.bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        armRoot.position = pt(Self.armPivot)
        armWobble.frame = armRoot.bounds
        armRoot.setAffineTransform(CGAffineTransform(rotationAngle: -armAngle))
        setCueLever(up: armLifted)
        CATransaction.commit()

        redraw()
        renderRecord()
    }

    /// Redessine le décor et les pièces quand la taille ou la finition change.
    private func redraw() {
        guard k > 0.05 else { return }
        let key = "\(finish.rawValue)-\(Int(bounds.width))x\(Int(bounds.height))@\(screenScale)"
        guard key != drawnKey else { return }
        drawnKey = key
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body.contents = gridImage(Self.grid) { ctx, px in Self.drawBody(ctx, px: px, finish: finish) }
        spindle.contents = gridImage(CGSize(width: 24, height: 24)) { ctx, px in Self.drawSpindle(ctx, px: px) }
        cueLever.contents = gridImage(CGSize(width: 14, height: 32)) { ctx, _ in Self.drawLever(ctx, finish: finish) }
        drawButtons()
        drawArm()
        setArmShadow(lifted: armLifted && armAngle > 0.01)
        CATransaction.commit()
    }

    // MARK: - Décor fixe

    private static func shadow(_ ctx: CGContext, _ px: CGFloat, dx: CGFloat, dy: CGFloat, blur: CGFloat, _ alpha: CGFloat) {
        ctx.setShadow(offset: CGSize(width: dx * px, height: dy * px), blur: blur * px, color: gray(0, alpha))
    }

    private static func disc(_ c: CGPoint, _ r: CGFloat) -> CGRect { CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2) }

    private static func clipped(_ ctx: CGContext, _ path: CGPath, _ draw: () -> Void) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        draw()
        ctx.restoreGState()
    }

    private static func stroke(_ ctx: CGContext, _ path: CGPath, _ color: CGColor, _ width: CGFloat) {
        ctx.addPath(path)
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.strokePath()
    }

    private static func line(_ ctx: CGContext, _ a: CGPoint, _ b: CGPoint, _ color: CGColor, _ width: CGFloat) {
        ctx.setStrokeColor(color)
        ctx.setLineWidth(width)
        ctx.move(to: a)
        ctx.addLine(to: b)
        ctx.strokePath()
    }

    /// Pièce cylindrique vue de dessus, légèrement de face : ombre, flanc de hauteur `h`, dessus.
    private static func puck(_ ctx: CGContext, _ px: CGFloat, _ c: CGPoint, r: CGFloat, h: CGFloat,
                             metal: (CGFloat, CGFloat, CGFloat)) {
        let low = CGPoint(x: c.x, y: c.y - h)
        ctx.saveGState()
        shadow(ctx, px, dx: h * 0.7, dy: -h * 0.9, blur: h * 1.3 + 2, 0.55)
        ctx.setFillColor(tone(metal, 0.4))
        ctx.fillEllipse(in: disc(low, r))
        ctx.restoreGState()
        let side = CGMutablePath()
        side.addEllipse(in: disc(low, r))
        side.addRect(CGRect(x: c.x - r, y: c.y - h, width: r * 2, height: h))
        clipped(ctx, side) {
            let g = cylinder(metal)
            Materials.linear(ctx, g.0, g.1, from: CGPoint(x: c.x - r, y: c.y), to: CGPoint(x: c.x + r, y: c.y))
        }
        clipped(ctx, CGPath(ellipseIn: disc(c, r), transform: nil)) {
            Materials.linear(ctx, [tone(metal, 1.45), tone(metal, 0.95), tone(metal, 0.68)], [0, 0.55, 1],
                             from: CGPoint(x: c.x - r * 0.7, y: c.y + r * 0.7), to: CGPoint(x: c.x + r * 0.7, y: c.y - r * 0.7))
        }
        ctx.setStrokeColor(gray(1, 0.35))
        ctx.setLineWidth(0.6)
        ctx.strokeEllipse(in: disc(c, r - 0.4))
    }

    /// Creux usiné dans le socle : fond à l'ombre en haut à gauche, arête à peine éclairée.
    private static func recess(_ ctx: CGContext, _ path: CGPath) {
        let b = path.boundingBox
        clipped(ctx, path) {
            Materials.linear(ctx, [gray(0, 0.66), gray(0, 0.34)], [0, 1],
                             from: CGPoint(x: b.minX, y: b.maxY), to: CGPoint(x: b.maxX, y: b.minY))
        }
        stroke(ctx, path, gray(1, 0.13), 0.8)
    }

    private static func drawBody(_ ctx: CGContext, px: CGFloat, finish: DeviceFinish) {
        let p = Palette.of(finish)
        let ink = finish.isLight ? gray(0.14, 0.85) : gray(0.94, 0.78)
        let engraved = finish.isLight ? gray(1, 0.5) : gray(0, 0.6)
        func label(_ s: String, _ c: CGPoint, _ size: CGFloat = 6, kern: CGFloat = 0.7) {
            Materials.text(s, in: ctx, center: CGPoint(x: c.x, y: c.y - 0.6), size: size, weight: .semibold,
                           color: engraved, font: "AvenirNext-DemiBold", kern: kern)
            Materials.text(s, in: ctx, center: c, size: size, weight: .semibold, color: ink,
                           font: "AvenirNext-DemiBold", kern: kern)
        }

        drawDustCover(ctx)

        // Pieds réglables : bague métal et semelle de caoutchouc, visibles sous la façade.
        for x in [CGFloat(52), 408] {
            let ring = CGRect(x: x - 23, y: 6, width: 46, height: 12)
            clipped(ctx, Materials.roundedRect(ring, 3)) {
                let g = cylinder(p.platter)
                Materials.linear(ctx, g.0, g.1, from: CGPoint(x: ring.minX, y: 0), to: CGPoint(x: ring.maxX, y: 0))
            }
            ctx.setFillColor(gray(0.07))
            ctx.addPath(Materials.roundedRect(CGRect(x: x - 20, y: 2, width: 40, height: 5), 2))
            ctx.fillPath()
        }

        // Socle : façade (l'épaisseur) puis dessus, avec un chanfrein.
        let outer = CGRect(x: 8, y: 12, width: 444, height: 320)
        let top = CGRect(x: 8, y: 30, width: 444, height: 302)
        clipped(ctx, Materials.roundedRect(outer, 15)) {
            Materials.fill(ctx, outer, finish: finish, seed: 11)
            ctx.setFillColor(gray(0, finish.isLight ? 0.2 : 0.42))
            ctx.fill(outer)
            // La façade tourne : ses extrémités fuient la lumière.
            Materials.linear(ctx, [gray(1, 0.12), gray(0, 0), gray(0, 0), gray(0, 0.38)], [0, 0.12, 0.86, 1],
                             from: CGPoint(x: 8, y: 0), to: CGPoint(x: 452, y: 0))
        }
        clipped(ctx, Materials.roundedRect(top, 15)) {
            Materials.fill(ctx, top, finish: finish)
            Materials.linear(ctx, [gray(1, 0.05), gray(0, 0), gray(0, 0.18)], [0, 0.4, 1],
                             from: CGPoint(x: 8, y: 332), to: CGPoint(x: 452, y: 30))
        }
        stroke(ctx, Materials.roundedRect(top.insetBy(dx: 0.9, dy: 0.9), 14.2), gray(1, finish.isLight ? 0.75 : 0.22), 1.4)
        stroke(ctx, Materials.roundedRect(outer.insetBy(dx: 0.4, dy: 0.4), 15), gray(0, 0.55), 0.8)
        label("PLATINE", CGPoint(x: 230, y: 21), 9, kern: 5)
        label("COURROIE  33⅓ · 45", CGPoint(x: 340, y: 21), 5.5)

        drawHinges(ctx, px: px, metal: p.platter)
        drawPlatterBase(ctx, px: px, metal: p.platter)

        // Adaptateur 45 tours dans son logement.
        let a = adapterCenter
        recess(ctx, CGPath(ellipseIn: disc(a, 18), transform: nil))
        puck(ctx, px, CGPoint(x: a.x, y: a.y + 1.5), r: 14, h: 3, metal: p.arm)
        let at = CGPoint(x: a.x, y: a.y + 1.5)
        for i in 0..<3 {   // trois bras à ressort découpés
            let w = CGFloat(i) * 2 * .pi / 3 + 0.5
            let slot = CGMutablePath()
            slot.addArc(center: at, radius: 8.5, startAngle: w, endAngle: w + 1.35, clockwise: false)
            stroke(ctx, slot, gray(0.05, 0.85), 2.4)
        }
        ctx.setFillColor(gray(0.04))
        ctx.fillEllipse(in: disc(at, 3.6))
        stroke(ctx, CGPath(ellipseIn: disc(at, 4.2), transform: nil), gray(1, 0.45), 0.7)
        label("45", CGPoint(x: a.x, y: 277), 6)

        // Marche / arrêt : collerette usinée.
        recess(ctx, CGPath(ellipseIn: disc(startCenter, 19.5), transform: nil))
        label("MARCHE·ARRÊT", CGPoint(x: startCenter.x + 4, y: 35.5), 5.5)

        // Touches de vitesse dans leur découpe commune.
        recess(ctx, Materials.roundedRect(CGRect(x: 401, y: 73, width: 48, height: 34), 5))
        label("TOURS / MIN", CGPoint(x: 425, y: 65.5), 5.5)

        // Embase du bras, avec ses deux vis de réglage.
        let pivot = armPivot
        puck(ctx, px, pivot, r: 27, h: 5, metal: (p.fitting, p.fitting, p.fitting + 0.01))
        stroke(ctx, CGPath(ellipseIn: disc(pivot, 21), transform: nil), tone(p.platter, 1.1, 0.8), 1.2)
        for w in [CGFloat(0.65), 3.8] {
            let s = CGPoint(x: pivot.x + cos(w) * 24, y: pivot.y + sin(w) * 24)
            ctx.setFillColor(gray(0.55))
            ctx.fillEllipse(in: disc(s, 1.8))
            ctx.setFillColor(gray(0.08))
            ctx.fillEllipse(in: disc(s, 0.8))
        }

        // Barre de levage : un arc sous le bras, que le levier fait monter.
        let arc = CGMutablePath()
        arc.addArc(center: pivot, radius: 48, startAngle: -.pi / 2 - endAngle - 0.04, endAngle: -.pi / 2 + 0.22, clockwise: false)
        ctx.saveGState()
        shadow(ctx, px, dx: 3, dy: -4, blur: 4, 0.55)
        ctx.setLineCap(.round)
        stroke(ctx, arc, gray(0.06), 7)
        ctx.restoreGState()
        ctx.saveGState()
        ctx.setLineCap(.round)
        stroke(ctx, arc, tone(p.platter, 0.8), 4)
        stroke(ctx, arc, gray(0.1), 2)
        ctx.restoreGState()

        // Antipatinage : molette graduée de 0 à 3.
        let s = antiSkateCenter
        for i in 0...6 {
            let w = CGFloat.pi * (1.15 - CGFloat(i) * 1.3 / 6)
            line(ctx, CGPoint(x: s.x + cos(w) * 13, y: s.y + sin(w) * 13),
                 CGPoint(x: s.x + cos(w) * (i % 2 == 0 ? 16.5 : 15), y: s.y + sin(w) * (i % 2 == 0 ? 16.5 : 15)), ink, 0.7)
            if i % 2 == 0 { label("\(i / 2)", CGPoint(x: s.x + cos(w) * 21, y: s.y + sin(w) * 21), 5.5, kern: 0) }
        }
        puck(ctx, px, s, r: 11, h: 4, metal: p.arm)
        for i in 0..<28 {   // moletage
            let w = CGFloat(i) * .pi / 14
            line(ctx, CGPoint(x: s.x + cos(w) * 8.6, y: s.y + sin(w) * 8.6),
                 CGPoint(x: s.x + cos(w) * 11, y: s.y + sin(w) * 11), gray(0, 0.4), 0.7)
        }
        line(ctx, CGPoint(x: s.x, y: s.y + 1), CGPoint(x: s.x, y: s.y + 9.5), gray(0.05), 2.6)
        line(ctx, CGPoint(x: s.x, y: s.y + 2), CGPoint(x: s.x, y: s.y + 9), Materials.rgb(1, 0.35, 0.2), 1.2)
        label("ANTIPATINAGE", CGPoint(x: s.x, y: 269), 5, kern: 0.3)

        // Relevage : platine du levier et repères haut / bas.
        puck(ctx, px, cueCenter, r: 9, h: 3, metal: (p.fitting + 0.05, p.fitting + 0.05, p.fitting + 0.06))
        label("LEVIER", CGPoint(x: cueCenter.x + 3, y: 199), 5.5)

        drawArmRest(ctx, px: px, metal: p.arm, fitting: p.fitting)
    }

    /// Capot fumé relevé derrière la platine, tenu par les deux charnières.
    private static func drawDustCover(_ ctx: CGContext) {
        let cover = CGMutablePath()
        cover.move(to: CGPoint(x: 16, y: 318))
        cover.addLine(to: CGPoint(x: 25, y: 350))
        cover.addQuadCurve(to: CGPoint(x: 35, y: 358), control: CGPoint(x: 27, y: 358))
        cover.addLine(to: CGPoint(x: 425, y: 358))
        cover.addQuadCurve(to: CGPoint(x: 435, y: 350), control: CGPoint(x: 433, y: 358))
        cover.addLine(to: CGPoint(x: 444, y: 318))
        cover.closeSubpath()
        clipped(ctx, cover) {
            Materials.linear(ctx, [Materials.rgb(0.55, 0.58, 0.62, 0.42), Materials.rgb(0.22, 0.24, 0.27, 0.55)], [0, 1],
                             from: CGPoint(x: 0, y: 358), to: CGPoint(x: 0, y: 328))
            for (x, w) in [(CGFloat(70), CGFloat(46)), (128, 12), (318, 22)] {   // reflets obliques
                ctx.setFillColor(gray(1, 0.11))
                ctx.addLines(between: [CGPoint(x: x, y: 318), CGPoint(x: x + w, y: 318),
                                       CGPoint(x: x + w + 24, y: 358), CGPoint(x: x + 24, y: 358)])
                ctx.fillPath()
            }
        }
        stroke(ctx, cover, gray(0.08, 0.6), 1.6)
        line(ctx, CGPoint(x: 36, y: 356.6), CGPoint(x: 424, y: 356.6), gray(1, 0.75), 1.1)   // arête polie
        line(ctx, CGPoint(x: 33, y: 351), CGPoint(x: 427, y: 351), gray(1, 0.2), 0.8)        // épaisseur du couvercle
        for (a, b) in [(CGPoint(x: 24, y: 320), CGPoint(x: 33, y: 351)), (CGPoint(x: 436, y: 320), CGPoint(x: 427, y: 351))] {
            line(ctx, a, b, gray(1, 0.28), 1)
        }
    }

    private static func drawHinges(_ ctx: CGContext, px: CGFloat, metal: (CGFloat, CGFloat, CGFloat)) {
        for x in [CGFloat(96), 304] {
            // Patte vissée au socle, axe, et patte qui pince le capot.
            let foot = CGRect(x: x - 15, y: 317, width: 30, height: 13)
            ctx.saveGState()
            shadow(ctx, px, dx: 2, dy: -3, blur: 4, 0.6)
            ctx.setFillColor(gray(0.14))
            ctx.addPath(Materials.roundedRect(foot, 2.5))
            ctx.fillPath()
            ctx.restoreGState()
            stroke(ctx, Materials.roundedRect(foot.insetBy(dx: 0.5, dy: 0.5), 2.5), gray(1, 0.18), 0.8)
            for dx in [CGFloat(-9), 9] {
                Materials.screw(ctx, at: CGPoint(x: x + dx, y: 322.5), radius: 2.2, angle: dx * 0.1)
            }
            ctx.setFillColor(gray(0.11))
            ctx.fill(CGRect(x: x - 9, y: 331, width: 18, height: 11))
            stroke(ctx, CGPath(rect: CGRect(x: x - 9, y: 331, width: 18, height: 11), transform: nil), gray(1, 0.16), 0.7)
            let pin = CGRect(x: x - 19, y: 328, width: 38, height: 6)
            clipped(ctx, Materials.roundedRect(pin, 3)) {
                Materials.linear(ctx, [tone(metal, 1.7), tone(metal, 0.85), tone(metal, 0.35)], [0, 0.45, 1],
                                 from: CGPoint(x: 0, y: pin.maxY), to: CGPoint(x: 0, y: pin.minY))
            }
            for dx in [CGFloat(-10), 10] { line(ctx, CGPoint(x: x + dx, y: 328), CGPoint(x: x + dx, y: 334), gray(0, 0.55), 1) }
        }
    }

    /// Tranche du plateau (le dessus tourne, dans son propre calque) et ombre qu'il porte sur le socle.
    private static func drawPlatterBase(_ ctx: CGContext, px: CGFloat, metal: (CGFloat, CGFloat, CGFloat)) {
        let c = platterCenter, R = platterRadius, h: CGFloat = 9
        let low = CGPoint(x: c.x, y: c.y - h)
        ctx.saveGState()
        shadow(ctx, px, dx: 7, dy: -10, blur: 13, 0.72)
        ctx.setFillColor(gray(0.04))
        ctx.fillEllipse(in: disc(low, R + 0.5))
        ctx.restoreGState()
        let side = CGMutablePath()
        side.addEllipse(in: disc(low, R))
        side.addRect(CGRect(x: c.x - R, y: c.y - h, width: R * 2, height: h))
        side.addEllipse(in: disc(c, R))
        clipped(ctx, side) {
            let g = cylinder(metal)
            Materials.linear(ctx, g.0, g.1, from: CGPoint(x: c.x - R, y: 0), to: CGPoint(x: c.x + R, y: 0))
        }
        for (dy, color) in [(CGFloat(3.2), gray(0, 0.45)), (4.4, gray(1, 0.3))] {   // gorge tournée dans la tranche
            let groove = CGMutablePath()
            groove.addArc(center: CGPoint(x: c.x, y: c.y - dy), radius: R, startAngle: .pi, endAngle: 0, clockwise: false)
            stroke(ctx, groove, color, 1.1)
        }
    }

    /// Repose-bras : colonne, fourche caoutchoutée sous le tube et verrou ouvert.
    private static func drawArmRest(_ ctx: CGContext, px: CGFloat, metal: (CGFloat, CGFloat, CGFloat), fitting: CGFloat) {
        let r = restPoint
        puck(ctx, px, CGPoint(x: r.x, y: r.y - 1), r: 10.5, h: 6, metal: (fitting + 0.03, fitting + 0.03, fitting + 0.04))
        let saddle = CGRect(x: r.x - 9, y: r.y - 4.5, width: 18, height: 9)
        clipped(ctx, Materials.roundedRect(saddle, 2.5)) {
            Materials.linear(ctx, [tone(metal, 1.5), tone(metal, 0.75)], [0, 1],
                             from: CGPoint(x: 0, y: saddle.maxY), to: CGPoint(x: 0, y: saddle.minY))
        }
        for dx in [CGFloat(-6.4), 6.4] {   // les deux dents de la fourche
            let tooth = CGRect(x: r.x + dx - 2.2, y: r.y - 6.5, width: 4.4, height: 13)
            ctx.setFillColor(gray(0.08))
            ctx.addPath(Materials.roundedRect(tooth, 2))
            ctx.fillPath()
            line(ctx, CGPoint(x: tooth.minX + 1, y: tooth.minY + 2), CGPoint(x: tooth.minX + 1, y: tooth.maxY - 2), gray(1, 0.3), 0.8)
        }
        ctx.saveGState()
        ctx.setLineCap(.round)
        line(ctx, CGPoint(x: r.x + 9, y: r.y), CGPoint(x: r.x + 17, y: r.y + 7), tone(metal, 0.5), 3.4)
        line(ctx, CGPoint(x: r.x + 9, y: r.y + 0.6), CGPoint(x: r.x + 17, y: r.y + 7.6), tone(metal, 1.5), 1.2)
        ctx.restoreGState()
    }

    private static func drawSpindle(_ ctx: CGContext, px: CGFloat) {
        // Dessiné dans un carré de 24 décalé de (4, −4) : l'axe est en (8, 16).
        let base = CGPoint(x: 8, y: 16)
        ctx.saveGState()
        shadow(ctx, px, dx: 1.8, dy: -2.2, blur: 2, 0.65)
        ctx.setFillColor(gray(0.35))
        ctx.fillEllipse(in: disc(base, 3.6))
        ctx.restoreGState()
        clipped(ctx, CGPath(ellipseIn: disc(base, 3.6), transform: nil)) {
            Materials.radial(ctx, [gray(1), gray(0.72), gray(0.35)], [0, 0.55, 1],
                             center: CGPoint(x: base.x - 1.2, y: base.y + 1.2), radius: 5)
        }
    }

    private static func drawLever(_ ctx: CGContext, finish: DeviceFinish) {
        // Repère 14 × 32 : axe en (7, 28), pommeau vers l'avant.
        let p = Palette.of(finish)
        ctx.setLineCap(.round)
        line(ctx, CGPoint(x: 7, y: 28), CGPoint(x: 7, y: 8), tone(p.arm, 0.55), 4)
        line(ctx, CGPoint(x: 6.2, y: 28), CGPoint(x: 6.2, y: 8), tone(p.arm, 1.6), 1.4)
        clipped(ctx, CGPath(ellipseIn: disc(CGPoint(x: 7, y: 7), 5.5), transform: nil)) {
            Materials.radial(ctx, [gray(0.45), gray(0.14), gray(0.05)], [0, 0.55, 1], center: CGPoint(x: 5, y: 9), radius: 8)
        }
        clipped(ctx, CGPath(ellipseIn: disc(CGPoint(x: 7, y: 28), 3.5), transform: nil)) {
            Materials.linear(ctx, [tone(p.arm, 1.7), tone(p.arm, 0.5)], [0, 1], from: CGPoint(x: 4, y: 31), to: CGPoint(x: 10, y: 25))
        }
    }

    // MARK: - Boutons (redessinés seulement quand leur état change)

    private func drawButtons() {
        guard k > 0.05 else { return }
        let p = Palette.of(finish), playing = self.playing
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        startButton.contents = gridImage(CGSize(width: 36, height: 36)) { ctx, px in
            let c = CGPoint(x: 18, y: 19)
            Self.puck(ctx, px, c, r: 15, h: playing ? 2 : 4, metal: p.arm)
            for i in 0..<44 {
                let w = CGFloat(i) * .pi / 22
                Self.line(ctx, CGPoint(x: c.x + cos(w) * 12.4, y: c.y + sin(w) * 12.4),
                          CGPoint(x: c.x + cos(w) * 15, y: c.y + sin(w) * 15), Self.gray(0, 0.32), 0.7)
            }
            Self.clipped(ctx, CGPath(ellipseIn: Self.disc(c, 11), transform: nil)) {
                Materials.linear(ctx, [Self.tone(p.arm, 0.75), Self.tone(p.arm, 1.5)], [0, 1],
                                 from: CGPoint(x: 10, y: 27), to: CGPoint(x: 26, y: 11))
            }
            // Voyant de marche au centre.
            ctx.saveGState()
            if playing { ctx.setShadow(offset: .zero, blur: 5 * px, color: Materials.rgb(0.35, 1, 0.45, 0.95)) }
            ctx.setFillColor(playing ? Materials.rgb(0.45, 1, 0.55) : Materials.rgb(0.1, 0.2, 0.12))
            ctx.fillEllipse(in: Self.disc(c, 2.6))
            ctx.restoreGState()
        }
        for (i, b) in speedButtons.enumerated() {
            let on = (rpm > 40) == (i == 1)
            let text = i == 0 ? "33" : "45"
            b.contents = gridImage(CGSize(width: 20, height: 30)) { ctx, px in
                // Une touche enfoncée descend dans la découpe : flanc plus court, face plus sombre.
                let lift: CGFloat = on ? 1 : 3.5
                let face = CGRect(x: 1.5, y: 1.5 + lift, width: 17, height: 24)
                ctx.saveGState()
                Self.shadow(ctx, px, dx: 1, dy: -lift * 0.6, blur: lift + 1, 0.6)
                ctx.setFillColor(Self.tone(p.arm, 0.42))
                ctx.addPath(Materials.roundedRect(face.offsetBy(dx: 0, dy: -lift), 3))
                ctx.fillPath()
                ctx.restoreGState()
                Self.clipped(ctx, Materials.roundedRect(face, 3)) {
                    Materials.linear(ctx, on ? [Self.tone(p.arm, 0.72), Self.tone(p.arm, 1.02)]
                                             : [Self.tone(p.arm, 1.45), Self.tone(p.arm, 0.8)], [0, 1],
                                     from: CGPoint(x: 0, y: face.maxY), to: CGPoint(x: 0, y: face.minY))
                }
                Self.stroke(ctx, Materials.roundedRect(face.insetBy(dx: 0.4, dy: 0.4), 2.8), Self.gray(1, on ? 0.18 : 0.45), 0.7)
                let dark = p.arm.0 > 0.5
                Materials.text(text, in: ctx, center: CGPoint(x: 10, y: face.minY + 8), size: 8.5, weight: .bold,
                               color: dark ? Self.gray(0.08) : Self.gray(0.94), font: "AvenirNext-DemiBold")
                ctx.saveGState()
                if on { ctx.setShadow(offset: .zero, blur: 4 * px, color: Materials.rgb(1, 0.45, 0.1, 1)) }
                ctx.setFillColor(on ? Materials.rgb(1, 0.6, 0.15) : Materials.rgb(0.22, 0.12, 0.08))
                ctx.addPath(Materials.roundedRect(CGRect(x: 5, y: face.maxY - 6.5, width: 10, height: 3), 1.5))
                ctx.fillPath()
                ctx.restoreGState()
            }
        }
        CATransaction.commit()
    }

    /// Sillons du reflet : opaques et translucides en alternance, de l'étiquette au bord.
    private static func grooveMask(size: CGFloat, outer: CGFloat, scale: CGFloat) -> CGImage? {
        Materials.image(CGSize(width: size, height: size), scale: scale) { ctx in
            var r = SeededRandom(seed: 7)
            var radius = outer
            while radius > outer * 0.37 {
                ctx.setStrokeColor(gray(1, 0.45 + 0.55 * CGFloat(r.next())))
                ctx.setLineWidth(1.1)
                ctx.strokeEllipse(in: CGRect(x: size / 2 - radius, y: size / 2 - radius, width: radius * 2, height: radius * 2))
                radius -= 1.05
            }
        }
    }

    // MARK: - Bras (image unique, dans son propre repère)

    /// Cadre de l'image du bras autour du pivot (unités de grille).
    private static let armBox = CGRect(x: -34, y: -(armLength + 10), width: 80, height: armLength + 66)

    private func drawArm() {
        let frame = Self.armBox, k = self.k, p = Palette.of(finish)
        armBody.contents = gridImage(frame.size) { ctx, px in
            ctx.translateBy(x: -frame.minX, y: -frame.minY)
            Self.drawTonearm(ctx, px: px, palette: p)
        }
        // Le point d'ancrage du calque est le pivot : le bras pivote et grossit autour de lui.
        armBody.bounds = CGRect(x: 0, y: 0, width: frame.width * k, height: frame.height * k)
        armBody.anchorPoint = CGPoint(x: -frame.minX / frame.width, y: -frame.minY / frame.height)
        armBody.position = CGPoint(x: 0.5, y: 0.5)
    }

    /// Cylindre couché le long du bras (axe vertical) : reflet à gauche.
    private static func barrel(_ ctx: CGContext, _ rect: CGRect, _ metal: (CGFloat, CGFloat, CGFloat), corner: CGFloat) {
        clipped(ctx, Materials.roundedRect(rect, corner)) {
            let g = cylinder(metal)
            Materials.linear(ctx, g.0, g.1, from: CGPoint(x: rect.minX, y: 0), to: CGPoint(x: rect.maxX, y: 0))
        }
    }

    private static func drawTonearm(_ ctx: CGContext, px: CGFloat, palette p: Palette) {
        let black = (p.fitting, p.fitting, p.fitting + 0.01)

        // Tige arrière.
        barrel(ctx, CGRect(x: -3, y: 2, width: 6, height: 52), p.arm, corner: 1.5)
        // Bague de force d'appui : noire, graduée, devant le contrepoids.
        let dial = CGRect(x: -13.5, y: 19, width: 27, height: 10)
        barrel(ctx, dial, black, corner: 2)
        for i in 0...10 {
            let x = -11 + CGFloat(i) * 2.2
            line(ctx, CGPoint(x: x, y: dial.minY), CGPoint(x: x, y: dial.minY + (i % 5 == 0 ? 3.4 : 2)), gray(0.95), 0.6)
        }
        for (i, x) in [CGFloat(-10), 0, 10].enumerated() {
            Materials.text("\(i)", in: ctx, center: CGPoint(x: x, y: dial.minY + 6.6), size: 5, weight: .bold, color: gray(0.97))
        }
        // Contrepoids : masse tournée, filetée à l'arrière.
        barrel(ctx, CGRect(x: -12.5, y: 29.5, width: 25, height: 22), p.arm, corner: 3)
        for y in [CGFloat(33), 46, 48.5] {
            line(ctx, CGPoint(x: -12.5, y: y), CGPoint(x: 12.5, y: y), gray(0, 0.4), 0.8)
            line(ctx, CGPoint(x: -12.5, y: y - 0.9), CGPoint(x: 12.5, y: y - 0.9), gray(1, 0.3), 0.6)
        }
        line(ctx, CGPoint(x: 0, y: 20), CGPoint(x: 0, y: 23), Materials.rgb(1, 0.35, 0.2), 1.4)   // repère fixe

        // Tube en S : trois passes pour le volume.
        let c = tubeCurve
        let tube = CGMutablePath()
        tube.move(to: c.p0)
        tube.addCurve(to: c.p3, control1: c.c1, control2: c.c2)
        ctx.saveGState()
        ctx.setLineCap(.butt)
        stroke(ctx, tube, tone(p.arm, 0.4), 6.2)
        stroke(ctx, tube, tone(p.arm, 0.9), 4.6)
        ctx.translateBy(x: -0.9, y: 0)
        stroke(ctx, tube, tone(p.arm, 1.75), 1.5)
        ctx.restoreGState()

        // Porte-cellule démontable, dans son propre repère (bague en 0, vers −y).
        ctx.saveGState()
        ctx.translateBy(x: c.p3.x, y: c.p3.y)
        ctx.rotate(by: headOffset)
        let L = headLength
        // Levier de doigt : crochet recourbé sur le côté extérieur.
        let finger = CGMutablePath()
        finger.move(to: CGPoint(x: 5, y: -12))
        finger.addQuadCurve(to: CGPoint(x: 16, y: -7), control: CGPoint(x: 14, y: -13))
        ctx.saveGState()
        ctx.setLineCap(.round)
        stroke(ctx, finger, tone(p.arm, 0.45), 3)
        stroke(ctx, finger, tone(p.arm, 1.6), 1.2)
        ctx.restoreGState()
        // Cellule : sa couleur dépasse à l'avant et sur les côtés ; le diamant est à la pointe.
        let nose = CGMutablePath()
        nose.addLines(between: [CGPoint(x: -6, y: -13), CGPoint(x: 6, y: -13), CGPoint(x: 5, y: -L + 2),
                                CGPoint(x: 2, y: -L - 1), CGPoint(x: -2, y: -L - 1), CGPoint(x: -5, y: -L + 2)])
        nose.closeSubpath()
        clipped(ctx, nose) {
            Materials.linear(ctx, [tone(p.cartridge, 1.35), tone(p.cartridge, 1), tone(p.cartridge, 0.6)], [0, 0.5, 1],
                             from: CGPoint(x: -6, y: 0), to: CGPoint(x: 6, y: 0))
        }
        ctx.setFillColor(gray(0.95))
        ctx.fillEllipse(in: disc(CGPoint(x: 0, y: -L), 1.1))
        // Coque : plaque effilée, deux vis fendues dans leurs lumières.
        let shell = CGMutablePath()
        shell.addLines(between: [CGPoint(x: -4.4, y: -2), CGPoint(x: 4.4, y: -2), CGPoint(x: 7, y: -19),
                                 CGPoint(x: 4.5, y: -21.5), CGPoint(x: -4.5, y: -21.5), CGPoint(x: -7, y: -19)])
        shell.closeSubpath()
        clipped(ctx, shell) {
            Materials.linear(ctx, [tone(black, 2.0), tone(black, 1.15), tone(black, 0.6)], [0, 0.45, 1],
                             from: CGPoint(x: -7, y: 0), to: CGPoint(x: 7, y: 0))
        }
        stroke(ctx, shell, gray(1, 0.4), 0.6)
        for x in [CGFloat(-3), 3] {
            line(ctx, CGPoint(x: x, y: -11), CGPoint(x: x, y: -18), gray(0, 0.65), 1.8)
            Materials.screw(ctx, at: CGPoint(x: x, y: -16), radius: 1.9, angle: x * 0.4)
        }
        // Bague de serrage et les quatre fils de la cellule.
        for (i, color) in [Materials.rgb(0.9, 0.15, 0.1), Materials.rgb(0.95, 0.95, 0.95),
                           Materials.rgb(0.15, 0.6, 0.25), Materials.rgb(0.15, 0.35, 0.85)].enumerated() {
            line(ctx, CGPoint(x: -2.4 + CGFloat(i) * 1.6, y: -4), CGPoint(x: -3 + CGFloat(i) * 2, y: -10), color, 0.7)
        }
        barrel(ctx, CGRect(x: -4.8, y: -3, width: 9.6, height: 9), p.arm, corner: 1.5)
        for y in [CGFloat(0), 1.6, 3.2] { line(ctx, CGPoint(x: -4.8, y: y), CGPoint(x: 4.8, y: y), gray(0, 0.4), 0.6) }
        ctx.restoreGState()

        // Manchon amortisseur près du pivot.
        barrel(ctx, CGRect(x: -4.6, y: -46, width: 8.4, height: 22), black, corner: 2)

        // Cardan : anneau, deux roulements, chape.
        ctx.saveGState()
        shadow(ctx, px, dx: 2, dy: -3, blur: 4, 0.5)
        stroke(ctx, CGPath(ellipseIn: disc(.zero, 13.5), transform: nil), tone(p.arm, 0.55), 5.5)
        ctx.restoreGState()
        stroke(ctx, CGPath(ellipseIn: disc(.zero, 14), transform: nil), tone(p.arm, 1.15), 2.6)
        stroke(ctx, CGPath(ellipseIn: disc(CGPoint(x: -0.6, y: 0.6), 14.6), transform: nil), tone(p.arm, 1.7, 0.8), 0.8)
        for x in [CGFloat(-13.5), 13.5] {
            clipped(ctx, CGPath(ellipseIn: disc(CGPoint(x: x, y: 0), 3.6), transform: nil)) {
                Materials.radial(ctx, [gray(0.95), gray(0.3)], [0, 1], center: CGPoint(x: x - 1, y: 1), radius: 4.5)
            }
            line(ctx, CGPoint(x: x - 1.6, y: -0.8), CGPoint(x: x + 1.6, y: 0.8), gray(0.1), 0.9)
        }
        barrel(ctx, CGRect(x: -6.5, y: -9.5, width: 13, height: 19), p.arm, corner: 4)
        clipped(ctx, CGPath(ellipseIn: disc(.zero, 4), transform: nil)) {
            Materials.radial(ctx, [tone(p.arm, 1.8), tone(p.arm, 0.5)], [0, 1], center: CGPoint(x: -1.3, y: 1.3), radius: 6)
        }
    }

    // MARK: - Plateau qui tourne

    private func renderRecord() {
        guard k > 0.05 else { return }
        let hasRecord = trackID != nil
        let key = "\(drawnKey)-\(hasRecord)"                // une nouvelle pochette vide aussi recordKey
        guard key != recordKey else { return }
        recordKey = key
        let p = Palette.of(finish), k = self.k
        let view = PlatterDisc(artwork: artwork, hasRecord: hasRecord,
                               platterSize: Self.platterRadius * 2 * k, matSize: Self.matRadius * 2 * k,
                               discSize: Self.recordRadius * 2 * k,
                               metal: Color(cgColor: Self.tone(p.platter, 1)), mat: Color(cgColor: Self.tone(p.mat, 1)))
        let renderer = ImageRenderer(content: view)
        renderer.scale = screenScale
        // Nouvelle étiquette en fondu (la pochette arrive souvent un instant après le titre).
        if record.contents != nil {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.45
            record.add(fade, forKey: "label")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        record.contents = renderer.cgImage
        sheen.isHidden = !hasRecord
        CATransaction.commit()
        if record.animation(forKey: "spin") == nil { installSpin(keepAngle: false) }
    }

    // MARK: - Rotation du plateau

    private var currentDiscAngle: CGFloat {
        (record.presentation()?.value(forKeyPath: "transform.rotation.z") as? CGFloat) ?? 0
    }

    private func installSpin(keepAngle: Bool) {
        let start = keepAngle ? currentDiscAngle : 0
        let speed = record.speed
        record.removeAnimation(forKey: "spin")
        record.setAffineTransform(CGAffineTransform(rotationAngle: start))
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = start
        spin.toValue = start - 2 * .pi           // sens des aiguilles d'une montre, vu de dessus
        spin.duration = 60 / max(rpm, 1)
        spin.repeatCount = .infinity
        spin.isRemovedOnCompletion = false
        record.timeOffset = 0
        record.beginTime = 0
        record.speed = 1
        record.add(spin, forKey: "spin")

        setSpeed(Motion.reduced ? 0 : (keepAngle ? speed : (playing ? 1 : 0)))
    }

    /// Change la vitesse sans saut : le disque repart exactement de l'angle où il est.
    private func setSpeed(_ speed: Float) {
        let now = record.convertTime(CACurrentMediaTime(), from: nil)
        record.timeOffset = now
        record.beginTime = CACurrentMediaTime()
        record.speed = speed
    }

    private func rampPlatter(to target: Float, duration: TimeInterval) {
        rampTimer?.invalidate()
        if Motion.reduced { setSpeed(0); return }        // « Réduire les animations »
        let start = record.speed
        let began = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            let p = min(1, (CACurrentMediaTime() - began) / duration)
            // Démarrage : la courroie patine un peu puis accroche. Arrêt : frottement, ralentissement régulier.
            let eased = Float(target > start ? p * p * (3 - 2 * p) : 1 - pow(1 - p, 2))
            self.setSpeed(start + (target - start) * eased)
            if p >= 1 { t.invalidate(); self.rampTimer = nil }
        }
        RunLoop.main.add(timer, forMode: .common)
        rampTimer = timer
    }

    // MARK: - Bras

    private func setArm(_ angle: CGFloat, duration: TimeInterval, timing: CAMediaTimingFunctionName = .easeInEaseOut) {
        let from = (armRoot.presentation()?.value(forKeyPath: "transform.rotation.z") as? CGFloat) ?? -armAngle
        armAngle = angle
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        armRoot.setAffineTransform(CGAffineTransform(rotationAngle: -angle))
        CATransaction.commit()
        guard duration > 0, !Motion.reduced else { return }
        let a = CABasicAnimation(keyPath: "transform.rotation.z")
        a.fromValue = from
        a.toValue = -angle
        a.duration = duration
        a.timingFunction = CAMediaTimingFunction(name: timing)
        armRoot.add(a, forKey: "move")
    }

    private func setCueLever(up: Bool) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.18)
        // Levé : le levier bascule vers l'extérieur et, redressé vers nous, paraît plus court.
        cueLever.setAffineTransform(up ? CGAffineTransform(rotationAngle: 0.6).scaledBy(x: 1, y: 0.82) : .identity)
        CATransaction.commit()
    }

    /// Ombre portée du bras : près de lui quand il est posé, loin quand il est levé.
    private func setArmShadow(lifted: Bool) {
        armRoot.shadowOffset = lifted ? CGSize(width: 7 * k, height: -10 * k) : CGSize(width: 3 * k, height: -4 * k)
        armRoot.shadowRadius = (lifted ? 5 : 2.5) * k
        armRoot.shadowOpacity = lifted ? 0.4 : 0.55
    }

    /// Lever le bras : l'ombre s'éloigne, le bras grossit à peine (il se rapproche de nous).
    private func liftArm() {
        armLifted = true
        stopWobble()
        setCueLever(up: true)
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        setArmShadow(lifted: true)
        armBody.setAffineTransform(CGAffineTransform(scaleX: 1.012, y: 1.012))
        CATransaction.commit()
    }

    /// Descente amortie (lève-bras à huile) : lente, sans rebond.
    private func lowerArm() {
        armLifted = false
        setCueLever(up: false)
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.9)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0, 0.1, 1))
        setArmShadow(lifted: false)
        armBody.setAffineTransform(.identity)
        CATransaction.commit()
        if playing {
            // Le diamant touche le disque un peu avant la fin de la descente.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) {
                if self.playing && !self.armLifted && self.window?.isVisible == true { UISound.play(.needleDrop) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { if self.playing && !self.armLifted { self.startWobble() } }
        }
    }

    /// Séquence du lève-bras : lever, déplacer, poser.
    private func cueArm(to angle: CGFloat, lowerAfter: Bool) {
        liftArm()
        let travel = max(0.35, Double(abs(angle - armAngle)) * 2.2)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            self.setArm(angle, duration: travel)
            if lowerAfter {
                DispatchQueue.main.asyncAfter(deadline: .now() + travel + 0.1) {
                    if self.playing && !self.isDraggingArm { self.lowerArm() }
                }
            }
        }
    }

    private func parkArm() {
        stopCreep()
        liftArm()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let travel = max(0.4, Double(self.armAngle) * 2.2)
            self.setArm(0, duration: travel)
            // Arrivé sur son support, le bras y repose : son ombre revient sous lui.
            DispatchQueue.main.asyncAfter(deadline: .now() + travel) {
                guard self.armAngle == 0 else { return }
                CATransaction.begin()
                CATransaction.setAnimationDuration(0.3)
                self.setArmShadow(lifted: false)
                self.armBody.setAffineTransform(.identity)
                CATransaction.commit()
            }
        }
    }

    /// Pendant la lecture, le bras avance doucement vers le centre au fil du morceau.
    private func startCreep() {
        creepTimer?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, self.playing, !self.armLifted, !self.isDraggingArm else { return }
            let d = self.duration()
            guard d > 0 else { return }
            self.setArm(self.angle(for: self.currentPosition() / d), duration: 1, timing: .linear)
        }
        RunLoop.main.add(t, forMode: .common)
        creepTimer = t
    }

    private func stopCreep() {
        creepTimer?.invalidate()
        creepTimer = nil
    }

    /// Disque légèrement voilé : le bras monte et descend d'un poil à chaque tour.
    private func startWobble() {
        guard !Motion.reduced else { return }
        let wobble = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        wobble.values = [0, 0.004, 0, -0.004, 0]
        wobble.keyTimes = [0, 0.25, 0.5, 0.75, 1]
        wobble.duration = 60 / max(rpm, 1)
        wobble.repeatCount = .infinity
        wobble.calculationMode = .cubic
        armWobble.add(wobble, forKey: "wobble")
    }

    private func stopWobble() { armWobble.removeAnimation(forKey: "wobble") }

    // MARK: - Souris

    private var isDraggingArm: Bool { if case .arm = drag { return true } else { return false } }

    private enum Hit { case disc, arm, start, speed(Int), cue, none }

    private func hit(_ p: CGPoint) -> Hit {
        guard k > 0.05 else { return .none }
        let q = CGPoint(x: p.x / k, y: p.y / k)                          // en unités de grille
        if hypot(q.x - Self.startCenter.x, q.y - Self.startCenter.y) < 19 { return .start }
        for (i, c) in Self.speedCenters.enumerated() where abs(q.x - c.x) <= 12 && abs(q.y - c.y) <= 16 { return .speed(i) }
        if abs(q.x - Self.cueCenter.x - 4) < 15 && q.y > Self.cueCenter.y - 30 && q.y < Self.cueCenter.y + 10 { return .cue }
        // Le bras (tube, porte-cellule, contrepoids) est prioritaire sur le disque.
        let turn = CGAffineTransform(translationX: Self.armPivot.x, y: Self.armPivot.y).rotated(by: -armAngle)
        let path = ([CGPoint(x: 0, y: 50)] + Self.armPath).map { $0.applying(turn) }
        for (a, b) in zip(path, path.dropFirst()) where distance(from: q, toSegment: a, b) < 12 { return .arm }
        if hypot(q.x - Self.platterCenter.x, q.y - Self.platterCenter.y) <= Self.matRadius { return .disc }
        return .none
    }

    /// Angle du bras qui passerait par le curseur.
    private func pointerAngle(_ p: CGPoint) -> CGFloat {
        let pivot = pt(Self.armPivot)
        return atan2(-(p.x - pivot.x), -(p.y - pivot.y))
    }

    private func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let ab = CGPoint(x: b.x - a.x, y: b.y - a.y)
        let t = max(0, min(1, ((p.x - a.x) * ab.x + (p.y - a.y) * ab.y) / max(ab.x * ab.x + ab.y * ab.y, 0.001)))
        return hypot(p.x - (a.x + t * ab.x), p.y - (a.y + t * ab.y))
    }

    override func cursorUpdate(with event: NSEvent) { updateCursor(convert(event.locationInWindow, from: nil)) }
    override func mouseMoved(with event: NSEvent) { updateCursor(convert(event.locationInWindow, from: nil)) }

    private func updateCursor(_ p: CGPoint) {
        switch hit(p) {
        case .disc: NSCursor.openHand.set()
        case .arm, .start, .speed, .cue: NSCursor.pointingHand.set()
        case .none: NSCursor.arrow.set()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        switch hit(p) {
        case .start:
            press(startButton)
            onPlayPause?()
        case .speed(let i):
            press(speedButtons[i])
            onSetRPM?(i == 0 ? 33.3 : 45)
        case .cue:
            onPlayPause?()      // lève-bras : lever = pause, baisser = lecture
        case .arm:
            // On garde l'écart avec l'endroit saisi : le bras ne saute pas sous la main.
            let grab = pointerAngle(p) - armAngle
            drag = .arm(grab: abs(grab) < 0.12 ? grab : 0)
            stopCreep()
            liftArm()
            NSCursor.closedHand.set()
        case .disc:
            // Main sur le disque : il s'arrête sous les doigts (la poulie continue, la courroie patine).
            let angle = currentDiscAngle
            rampTimer?.invalidate()
            record.removeAnimation(forKey: "spin")
            record.speed = 1
            record.timeOffset = 0
            record.beginTime = 0
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            record.setAffineTransform(CGAffineTransform(rotationAngle: angle))
            CATransaction.commit()
            let c = pt(Self.platterCenter)
            let a = atan2(p.y - c.y, p.x - c.x)
            drag = .disc(discAngle: angle, total: 0, last: a)
            NSCursor.closedHand.set()
        case .none:
            break
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        switch drag {
        case .disc(let discAngle, var total, let last):
            let c = pt(Self.platterCenter)
            let a = atan2(p.y - c.y, p.x - c.x)
            var delta = a - last
            if delta > .pi { delta -= 2 * .pi }
            if delta < -.pi { delta += 2 * .pi }
            total += delta
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            record.setAffineTransform(CGAffineTransform(rotationAngle: discAngle + total))
            CATransaction.commit()
            drag = .disc(discAngle: discAngle, total: total, last: a)
        case .arm(let grab):
            setArm(min(max(pointerAngle(p) - grab, 0), Self.endAngle + 0.04), duration: 0)
        case .none:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { drag = .none; updateCursor(convert(event.locationInWindow, from: nil)) }
        switch drag {
        case .disc(_, let total, _):
            // Disque tourné à la main : sens horaire = avance. Un tour = la durée d'un tour à cette vitesse.
            let seconds = Double(-total) / (2 * .pi) * (60 / rpm)
            if abs(seconds) > 0.2, duration() > 0 {
                onSeek?(min(max(currentPosition() + seconds, 0), duration()))
            }
            installSpin(keepAngle: true)
            setSpeed(0)
            if playing { rampPlatter(to: 1, duration: 0.45) }
        case .arm:
            if armAngle < Self.leadInAngle - 0.03 {
                // Bras reposé sur son support : pause.
                setArm(0, duration: 0.3)
                setArmShadow(lifted: false)
                armBody.setAffineTransform(.identity)
                if playing { onPlayPause?() }
            } else {
                let p = Double((armAngle - Self.leadInAngle) / (Self.endAngle - Self.leadInAngle))
                let target = min(max(p, 0), 1)
                if duration() > 0 { onSeek?(target * duration()) }
                if playing {
                    lowerArm()
                    startCreep()
                } else {
                    onPlayPause?()   // poser le bras sur le disque lance la lecture
                }
            }
        case .none:
            break
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let c = pt(Self.platterCenter)
        guard hypot(p.x - c.x, p.y - c.y) <= Self.matRadius * k, duration() > 0 else { return }
        scrollAccumulator += event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 0.08 : 1)
        scrollWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.onSeek?(min(max(self.currentPosition() - Double(self.scrollAccumulator), 0), self.duration()))
            self.scrollAccumulator = 0
        }
        scrollWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func press(_ button: CALayer) {
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.08)
        button.opacity = 0.75
        button.setAffineTransform(CGAffineTransform(scaleX: 0.92, y: 0.92))
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            button.opacity = 1
            button.setAffineTransform(.identity)
        }
    }
}

/// Dessus du plateau, couvre-plateau et disque : l'image qui tourne.
/// Aucune lumière dirigée ici (elle tournerait avec) : les reflets sont des calques fixes.
struct PlatterDisc: View {
    var artwork: NSImage?
    var hasRecord: Bool
    var platterSize: CGFloat
    var matSize: CGFloat
    var discSize: CGFloat
    var metal: Color
    var mat: Color

    var body: some View {
        ZStack {
            Circle().fill(metal)
            Circle().stroke(Color.black.opacity(0.35), lineWidth: 0.8).frame(width: matSize + 1.6, height: matSize + 1.6)
            // Couvre-plateau : grain du feutre ou du liège, et deux nervures tournées.
            Canvas { ctx, size in
                let r = size.width / 2
                func ring(_ radius: CGFloat) -> Path {
                    Path(ellipseIn: CGRect(x: r - radius, y: r - radius, width: radius * 2, height: radius * 2))
                }
                ctx.fill(ring(r), with: .color(mat))
                var random = SeededRandom(seed: 5)
                for _ in 0..<Int(r * r * 0.4) {
                    let a = random.next() * 2 * .pi, d = r * 0.995 * random.next().squareRoot()
                    let light = random.next() < 0.5
                    ctx.fill(Path(CGRect(x: r + cos(a) * d, y: r + sin(a) * d, width: 1, height: 1)),
                             with: .color((light ? Color.white : .black).opacity(0.06 + 0.2 * random.next())))
                }
                ctx.stroke(ring(r - 1), with: .color(.black.opacity(0.3)), lineWidth: 1)
                for f in [0.62, 0.36] { ctx.stroke(ring(r * f), with: .color(.black.opacity(0.28)), lineWidth: 1.4) }
            }
            .frame(width: matSize, height: matSize)
            if hasRecord {
                Circle().fill(Color.black.opacity(0.55)).frame(width: discSize + 2.6, height: discSize + 2.6)
                VinylDisc(artwork: artwork, size: discSize)
            } else {
                // Sans morceau, pas de disque : on voit tout le couvre-plateau et sa marque.
                Text("PLATINE").font(.custom("AvenirNext-DemiBold", size: matSize * 0.042)).tracking(matSize * 0.018)
                    .foregroundStyle(Color.white.opacity(0.42)).offset(y: -matSize * 0.13)
            }
        }
        .frame(width: platterSize, height: platterSize)
    }
}

/// La platine dans une vue SwiftUI.
struct TurntableRepresentable: NSViewRepresentable {
    @ObservedObject var music = MusicController.shared
    @ObservedObject var prefs = Prefs.shared

    func makeNSView(context: Context) -> TurntableView {
        let v = TurntableView()
        v.onPlayPause = { MusicController.shared.playPause() }
        v.onSeek = { MusicController.shared.seek(to: $0) }
        v.onSetRPM = { Prefs.shared.desktopSpinRPM = $0 }
        v.currentPosition = { MusicController.shared.currentPosition }
        v.duration = { MusicController.shared.track?.duration ?? 0 }
        return v
    }

    func updateNSView(_ view: TurntableView, context: Context) {
        view.update(artwork: music.artwork, playing: music.isPlaying, progress: music.progress,
                    trackID: music.track?.id, rpm: prefs.desktopSpinRPM, finish: prefs.deviceFinish)
    }
}

#if PLATINE_DEMO
/// Points de la platine en coordonnées d'écran (outil de tournage).
extension TurntableView {
    struct DemoPoints { let center: CGPoint; let discRadius: CGFloat; let armTip: CGPoint; let leadIn: CGPoint; let label: CGPoint }

    var demoPoints: DemoPoints? {
        guard let window else { return nil }
        let k = min(bounds.width / Self.grid.width, bounds.height / Self.grid.height)
        func screen(_ p: CGPoint) -> CGPoint {
            window.convertPoint(toScreen: convert(CGPoint(x: p.x * k, y: p.y * k), to: nil))
        }
        let mid = (Self.leadInAngle * 0.55 + Self.endAngle * 0.45)
        return DemoPoints(center: screen(Self.platterCenter), discRadius: Self.recordRadius * k,
                          armTip: screen(Self.stylus(angle: armAngle)), leadIn: screen(Self.stylus(angle: mid)),
                          label: screen(Self.platterCenter))
    }
}
#endif
