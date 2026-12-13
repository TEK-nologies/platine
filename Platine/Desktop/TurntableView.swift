import AppKit
import SwiftUI

/// Platine vinyle interactive, dessinée en Core Animation, sur le modèle d'une platine à courroie
/// (vue de dessus) : plateau à gauche entraîné par une courroie depuis la poulie du moteur (coin
/// supérieur gauche), bras à droite avec contrepoids derrière le pivot, lève-bras et anti-skating
/// à côté du pivot, support du bras en bas à droite, boutons 33/45 et START dans le coin inférieur gauche.
///
/// Comportement d'une vraie platine :
/// - le bras suit la lecture : il avance du bord (début du morceau) vers l'étiquette (fin) ;
/// - lecture : la poulie tourne, le plateau prend sa vitesse (courroie : départ plus doux qu'un
///   entraînement direct), le bras se lève, vient au-dessus du sillon et descend lentement (lève-bras amorti) ;
/// - pause : le bras se lève, le plateau ralentit longtemps sur son élan (plateau lourd) ;
/// - changement de morceau : retour au début du disque ;
/// - le disque n'est jamais parfaitement plat : le bras ondule très légèrement à chaque tour ;
/// - les reflets de la lampe restent fixes pendant que les sillons tournent.
///
/// Souris : faire tourner le disque à la main (avance/recul, la poulie continue de tourner),
/// poser le bras n'importe où sur le disque, le reposer sur son support (pause), molette (±),
/// lève-bras (pause/lecture), START, 33/45.
final class TurntableView: NSView {
    // Calques
    private let plinth = CALayer()
    private let hinges = [CALayer(), CALayer()]
    private let motorPlate = CALayer()
    private let belt = CAShapeLayer()
    private let pulley = CALayer()                 // poulie du moteur : tourne
    private let platterWell = CALayer()
    private let record = CALayer()                 // plateau + disque : tourne
    private let sheen = CAGradientLayer()          // reflets : fixes
    private let sheenMask = CALayer()
    private let rim = CAGradientLayer()           // reflets fixes sur la tranche du plateau
    private let rimMask = CAShapeLayer()
    private let badge = CATextLayer()
    private var finish: DeviceFinish = .walnut
    private var plinthKey = ""
    private let spindle = CALayer()
    private let armRest = CALayer()
    private let antiSkate = CALayer()
    private let cueBase = CALayer()
    private let cueLever = CALayer()
    private let armRoot = CALayer()                // pivot du bras (rotation = position)
    private let armWobble = CALayer()              // ondulation du disque voilé
    private let armBody = CALayer()                // tube + tête + contrepoids
    private let startButton = CALayer()
    private let startLabel = CATextLayer()
    private let speedButtons = [CALayer(), CALayer()]
    private let speedLabels = [CATextLayer(), CATextLayer()]
    private let speedLEDs = [CALayer(), CALayer()]

    // Géométrie (calculée dans layout)
    private var center = CGPoint.zero
    private var platterRadius: CGFloat = 0
    private var discRadius: CGFloat = 0
    private var pivot = CGPoint.zero
    private var armLength: CGFloat = 0
    private var leadInAngle: CGFloat = 0.4      // bras sur le bord du disque (début du morceau)
    private var endAngle: CGFloat = 0.7         // bras près de l'étiquette (fin du morceau)

    // État
    private var artwork: NSImage?
    private var renderedSize: CGSize = .zero
    private var playing = false
    private var progress: Double = 0
    private var trackID: String?
    private var rpm: Double = 33.3
    private var armAngle: CGFloat = 0           // 0 = au repos
    private var armLifted = true
    private var rampTimer: Timer?
    private var creepTimer: Timer?

    // Souris
    private enum Drag { case none, disc(discAngle: CGFloat, total: CGFloat, last: CGFloat), arm }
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

    private static func gray(_ w: CGFloat, _ a: CGFloat = 1) -> CGColor { NSColor(white: w, alpha: a).cgColor }

    private func buildLayers() {
        guard let root = layer else { return }

        // Socle : bois, métal ou laque, dessiné avec son épaisseur (voir drawPlinth).
        plinth.shadowColor = NSColor.black.cgColor
        plinth.shadowOpacity = 0.55
        plinth.shadowRadius = 22
        plinth.shadowOffset = CGSize(width: 0, height: -12)
        root.addSublayer(plinth)

        // Charnières du couvercle, à l'arrière.
        for h in hinges {
            h.backgroundColor = Self.gray(0.2)
            h.cornerRadius = 2
            h.borderWidth = 1
            h.borderColor = Self.gray(1, 0.08)
            root.addSublayer(h)
        }

        // Moteur : platine de fixation, courroie, poulie.
        motorPlate.backgroundColor = Self.gray(0.12)
        motorPlate.borderWidth = 1
        motorPlate.borderColor = Self.gray(1, 0.06)
        root.addSublayer(motorPlate)
        belt.fillColor = nil
        belt.strokeColor = Self.gray(0.02)
        belt.lineWidth = 2
        root.addSublayer(belt)
        root.addSublayer(pulley)

        platterWell.backgroundColor = Self.gray(0.03)
        platterWell.borderWidth = 1
        platterWell.borderColor = Self.gray(1, 0.12)
        platterWell.shadowColor = NSColor.black.cgColor
        platterWell.shadowOpacity = 0.65
        root.addSublayer(platterWell)
        root.addSublayer(record)

        // Reflets de la lampe : deux éventails opposés, comme sur un vrai vinyle photographié.
        sheen.type = .conic
        sheen.startPoint = CGPoint(x: 0.5, y: 0.5)
        sheen.endPoint = CGPoint(x: 0.5, y: 0)
        let c = { (a: CGFloat) in NSColor.white.withAlphaComponent(a).cgColor }
        sheen.colors = [c(0), c(0.06), c(0.27), c(0.06), c(0), c(0), c(0.05), c(0.2), c(0.05), c(0), c(0)]
        sheen.locations = [0, 0.05, 0.1, 0.15, 0.23, 0.5, 0.55, 0.6, 0.65, 0.73, 1]
        // Le masque est fait de sillons concentriques : le reflet se casse en fines lignes, comme sur un vrai disque.
        sheen.mask = sheenMask
        root.addSublayer(sheen)

        rim.type = .conic
        rim.startPoint = CGPoint(x: 0.5, y: 0.5)
        rim.endPoint = CGPoint(x: 0.5, y: 1)
        let light = { (a: CGFloat) in Self.gray(1, a) }, dark = { (a: CGFloat) in Self.gray(0, a) }
        rim.colors = [dark(0.25), light(0.5), dark(0.35), light(0.08), dark(0.45), light(0.35), dark(0.3), light(0.05), dark(0.25)]
        rimMask.fillRule = .evenOdd
        rim.mask = rimMask
        root.addSublayer(rim)

        spindle.backgroundColor = Self.gray(0.85)
        spindle.borderColor = Self.gray(0.45)
        spindle.borderWidth = 1
        root.addSublayer(spindle)

        armRest.backgroundColor = Self.gray(0.2)
        armRest.borderWidth = 1
        armRest.borderColor = Self.gray(1, 0.1)
        root.addSublayer(armRest)

        antiSkate.backgroundColor = Self.gray(0.18)
        antiSkate.borderWidth = 1.5
        antiSkate.borderColor = Self.gray(0.45)
        root.addSublayer(antiSkate)

        cueBase.backgroundColor = Self.gray(0.17)
        cueBase.borderWidth = 1
        cueBase.borderColor = Self.gray(1, 0.1)
        root.addSublayer(cueBase)
        cueLever.backgroundColor = Self.gray(0.75)
        cueLever.anchorPoint = CGPoint(x: 0.5, y: 0)
        root.addSublayer(cueLever)

        // Boutons ronds dans le coin, comme sur une platine à courroie.
        for b in [startButton] + speedButtons {
            b.backgroundColor = Self.gray(0.2)
            b.borderWidth = 1.5
            b.borderColor = Self.gray(0.42)
            root.addSublayer(b)
        }
        for (label, text) in zip([startLabel] + speedLabels, ["START", "33", "45"]) {
            label.string = text
            label.alignmentMode = .center
            label.contentsScale = 2
            root.addSublayer(label)
        }
        for led in speedLEDs { root.addSublayer(led) }

        badge.alignmentMode = .center
        badge.contentsScale = 2
        root.addSublayer(badge)

        root.addSublayer(armRoot)
        armRoot.addSublayer(armWobble)
        armWobble.addSublayer(armBody)
        armRoot.shadowColor = NSColor.black.cgColor
        armRoot.shadowOpacity = 0.55
        armRoot.shadowRadius = 4.5
        armRoot.shadowOffset = CGSize(width: 5, height: -7)
    }

    // MARK: - Matières

    /// Socle : le dessus dans la finition choisie et, dessous, la tranche qui donne l'épaisseur.
    private func drawPlinth() {
        let size = plinth.bounds.size
        let key = "\(finish.rawValue)-\(Int(size.width))x\(Int(size.height))"
        guard key != plinthKey, size.width > 20 else { return }
        plinthKey = key
        let k = self.k
        plinth.contents = Materials.image(size, scale: window?.backingScaleFactor ?? 2) { ctx in
            let all = CGRect(origin: .zero, size: size)
            let radius = 14 * k, depth = 9 * k
            let top = CGRect(x: 0, y: depth, width: size.width, height: size.height - depth)
            ctx.saveGState()
            ctx.addPath(Materials.roundedRect(all, radius))
            ctx.clip()
            Materials.fill(ctx, all, finish: finish, seed: 11)
            ctx.setFillColor(Materials.gray(0, 0.48))
            ctx.fill(all)
            ctx.restoreGState()
            ctx.saveGState()
            ctx.addPath(Materials.roundedRect(top, radius))
            ctx.clip()
            Materials.fill(ctx, top, finish: finish)
            ctx.restoreGState()
            // Chanfrein : un filet de lumière sur l'arête.
            ctx.addPath(Materials.roundedRect(top.insetBy(dx: 0.8, dy: 0.8), radius - 0.8))
            ctx.setStrokeColor(Materials.gray(1, finish.isLight ? 0.65 : 0.2))
            ctx.setLineWidth(1.4)
            ctx.strokePath()
            for (i, x) in [13 * k, size.width - 13 * k].enumerated() {
                for (j, y) in [depth + 12 * k, size.height - 12 * k].enumerated() where !(i == 0 && j == 0) {
                    Materials.screw(ctx, at: CGPoint(x: x, y: y), radius: 3.2 * k, angle: CGFloat(i * 2 + j) * 0.9 + 0.3)
                }
            }
        }
        let ink = finish.isLight ? Self.gray(0.18) : Self.gray(0.85)
        for label in [startLabel] + speedLabels { label.foregroundColor = ink }
        badge.foregroundColor = ink
    }

    private static func blockImage(size: CGSize, radius: CGFloat, scale: CGFloat) -> CGImage? {
        Materials.image(size, scale: scale) { ctx in
            let box = CGRect(origin: .zero, size: size)
            ctx.addPath(Materials.roundedRect(box, radius))
            ctx.clip()
            Materials.linear(ctx, [gray(0.42), gray(0.2), gray(0.13), gray(0.24)], [0, 0.35, 0.8, 1],
                             from: CGPoint(x: 0, y: size.height), to: .zero)
            ctx.addPath(Materials.roundedRect(box.insetBy(dx: 0.6, dy: 0.6), radius))
            ctx.setStrokeColor(gray(1, 0.22))
            ctx.setLineWidth(1)
            ctx.strokePath()
        }
    }

    /// Bouton tourné dans l'aluminium : moletage sur la tranche, face bombée.
    private static func knobImage(diameter d: CGFloat, scale: CGFloat) -> CGImage? {
        Materials.image(CGSize(width: d, height: d), scale: scale) { ctx in
            let box = CGRect(x: 0, y: 0, width: d, height: d), c = CGPoint(x: d / 2, y: d / 2)
            ctx.addEllipse(in: box)
            ctx.clip()
            Materials.linear(ctx, [gray(0.9), gray(0.42), gray(0.66)], [0, 0.6, 1],
                             from: CGPoint(x: 0, y: d), to: CGPoint(x: d, y: 0))
            ctx.setStrokeColor(gray(0.12, 0.45))
            ctx.setLineWidth(max(0.5, d * 0.025))
            for i in 0..<36 {
                let a = CGFloat(i) * .pi / 18
                ctx.move(to: CGPoint(x: c.x + cos(a) * d * 0.4, y: c.y + sin(a) * d * 0.4))
                ctx.addLine(to: CGPoint(x: c.x + cos(a) * d * 0.5, y: c.y + sin(a) * d * 0.5))
            }
            ctx.strokePath()
            ctx.addEllipse(in: box.insetBy(dx: d * 0.14, dy: d * 0.14))
            ctx.clip()
            Materials.radial(ctx, [gray(0.93), gray(0.68), gray(0.52)], [0, 0.6, 1],
                             center: CGPoint(x: d * 0.38, y: d * 0.66), radius: d * 0.7)
        }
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

    // MARK: - Mise à jour depuis la musique

    func update(artwork: NSImage?, playing: Bool, progress: Double, trackID: String?, rpm: Double,
                finish: DeviceFinish = .walnut) {
        if finish != self.finish {
            self.finish = finish
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            drawPlinth()
            CATransaction.commit()
        }
        if artwork !== self.artwork || renderedSize != bounds.size {
            self.artwork = artwork
            renderRecord()
        }
        if rpm != self.rpm {
            self.rpm = rpm
            installSpin(keepAngle: true)
            updateSpeedLEDs()
        }
        let newTrack = trackID != self.trackID
        if trackID == nil && self.trackID != nil { parkArm() }   // plus rien ne joue : bras sur son support
        self.trackID = trackID
        self.progress = progress

        if newTrack && self.playing && playing {
            // Changement de morceau : le bras se lève et revient au début du disque.
            cueArm(to: angle(for: 0), lowerAfter: true)
        }
        if playing != self.playing {
            self.playing = playing
            if playing {
                rampPlatter(to: 1, duration: 1.1)          // courroie : le plateau lourd prend sa vitesse
                cueArm(to: angle(for: progress), lowerAfter: true)
                startCreep()
            } else {
                stopCreep()
                liftArm()
                rampPlatter(to: 0, duration: 2.2)          // le plateau ralentit longtemps sur son élan
            }
        }
    }

    private func angle(for progress: Double) -> CGFloat {
        leadInAngle + (endAngle - leadInAngle) * CGFloat(min(max(progress, 0), 1))
    }

    // MARK: - Géométrie

    private var k: CGFloat { bounds.height / 360 }        // échelle des petits éléments

    private var startCenter: CGPoint { CGPoint(x: bounds.width * 0.075, y: bounds.height * 0.1) }
    private var speedCenters: [CGPoint] {
        [CGPoint(x: bounds.width * 0.055, y: bounds.height * 0.235),
         CGPoint(x: bounds.width * 0.165, y: bounds.height * 0.06)]
    }
    private var cuePoint: CGPoint { CGPoint(x: pivot.x + 32 * k, y: pivot.y - 36 * k) }

    override func layout() {
        super.layout()
        let b = bounds
        let w = b.width, h = b.height
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        plinth.frame = b.insetBy(dx: 6, dy: 6)
        plinth.shadowPath = Materials.roundedRect(plinth.bounds, 14 * k)
        drawPlinth()
        for (i, hinge) in hinges.enumerated() {
            hinge.frame = CGRect(x: w * (i == 0 ? 0.12 : 0.74), y: h - 6 - 5 * k, width: 34 * k, height: 9 * k)
        }

        platterRadius = h * 0.42
        center = CGPoint(x: w * 0.40, y: h * 0.5)
        discRadius = platterRadius - 5 * k
        platterWell.frame = CGRect(x: center.x - platterRadius - 4, y: center.y - platterRadius - 4,
                                   width: (platterRadius + 4) * 2, height: (platterRadius + 4) * 2)
        platterWell.cornerRadius = platterRadius + 4
        platterWell.shadowPath = CGPath(ellipseIn: platterWell.bounds, transform: nil)
        platterWell.shadowOffset = CGSize(width: 5 * k, height: -7 * k)
        platterWell.shadowRadius = 7 * k

        record.bounds = CGRect(x: 0, y: 0, width: platterRadius * 2, height: platterRadius * 2)
        record.position = center
        sheen.bounds = record.bounds
        sheen.position = center
        sheen.setAffineTransform(CGAffineTransform(rotationAngle: 0.55))
        let screenScale = window?.backingScaleFactor ?? 2
        sheenMask.frame = sheen.bounds
        sheenMask.contents = Self.grooveMask(size: platterRadius * 2, outer: discRadius * 0.96, scale: screenScale)
        rim.bounds = record.bounds
        rim.position = center
        let ring = CGMutablePath()
        let full = CGRect(origin: .zero, size: record.bounds.size)
        ring.addEllipse(in: full)
        ring.addEllipse(in: full.insetBy(dx: platterRadius - discRadius, dy: platterRadius - discRadius))
        rimMask.frame = rim.bounds
        rimMask.path = ring

        badge.string = "PLATINE"
        badge.font = NSFont.systemFont(ofSize: 9 * k, weight: .heavy)
        badge.fontSize = 9 * k
        badge.frame = CGRect(x: w * 0.72 - 40 * k, y: h * 0.055, width: 80 * k, height: 12 * k)

        let s = 9 * k
        spindle.frame = CGRect(x: center.x - s / 2, y: center.y - s / 2, width: s, height: s)
        spindle.cornerRadius = s / 2

        // Moteur et courroie (coin supérieur gauche).
        let pulleyCenter = CGPoint(x: w * 0.075, y: h * 0.9)
        let pr = 9 * k
        motorPlate.frame = CGRect(x: pulleyCenter.x - 17 * k, y: pulleyCenter.y - 17 * k, width: 34 * k, height: 34 * k)
        motorPlate.cornerRadius = 8 * k
        pulley.bounds = CGRect(x: 0, y: 0, width: pr * 2, height: pr * 2)
        pulley.position = pulleyCenter
        pulley.cornerRadius = pr
        pulley.contents = Self.pulleyImage(radius: pr, scale: window?.backingScaleFactor ?? 2)
        belt.path = Self.beltPath(big: center, bigRadius: platterRadius + 1, small: pulleyCenter, smallRadius: pr + 1)

        // Bras : pivot en haut à droite ; longueur effective un peu supérieure à la distance
        // pivot-axe (porte-à-faux), comme un vrai bras.
        pivot = CGPoint(x: w * 0.865, y: h * 0.8)
        armLength = hypot(pivot.x - center.x, pivot.y - center.y) * 1.055
        computeArmAngles()
        armRoot.bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        armRoot.position = pivot
        armWobble.frame = armRoot.bounds
        drawArm()
        armRoot.setAffineTransform(CGAffineTransform(rotationAngle: -armAngle))

        // Support du bras : le tube s'y pose au repos (bras vertical, le long du bord droit).
        let rest = CGPoint(x: pivot.x, y: pivot.y - armLength * 0.78)
        armRest.frame = CGRect(x: rest.x - 8 * k, y: rest.y - 5 * k, width: 16 * k, height: 10 * k)
        armRest.cornerRadius = 3 * k

        let asR = 9 * k
        antiSkate.frame = CGRect(x: pivot.x - 36 * k - asR, y: pivot.y + 22 * k - asR, width: asR * 2, height: asR * 2)
        antiSkate.cornerRadius = asR

        let cue = cuePoint
        cueBase.frame = CGRect(x: cue.x - 7 * k, y: cue.y - 7 * k, width: 14 * k, height: 14 * k)
        cueBase.cornerRadius = 4 * k
        cueLever.bounds = CGRect(x: 0, y: 0, width: 4 * k, height: 20 * k)
        cueLever.cornerRadius = 2 * k
        cueLever.position = cue
        cueLever.setAffineTransform(CGAffineTransform(rotationAngle: armLifted ? 0.55 : 0))

        // Boutons ronds.
        layoutButton(startButton, label: startLabel, at: startCenter, radius: 13 * k, labelOffset: CGPoint(x: 0, y: 17 * k))
        for i in 0..<2 {
            let offset = i == 0 ? CGPoint(x: 0, y: 12 * k) : CGPoint(x: 16 * k, y: -4 * k)
            layoutButton(speedButtons[i], label: speedLabels[i], at: speedCenters[i], radius: 8 * k, labelOffset: offset)
            let l = 2.6 * k
            speedLEDs[i].frame = CGRect(x: speedCenters[i].x - l, y: speedCenters[i].y - l, width: l * 2, height: l * 2)
            speedLEDs[i].cornerRadius = l
        }
        updateSpeedLEDs()
        // Charnières, plot moteur et support du bras : métal sombre avec son relief.
        for block in hinges + [motorPlate, armRest, cueBase] {
            block.contents = Self.blockImage(size: block.bounds.size, radius: block.cornerRadius, scale: screenScale)
            block.borderWidth = 0
            block.backgroundColor = nil
        }
        // Pièces métalliques : même aluminium tourné partout.
        for knob in [startButton] + speedButtons + [antiSkate, spindle] {
            knob.contents = Self.knobImage(diameter: knob.bounds.width, scale: screenScale)
            knob.borderWidth = 0
            knob.backgroundColor = nil
        }
        CATransaction.commit()

        if renderedSize != b.size { renderRecord() }
    }

    private func layoutButton(_ button: CALayer, label: CATextLayer, at c: CGPoint, radius r: CGFloat, labelOffset: CGPoint) {
        button.frame = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
        button.cornerRadius = r
        let fs = 7.5 * k
        label.fontSize = fs
        label.font = NSFont.systemFont(ofSize: fs, weight: .semibold)
        label.frame = CGRect(x: c.x + labelOffset.x - 20 * k, y: c.y + labelOffset.y - fs * 0.6, width: 40 * k, height: fs * 1.4)
    }

    /// Courroie : les deux tangentes extérieures et l'arc autour de la poulie (le reste passe sous le plateau).
    private static func beltPath(big: CGPoint, bigRadius R: CGFloat, small: CGPoint, smallRadius r: CGFloat) -> CGPath {
        let d = hypot(small.x - big.x, small.y - big.y)
        let theta = atan2(small.y - big.y, small.x - big.x)
        let alpha = acos(max(-1, min(1, (R - r) / d)))
        func pt(_ c: CGPoint, _ rad: CGFloat, _ a: CGFloat) -> CGPoint { CGPoint(x: c.x + rad * cos(a), y: c.y + rad * sin(a)) }
        let p = CGMutablePath()
        p.move(to: pt(big, R, theta + alpha))
        p.addLine(to: pt(small, r, theta + alpha))
        p.addArc(center: small, radius: r, startAngle: theta + alpha, endAngle: theta - alpha, clockwise: true)
        p.addLine(to: pt(big, R, theta - alpha))
        return p
    }

    /// Poulie usinée : quelques rainures pour qu'on la voie tourner.
    private static func pulleyImage(radius: CGFloat, scale: CGFloat) -> CGImage? {
        let px = Int(radius * 2 * scale)
        guard px > 4, let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let r = CGFloat(px) / 2
        ctx.setFillColor(gray(0.72))
        ctx.fillEllipse(in: CGRect(x: 0, y: 0, width: px, height: px))
        ctx.setFillColor(gray(0.5))
        ctx.fillEllipse(in: CGRect(x: r * 0.35, y: r * 0.35, width: r * 1.3, height: r * 1.3))
        ctx.setStrokeColor(gray(0.3))
        ctx.setLineWidth(max(1, r * 0.12))
        for i in 0..<3 {
            let a = CGFloat(i) * 2 * .pi / 3
            ctx.move(to: CGPoint(x: r + cos(a) * r * 0.35, y: r + sin(a) * r * 0.35))
            ctx.addLine(to: CGPoint(x: r + cos(a) * r * 0.92, y: r + sin(a) * r * 0.92))
        }
        ctx.strokePath()
        ctx.setFillColor(gray(0.9))
        ctx.fillEllipse(in: CGRect(x: r * 0.8, y: r * 0.8, width: r * 0.4, height: r * 0.4))
        return ctx.makeImage()
    }

    /// Angles du bras pour que la pointe soit au bord du disque (début) puis près de l'étiquette (fin).
    private func computeArmAngles() {
        func radius(at phi: CGFloat) -> CGFloat {
            let tip = CGPoint(x: pivot.x - armLength * sin(phi), y: pivot.y - armLength * cos(phi))
            return hypot(tip.x - center.x, tip.y - center.y)
        }
        // Le rayon diminue jusqu'à l'angle où le bras pointe vers l'axe : on cherche avant.
        let towardSpindle = atan2(pivot.x - center.x, pivot.y - center.y)
        func solve(_ target: CGFloat) -> CGFloat {
            var lo: CGFloat = 0, hi: CGFloat = towardSpindle
            for _ in 0..<40 {
                let mid = (lo + hi) / 2
                if radius(at: mid) > target { lo = mid } else { hi = mid }
            }
            return (lo + hi) / 2
        }
        leadInAngle = solve(discRadius * 0.955)
        endAngle = solve(discRadius * 0.41)
    }

    /// Bras vu de dessus, pointant vers le bas (−y) depuis le pivot (0, 0).
    private func drawArm() {
        armBody.sublayers?.forEach { $0.removeFromSuperlayer() }
        let L = armLength
        let k = self.k

        // Tige arrière et contrepoids (derrière le pivot).
        let stub = CAGradientLayer()
        stub.colors = [Self.gray(0.85), Self.gray(0.5)]
        stub.startPoint = CGPoint(x: 0, y: 0.5)
        stub.endPoint = CGPoint(x: 1, y: 0.5)
        stub.frame = CGRect(x: -2.5 * k, y: 0, width: 5 * k, height: 26 * k)
        armBody.addSublayer(stub)
        let weight = CAGradientLayer()
        weight.colors = [Self.gray(0.6), Self.gray(0.95), Self.gray(0.55), Self.gray(0.35)]
        weight.locations = [0, 0.35, 0.7, 1]
        weight.startPoint = CGPoint(x: 0, y: 0.5)
        weight.endPoint = CGPoint(x: 1, y: 0.5)
        weight.frame = CGRect(x: -12 * k, y: 22 * k, width: 24 * k, height: 24 * k)
        weight.cornerRadius = 3 * k
        armBody.addSublayer(weight)
        for i in 0..<3 {   // rainures de réglage du contrepoids
            let g = CALayer()
            g.backgroundColor = Self.gray(0.25, 0.7)
            g.frame = CGRect(x: -12 * k, y: (27 + CGFloat(i) * 6) * k, width: 24 * k, height: 1)
            armBody.addSublayer(g)
        }

        // Tube métallique.
        let tubeEnd = L - 24 * k
        let tube = CAGradientLayer()
        tube.colors = [Self.gray(0.6), Self.gray(0.97), Self.gray(0.7), Self.gray(0.45)]
        tube.locations = [0, 0.35, 0.65, 1]
        tube.startPoint = CGPoint(x: 0, y: 0.5)
        tube.endPoint = CGPoint(x: 1, y: 0.5)
        tube.frame = CGRect(x: -2.6 * k, y: -tubeEnd, width: 5.2 * k, height: tubeEnd)
        tube.cornerRadius = 2.6 * k
        armBody.addSublayer(tube)
        // Bague de serrage de la tête.
        let collar = CALayer()
        collar.backgroundColor = Self.gray(0.3)
        collar.frame = CGRect(x: -3.6 * k, y: -tubeEnd - 2 * k, width: 7.2 * k, height: 6 * k)
        collar.cornerRadius = 1.5 * k
        armBody.addSublayer(collar)

        // Porte-cellule fixé au bout du tube, décalé (~22°) vers l'axe, avec lève-doigt et cellule rouge.
        let shell = CALayer()
        shell.bounds = CGRect(x: 0, y: 0, width: 13 * k, height: 26 * k)
        shell.anchorPoint = CGPoint(x: 0.5, y: 1)            // attache sur la bague du tube
        shell.position = CGPoint(x: 0, y: -tubeEnd + 1 * k)
        shell.setAffineTransform(CGAffineTransform(rotationAngle: -0.38))
        let plate = CAShapeLayer()
        let pw = 13 * k, ph = 26 * k
        let platePath = CGMutablePath()
        platePath.move(to: CGPoint(x: pw * 0.15, y: 0))
        platePath.addLine(to: CGPoint(x: pw * 0.85, y: 0))
        platePath.addLine(to: CGPoint(x: pw, y: ph * 0.75))
        platePath.addLine(to: CGPoint(x: pw * 0.7, y: ph))
        platePath.addLine(to: CGPoint(x: pw * 0.3, y: ph))
        platePath.addLine(to: CGPoint(x: 0, y: ph * 0.75))
        platePath.closeSubpath()
        plate.path = platePath
        plate.fillColor = Self.gray(0.22)
        plate.strokeColor = Self.gray(0.5)
        plate.lineWidth = 0.8
        shell.addSublayer(plate)
        let cartridge = CALayer()
        cartridge.backgroundColor = NSColor(calibratedRed: 0.72, green: 0.1, blue: 0.1, alpha: 1).cgColor
        cartridge.frame = CGRect(x: pw * 0.22, y: ph * 0.05, width: pw * 0.56, height: ph * 0.42)
        cartridge.cornerRadius = 1.5 * k
        shell.addSublayer(cartridge)
        let lift = CALayer()                                   // lève-doigt
        lift.backgroundColor = Self.gray(0.65)
        lift.frame = CGRect(x: pw * 0.85, y: ph * 0.45, width: 9 * k, height: 2.4 * k)
        lift.cornerRadius = 1.2 * k
        shell.addSublayer(lift)
        armBody.addSublayer(shell)

        // Pivot à cardan.
        let base = CALayer()
        base.frame = CGRect(x: -17 * k, y: -17 * k, width: 34 * k, height: 34 * k)
        base.cornerRadius = 17 * k
        base.backgroundColor = Self.gray(0.16)
        base.borderWidth = 1.5
        base.borderColor = Self.gray(0.42)
        armBody.addSublayer(base)
        let gimbal = CAGradientLayer()
        gimbal.type = .radial
        gimbal.colors = [Self.gray(0.95), Self.gray(0.45)]
        gimbal.startPoint = CGPoint(x: 0.35, y: 0.65)
        gimbal.endPoint = CGPoint(x: 1, y: 0)
        gimbal.frame = CGRect(x: -9 * k, y: -9 * k, width: 18 * k, height: 18 * k)
        gimbal.cornerRadius = 9 * k
        armBody.addSublayer(gimbal)
    }

    private func renderRecord() {
        renderedSize = bounds.size
        let pr = bounds.height * 0.42
        guard pr > 10 else { return }
        let renderer = ImageRenderer(content: PlatterDisc(artwork: artwork, platterSize: pr * 2, discSize: (pr - 5 * k) * 2))
        renderer.scale = window?.backingScaleFactor ?? 2
        // Nouvelle étiquette en fondu (la pochette arrive souvent un instant après le titre).
        if record.contents != nil {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.45
            record.add(fade, forKey: "label")
        }
        record.contents = renderer.cgImage
        if record.animation(forKey: "spin") == nil { installSpin(keepAngle: false) }
    }

    private func updateSpeedLEDs() {
        let fast = rpm > 40
        speedLEDs[0].backgroundColor = (fast ? NSColor(white: 0.3, alpha: 1) : NSColor.systemRed).cgColor
        speedLEDs[1].backgroundColor = (fast ? NSColor.systemRed : NSColor(white: 0.3, alpha: 1)).cgColor
    }

    // MARK: - Rotation du disque et de la poulie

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

        // Poulie : beaucoup plus petite, elle tourne bien plus vite (rapport ≈ rayon du plateau / rayon de la poulie).
        let pulleySpin = CABasicAnimation(keyPath: "transform.rotation.z")
        pulleySpin.fromValue = 0
        pulleySpin.toValue = -2 * Double.pi
        pulleySpin.duration = (60 / max(rpm, 1)) / 8
        pulleySpin.repeatCount = .infinity
        pulley.removeAnimation(forKey: "spin")
        pulley.timeOffset = 0
        pulley.beginTime = 0
        pulley.speed = 1
        pulley.add(pulleySpin, forKey: "spin")

        setSpeed(keepAngle ? speed : (playing ? 1 : 0))
    }

    /// Change la vitesse sans saut : le disque repart exactement de l'angle où il est.
    private func setSpeed(_ speed: Float, includeDisc: Bool = true) {
        for l in includeDisc ? [record, pulley] : [pulley] {
            let now = l.convertTime(CACurrentMediaTime(), from: nil)
            l.timeOffset = now
            l.beginTime = CACurrentMediaTime()
            l.speed = speed
        }
    }

    private func rampPlatter(to target: Float, duration: TimeInterval) {
        rampTimer?.invalidate()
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
        guard duration > 0 else { return }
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
        cueLever.setAffineTransform(CGAffineTransform(rotationAngle: up ? 0.55 : 0))
        CATransaction.commit()
    }

    /// Lever le bras : l'ombre s'éloigne, le bras grossit à peine (il se rapproche de nous).
    private func liftArm() {
        armLifted = true
        stopWobble()
        setCueLever(up: true)
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.25)
        armRoot.shadowOffset = CGSize(width: 6, height: -9)
        armRoot.shadowRadius = 6
        armRoot.shadowOpacity = 0.35
        armBody.setAffineTransform(CGAffineTransform(scaleX: 1.015, y: 1.015))
        CATransaction.commit()
    }

    /// Descente amortie (lève-bras à huile) : lente, sans rebond.
    private func lowerArm() {
        armLifted = false
        setCueLever(up: false)
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.9)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(controlPoints: 0.2, 0, 0.1, 1))
        armRoot.shadowOffset = CGSize(width: 2, height: -3)
        armRoot.shadowRadius = 3
        armRoot.shadowOpacity = 0.5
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
            self.setArm(0, duration: max(0.4, Double(self.armAngle) * 2.2))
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
        let k = self.k
        if hypot(p.x - startCenter.x, p.y - startCenter.y) < 16 * k { return .start }
        for (i, c) in speedCenters.enumerated() where hypot(p.x - c.x, p.y - c.y) < 11 * k { return .speed(i) }
        if hypot(p.x - cuePoint.x, p.y - (cuePoint.y + 8 * k)) < 13 * k { return .cue }
        // Le bras (tube entre le pivot et la pointe) est prioritaire sur le disque.
        let tip = CGPoint(x: pivot.x - armLength * sin(armAngle), y: pivot.y - armLength * cos(armAngle))
        if distance(from: p, toSegment: pivot, tip) < 12 * k { return .arm }
        if hypot(p.x - center.x, p.y - center.y) <= discRadius { return .disc }
        return .none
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
            drag = .arm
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
            let a = atan2(p.y - center.y, p.x - center.x)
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
            let a = atan2(p.y - center.y, p.x - center.x)
            var delta = a - last
            if delta > .pi { delta -= 2 * .pi }
            if delta < -.pi { delta += 2 * .pi }
            total += delta
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            record.setAffineTransform(CGAffineTransform(rotationAngle: discAngle + total))
            CATransaction.commit()
            drag = .disc(discAngle: discAngle, total: total, last: a)
        case .arm:
            let phi = atan2(-(p.x - pivot.x), -(p.y - pivot.y))
            let clamped = min(max(phi, 0), endAngle + 0.04)
            setArm(clamped, duration: 0)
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
            let pulleySpeed = pulley.speed
            installSpin(keepAngle: true)
            setSpeed(0)
            setSpeed(pulleySpeed, includeDisc: false)
            if playing { rampPlatter(to: 1, duration: 0.45) }
        case .arm:
            if armAngle < leadInAngle - 0.03 {
                // Bras reposé sur son support : pause.
                setArm(0, duration: 0.3)
                if playing { onPlayPause?() }
            } else {
                let p = Double((armAngle - leadInAngle) / (endAngle - leadInAngle))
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
        guard hypot(p.x - center.x, p.y - center.y) <= discRadius, duration() > 0 else { return }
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

/// Plateau en aluminium (repères stroboscopiques sur la tranche) + disque : l'image qui tourne.
struct PlatterDisc: View {
    var artwork: NSImage?
    var platterSize: CGFloat
    var discSize: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(white: 0.78), Color(white: 0.55)], startPoint: .top, endPoint: .bottom))
            Circle().stroke(Color.white.opacity(0.5), lineWidth: 0.8)
            // Points stroboscopiques sur la tranche du plateau.
            ForEach(0..<120, id: \.self) { i in
                Circle()
                    .fill(Color(white: 0.12))
                    .frame(width: (platterSize - discSize) * 0.24, height: (platterSize - discSize) * 0.24)
                    .offset(y: -(platterSize + discSize) / 4)
                    .rotationEffect(.degrees(Double(i) * 3))
            }
            Circle().fill(Color.black.opacity(0.5)).frame(width: discSize + 3, height: discSize + 3)
            VinylDisc(artwork: artwork, size: discSize)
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
        func screen(_ p: CGPoint) -> CGPoint { window.convertPoint(toScreen: convert(p, to: nil)) }
        let tip = CGPoint(x: pivot.x - armLength * sin(armAngle), y: pivot.y - armLength * cos(armAngle))
        let mid = (leadInAngle * 0.55 + endAngle * 0.45)
        let drop = CGPoint(x: pivot.x - armLength * sin(mid), y: pivot.y - armLength * cos(mid))
        return DemoPoints(center: screen(center), discRadius: discRadius, armTip: screen(tip), leadIn: screen(drop),
                          label: screen(CGPoint(x: center.x, y: center.y)))
    }
}
#endif
