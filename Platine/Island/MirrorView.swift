import SwiftUI
import AVFoundation

/// Miroir : l'image de la caméra dans l'île. La caméra ne tourne que pendant que l'onglet est affiché.
struct MirrorView: NSViewRepresentable {
    func makeNSView(context: Context) -> MirrorNSView { MirrorNSView() }
    func updateNSView(_ view: MirrorNSView, context: Context) {}
    static func dismantleNSView(_ view: MirrorNSView, coordinator: ()) { view.stop() }
}

final class MirrorNSView: NSView {
    private let session = AVCaptureSession()
    private let preview: AVCaptureVideoPreviewLayer
    private let queue = DispatchQueue(label: "platine.mirror")
    private var stopped = false   // lu et écrit uniquement sur `queue`

    override init(frame: NSRect) {
        preview = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        preview.videoGravity = .resizeAspectFill
        layer?.addSublayer(preview)

        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            guard granted, let self else { return }
            self.queue.async {
                // L'onglet a pu être fermé avant la réponse : ne pas allumer la caméra pour rien.
                guard !self.stopped else { return }
                self.session.beginConfiguration()
                self.session.sessionPreset = .medium
                if let device = AVCaptureDevice.default(for: .video),
                   let input = try? AVCaptureDeviceInput(device: device),
                   self.session.canAddInput(input) {
                    self.session.addInput(input)
                }
                self.session.commitConfiguration()
                self.session.startRunning()
                DispatchQueue.main.async {
                    // Effet miroir, comme Photo Booth.
                    if let connection = self.preview.connection, connection.isVideoMirroringSupported {
                        connection.automaticallyAdjustsVideoMirroring = false
                        connection.isVideoMirrored = true
                    }
                }
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) non utilisé") }

    override func layout() {
        super.layout()
        preview.frame = bounds
    }

    func stop() {
        queue.async {
            self.stopped = true
            if self.session.isRunning { self.session.stopRunning() }
        }
    }
}
