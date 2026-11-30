import SwiftUI
import AVFoundation

/// Anneau de scan façon Face ID : des traits autour d'un cercle.
/// - scan : une vague de lumière tourne autour de l'anneau ;
/// - enregistrement : les traits passent au vert au fur et à mesure ;
/// - reconnu : tout devient vert et une coche se dessine ;
/// - échec : rouge, avec un petit « non » de la tête.
struct FaceScanRing<Center: View>: View {
    var phase: FaceUnlockService.Phase
    var progress: Double
    var size: CGFloat
    @ViewBuilder var center: () -> Center

    private let ticks = 56

    var body: some View {
        let animating = phase == .scanning || phase == .enrolling
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animating)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                center()
                    .frame(width: size * 0.7, height: size * 0.7)
                    .clipShape(Circle())
                ForEach(0..<ticks, id: \.self) { i in
                    Capsule()
                        .fill(tickColor(i, t: t))
                        .frame(width: max(2, size * 0.022), height: size * 0.085)
                        .offset(y: -size / 2 + size * 0.0425)
                        .rotationEffect(.degrees(Double(i) / Double(ticks) * 360))
                }
                if phase == .matched {
                    CheckmarkShape()
                        .stroke(Color.green, style: StrokeStyle(lineWidth: size * 0.06, lineCap: .round, lineJoin: .round))
                        .frame(width: size * 0.36, height: size * 0.36)
                        .transition(.opacity)
                }
            }
            .frame(width: size, height: size)
        }
        .offset(x: shake)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: phase)
        .onChange(of: isFailed) { _, failed in
            guard failed else { return }
            // Petit « non » de la tête, comme sur iPhone.
            let steps: [CGFloat] = [12, -10, 7, -4, 0]
            for (n, x) in steps.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + Double(n) * 0.07) {
                    withAnimation(.easeInOut(duration: 0.07)) { shake = x * size / 140 }
                }
            }
        }
    }

    @State private var shake: CGFloat = 0

    private var isFailed: Bool { if case .failed = phase { return true } else { return false } }

    private func tickColor(_ i: Int, t: TimeInterval) -> Color {
        let angle = Double(i) / Double(ticks) * 2 * .pi
        switch phase {
        case .matched:
            return .green
        case .failed:
            return .red.opacity(0.85)
        case .enrolling:
            return Double(i) / Double(ticks) < progress ? .green : .white.opacity(0.28)
        case .scanning:
            // Vague lumineuse qui fait le tour, comme le scan de l'iPhone.
            let wave = pow(max(0, cos(angle - t * 4.2)), 6)
            return .white.opacity(0.22 + 0.78 * wave)
        case .idle:
            return .white.opacity(0.3)
        }
    }
}

extension FaceScanRing where Center == FaceGlyph {
    init(phase: FaceUnlockService.Phase, progress: Double, size: CGFloat) {
        self.init(phase: phase, progress: progress, size: size) { FaceGlyph(phase: phase) }
    }
}

/// Visage stylisé au centre de l'anneau (quand la caméra n'est pas affichée).
struct FaceGlyph: View {
    var phase: FaceUnlockService.Phase
    var body: some View {
        Image(systemName: "faceid")
            .resizable()
            .scaledToFit()
            .padding(8)
            .foregroundStyle(.white.opacity(phase == .matched ? 0 : 0.9))
    }
}

struct CheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.38, y: rect.maxY - rect.height * 0.1))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.1))
        return p
    }
}

/// Image de la caméra (miroir) au centre de l'anneau pendant l'enregistrement, comme sur iPhone.
struct FaceCameraPreview: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let preview = AVCaptureVideoPreviewLayer(session: FaceUnlockService.shared.captureSession)
        preview.videoGravity = .resizeAspectFill
        preview.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        if let connection = preview.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
        view.layer?.addSublayer(preview)
        view.layer?.backgroundColor = NSColor.black.cgColor
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        view.layer?.sublayers?.first?.frame = view.bounds
    }
}
