#if PLATINE_DEMO
// Outil de tournage, absent des versions publiées : n'est compilé qu'avec PLATINE_DEMO=1 ./build.sh.
// platine://record/<secondes> filme l'écran principal (sans curseur, sans son) dans Snapshots/demo.mov.
import AppKit
import AVFoundation
import ScreenCaptureKit

final class DemoRecorder: NSObject, SCStreamOutput, SCStreamDelegate {
    static let shared = DemoRecorder()
    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var latest: CVPixelBuffer?
    private var frame: Int64 = 0
    private var ticker: DispatchSourceTimer?
    private let queue = DispatchQueue(label: "platine.demo.record")

    func record(seconds: Double, cursor: Bool = false) {
        guard stream == nil else { return }
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first
                else { return Diagnostics.log("Tournage : aucun écran") }
                let scale = Int(NSScreen.main?.backingScaleFactor ?? 2)
                let config = SCStreamConfiguration()
                config.width = display.width * scale
                config.height = display.height * scale
                config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
                config.showsCursor = cursor
                config.queueDepth = 8
                config.pixelFormat = kCVPixelFormatType_32BGRA

                let url = Snapshots.directory.appendingPathComponent("demo.mov")
                try? FileManager.default.removeItem(at: url)
                let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
                let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
                    AVVideoCodecKey: AVVideoCodecType.hevc,
                    AVVideoWidthKey: config.width, AVVideoHeightKey: config.height,
                    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 40_000_000],
                ])
                input.expectsMediaDataInRealTime = true
                writer.add(input)
                let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
                guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
                writer.startSession(atSourceTime: .zero)
                self.writer = writer
                self.input = input
                self.adaptor = adaptor
                self.latest = nil
                self.frame = 0

                // Seulement Platine et le fond d'écran : aucune autre app (fenêtres, menus) n'est filmée.
                let keep: (SCRunningApplication) -> Bool = { app in
                    let id = app.bundleIdentifier.lowercased()
                    return id == Bundle.main.bundleIdentifier?.lowercased() || id.isEmpty || id == "com.apple.dock" || id == "com.apple.loginwindow" || id.contains("wallpaper")
                }
                let others = content.applications.filter { !keep($0) }
                Diagnostics.log("Tournage, apps à l'écran : " + content.windows.filter { $0.isOnScreen }.compactMap { $0.owningApplication.map { "\($0.applicationName)|\($0.bundleIdentifier)" } }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ", "))
                let filter = SCContentFilter(display: display, excludingApplications: others, exceptingWindows: [])
                let stream = SCStream(filter: filter,
                                      configuration: config, delegate: self)
                try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
                try await stream.startCapture()
                self.stream = stream
                // 30 images/s régulières : la dernière image reçue est répétée quand l'écran ne bouge pas.
                let ticker = DispatchSource.makeTimerSource(queue: self.queue)
                ticker.schedule(deadline: .now(), repeating: 1.0 / 30)
                ticker.setEventHandler { [weak self] in self?.tick() }
                ticker.resume()
                self.ticker = ticker
                Diagnostics.log("Tournage : enregistrement \(config.width)×\(config.height) pendant \(Int(seconds)) s")
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                await self.stop(url: url)
            } catch {
                Diagnostics.log("Tournage impossible : \(error.localizedDescription)")
                self.stream = nil
            }
        }
    }

    private func stop(url: URL) async {
        try? await stream?.stopCapture()
        stream = nil
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            queue.async {
                self.ticker?.cancel()
                self.ticker = nil
                self.input?.markAsFinished()
                self.writer?.finishWriting { done.resume() }
            }
        }
        Diagnostics.log("Tournage fini : \(url.path) (\(writer?.status.rawValue ?? -1))")
        writer = nil
        input = nil
        adaptor = nil
        latest = nil
    }

    private func tick() {
        guard let latest, let adaptor, let input, input.isReadyForMoreMediaData else { return }
        adaptor.append(latest, withPresentationTime: CMTime(value: frame, timescale: 30))
        frame += 1
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, buffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = attachments.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete
        else { return }
        latest = CMSampleBufferGetImageBuffer(buffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        Diagnostics.log("Tournage interrompu : \(error.localizedDescription)")
    }
}

/// Gestes de démonstration, sans aucun vrai clic : Platine dessine son propre curseur
/// et envoie les événements directement à ses vues (rien n'atteint les autres apps).
enum DemoGestures {
    private static let queue = DispatchQueue(label: "platine.demo.gestures")
    private static var pos = CGPoint.zero

    private static func ease(_ t: Double) -> Double { t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2 }
    private static func tick() { usleep(UInt32(1_000_000 / 120)) }
    private static func main<T>(_ work: () -> T) -> T { DispatchQueue.main.sync(execute: work) }

    /// Déplacement courbe et amorti du curseur ; `each` est appelé à chaque pas (pour glisser un objet).
    private static func move(to b: CGPoint, duration: Double, each: ((CGPoint) -> Void)? = nil) {
        let a = pos
        let bend = CGPoint(x: (a.x + b.x) / 2 + (b.y - a.y) * 0.18, y: (a.y + b.y) / 2 - (b.x - a.x) * 0.18)
        let steps = max(2, Int(duration * 120))
        for i in 1...steps {
            let t = ease(Double(i) / Double(steps))
            let p = CGPoint(x: (1 - t) * (1 - t) * a.x + 2 * (1 - t) * t * bend.x + t * t * b.x,
                            y: (1 - t) * (1 - t) * a.y + 2 * (1 - t) * t * bend.y + t * t * b.y)
            pos = p
            main { DemoCursor.shared.place(p); each?(p) }
            tick()
        }
    }

    private static func turntableView() -> TurntableView? {
        func find(_ v: NSView?) -> TurntableView? {
            guard let v else { return nil }
            if let t = v as? TurntableView { return t }
            for s in v.subviews { if let t = find(s) { return t } }
            return nil
        }
        return find(DesktopController.shared.windowForSnapshot?.contentView)
    }

    /// Événement souris adressé directement à la vue de la platine (jamais au système).
    private static func send(_ type: NSEvent.EventType, _ p: CGPoint, to view: TurntableView) {
        guard let w = view.window,
              let e = NSEvent.mouseEvent(with: type, location: w.convertPoint(fromScreen: p), modifierFlags: [],
                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                         context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { return }
        switch type {
        case .leftMouseDown: view.mouseDown(with: e)
        case .leftMouseDragged: view.mouseDragged(with: e)
        case .leftMouseUp: view.mouseUp(with: e)
        default: break
        }
    }

    static func run(_ name: String) {
        queue.async {
            main { Diagnostics.log("Geste de démo : \(name)") }
            switch name {
            case "show":
                let s = main { NSScreen.screens.first?.frame ?? .zero }
                pos = CGPoint(x: s.midX + s.width * 0.3, y: s.midY - s.height * 0.25)
                main { DemoCursor.shared.show(at: pos) }
            case "hide":
                main { DemoCursor.shared.hide() }
            case "scratch":
                guard let view = main({ turntableView() }), let t = main({ view.demoPoints }) else { return }
                let r = t.discRadius * 0.72
                func onDisc(_ a: Double) -> CGPoint { CGPoint(x: t.center.x + r * cos(a), y: t.center.y + r * sin(a)) }
                var a = Double.pi * 0.3
                move(to: onDisc(a), duration: 0.7)
                main { DemoCursor.shared.set(.openHand) }
                usleep(180_000)
                main { DemoCursor.shared.set(.closedHand); send(.leftMouseDown, pos, to: view) }
                for (delta, dur) in [(0.9, 0.32), (-1.4, 0.38), (1.2, 0.34), (-0.9, 0.3), (0.6, 0.26)] {
                    let steps = Int(dur * 120), from = a
                    for i in 1...steps {
                        a = from + delta * ease(Double(i) / Double(steps))
                        pos = onDisc(a)
                        main { DemoCursor.shared.place(pos); send(.leftMouseDragged, pos, to: view) }
                        tick()
                    }
                }
                main { send(.leftMouseUp, pos, to: view); DemoCursor.shared.set(.openHand) }
                usleep(250_000)
                main { DemoCursor.shared.set(.arrow) }
                move(to: CGPoint(x: t.center.x + t.discRadius * 1.5, y: t.center.y - t.discRadius * 0.8), duration: 0.6)
            case "arm":
                guard let view = main({ turntableView() }), let t = main({ view.demoPoints }) else { return }
                move(to: t.armTip, duration: 0.7)
                main { DemoCursor.shared.set(.pointingHand) }
                usleep(200_000)
                main { DemoCursor.shared.set(.closedHand); send(.leftMouseDown, pos, to: view) }
                move(to: t.leadIn, duration: 0.9) { p in send(.leftMouseDragged, p, to: view) }
                usleep(150_000)
                main { send(.leftMouseUp, pos, to: view); DemoCursor.shared.set(.arrow) }
                usleep(250_000)
                move(to: CGPoint(x: t.center.x + t.discRadius * 1.5, y: t.center.y - t.discRadius * 0.8), duration: 0.6)
            case "island":
                guard let f = main({ IslandController.shared.windowForSnapshot?.frame }) else { return }
                move(to: CGPoint(x: f.midX, y: f.maxY - 20), duration: 0.8)
                main { IslandController.shared.scriptOpen(tab: .music) }
            case "away":
                let s = main { NSScreen.screens.first?.frame ?? .zero }
                main { IslandController.shared.scriptClose(); DesktopController.shared.demoFadeLyrics(false) }
                move(to: CGPoint(x: s.midX + s.width * 0.3, y: s.midY - s.height * 0.25), duration: 0.7)
            case "lyrics":
                guard let f = main({ DesktopController.shared.lyricsWindowForSnapshot?.frame }) else { return }
                move(to: CGPoint(x: f.midX + 60, y: f.minY - 30), duration: 0.9)
                main { DesktopController.shared.demoFadeLyrics(true) }
            default: break
            }
        }
    }
}

/// Curseur dessiné par Platine (2× plus grand que nature pour la vidéo).
final class DemoCursor {
    static let shared = DemoCursor()
    enum Kind { case arrow, openHand, closedHand, pointingHand }
    private var panel: NSPanel?
    private let imageView = NSImageView()
    private var hotSpot = CGPoint.zero
    private let scale: CGFloat = 2

    private func cursor(_ k: Kind) -> NSCursor {
        switch k {
        case .arrow: return .arrow
        case .openHand: return .openHand
        case .closedHand: return .closedHand
        case .pointingHand: return .pointingHand
        }
    }

    func show(at p: CGPoint) {
        if panel == nil {
            let w = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.cursorWindow)))
            w.ignoresMouseEvents = true
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            imageView.imageScaling = .scaleProportionallyUpOrDown
            w.contentView = imageView
            panel = w
        }
        set(.arrow)
        place(p)
        panel?.orderFrontRegardless()
    }

    func hide() { panel?.orderOut(nil) }

    func set(_ k: Kind) {
        let c = cursor(k)
        imageView.image = c.image
        hotSpot = c.hotSpot
        panel?.setContentSize(CGSize(width: c.image.size.width * scale, height: c.image.size.height * scale))
    }

    func place(_ p: CGPoint) {
        guard let panel else { return }
        let h = panel.frame.height
        panel.setFrameOrigin(CGPoint(x: p.x - hotSpot.x * scale, y: p.y - h + hotSpot.y * scale))
    }
}

/// Fond d'écran sobre pendant le tournage, puis retour à celui d'avant.
enum DemoWallpaper {
    private static var saved: URL { Snapshots.directory.appendingPathComponent("fond-avant.txt") }

    static func set(_ name: String) {
        guard let screen = NSScreen.main else { return }
        let ws = NSWorkspace.shared
        if name == "restore" {
            hideBackdrop()
            guard let text = try? String(contentsOf: saved, encoding: .utf8), let url = URL(string: text) else { return }
            try? ws.setDesktopImageURL(url, for: screen, options: [:])
            try? FileManager.default.removeItem(at: saved)
            Diagnostics.log("Fond d'écran remis")
            return
        }
        if !FileManager.default.fileExists(atPath: saved.path), let current = ws.desktopImageURL(for: screen) {
            try? current.absoluteString.write(to: saved, atomically: true, encoding: .utf8)
        }
        // « Mac-Purple » → fond d'écran de macOS « Mac Purple.heic » ; sinon une image du dossier Snapshots.
        let system = URL(fileURLWithPath: "/System/Library/Desktop Pictures/\(name.replacingOccurrences(of: "-", with: " ")).heic")
        let pictures = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures/\(name).png")
        let url = FileManager.default.fileExists(atPath: system.path) ? system : pictures
        try? ws.setDesktopImageURL(url, for: screen, options: [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                                                                   .allowClipping: true])
        showBackdrop(url, on: screen)
        Diagnostics.log("Fond d'écran de tournage : \(name)")
    }

    // ScreenCaptureKit ne filme pas le fond d'écran de macOS (dessiné par une extension système) : Platine affiche
    // la même image dans sa propre fenêtre, au niveau du bureau, juste sous la platine. Elle est donc filmée.
    private static var backdrop: NSWindow?

    private static func showBackdrop(_ url: URL, on screen: NSScreen) {
        backdrop?.close()
        guard let image = NSImage(contentsOf: url) else { return Diagnostics.log("Tournage : fond illisible \(url.path)") }
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false, screen: screen)
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.hasShadow = false
        let view = NSImageView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.image = image
        view.imageScaling = .scaleAxesIndependently
        window.contentView = view
        window.setFrame(screen.frame, display: true)
        window.orderFront(nil)
        backdrop = window
    }

    static func hideBackdrop() {
        backdrop?.close()
        backdrop = nil
    }
}
#endif
