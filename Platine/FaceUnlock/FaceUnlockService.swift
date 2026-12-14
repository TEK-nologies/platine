import AppKit
import AVFoundation
import Vision
import CoreImage
import IOKit.pwr_mgt
import ApplicationServices
import OpenDirectory

/// Face Unlock : reconnaissance du visage par la caméra pour déverrouiller le Mac.
///
/// - Enregistrement : 24 images du visage sous plusieurs angles ; pour chacune une « empreinte »
///   Vision. Le seuil de reconnaissance est calibré automatiquement sur ces images.
/// - Vivacité : il faut un clignement des yeux ou un mouvement de tête pendant le scan,
///   pour qu'une simple photo ne suffise pas.
/// - Garde-fous : le mot de passe n'est tapé que sur l'écran verrouillé (voir `KeystrokeInjector`).
///   Il ne remplit jamais les demandes d'administrateur : une autre app pourrait les provoquer.
/// - Caméra : allumée une minute au plus sans visage à reconnaître, puis relancée au clavier ou à la souris.
///
/// ⚠️ Ce n'est pas Face ID : pas de caméra infrarouge ni de capteur de profondeur.
final class FaceUnlockService: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    static let shared = FaceUnlockService()

    enum Phase: Equatable {
        case idle
        case enrolling
        case scanning
        case matched
        case failed(String)
    }

    enum Purpose { case none, enroll, unlockMac, test, presence }

    static let enrollTarget = 24
    /// Durée de la surveillance avant de couper la caméra.
    private static let presenceWindow: TimeInterval = 60
    private static let printsAccount = "face-prints"
    private static let passwordAccount = "session-password"
    private static let yawBuckets = 8   // angles couverts pendant l'enregistrement (anneau)
    /// Après autant d'échecs, seul le mot de passe tapé à la main déverrouille.
    static let maxFailures = 5

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var purpose: Purpose = .none
    @Published private(set) var enrollProgress: Double = 0
    @Published private(set) var hint = ""
    @Published private(set) var lastDistance: Float?
    @Published private(set) var livenessOK = false
    @Published private(set) var faceVisible = false
    @Published private(set) var isEnrolled = false
    @Published private(set) var hasPassword = false
    private(set) var failures = 0
    var isBlocked: Bool { failures >= Self.maxFailures }

    var isReady: Bool { isEnrolled && hasPassword }
    /// Ce qui empêche Face Unlock de démarrer, en clair (vide = prêt).
    var missingSteps: [String] {
        var m: [String] = []
        if AVCaptureDevice.authorizationStatus(for: .video) == .denied { m.append(String(localized: "l'accès à la caméra")) }
        if !hasPassword { m.append(String(localized: "le mot de passe de session")) }
        if !isEnrolled { m.append(String(localized: "votre visage")) }
        if !AXIsProcessTrusted() { m.append(String(localized: "l'autorisation Accessibilité")) }
        return m
    }
    /// Pour l'aperçu caméra dans l'anneau d'enregistrement.
    var captureSession: AVCaptureSession { session }

    private let session = AVCaptureSession()
    private let videoQueue = DispatchQueue(label: "platine.face", qos: .userInitiated)
    private let ciContext = CIContext()
    private var configured = false
    private var challenge = LivenessChallenge()
    private var sawFaceThisScan = false

    // État d'analyse : uniquement sur `videoQueue`.
    private var analysisPurpose: Purpose = .none
    private var frameCounter = 0
    private var enrolled: [VNFeaturePrintObservation] = []
    private var pending: [VNFeaturePrintObservation] = []
    private var coveredBuckets = Set<Int>()
    private var consecutiveMatches = 0
    private var eyesWereOpen = false
    private var blinkSeen = false
    private var yawRange: (min: Double, max: Double) = (.infinity, -.infinity)
    // Surveillance de présence (Mac verrouillé) : il faut d'abord votre absence, puis votre retour.
    private var lastFaceSeen = Date.distantPast
    private var absentSince: Date?
    private var presenceArmed = false
    private var watchStarted = Date.distantPast

    private var timeoutWork: DispatchWorkItem?
    /// Caméra coupée : guette le clavier et la souris pour la rallumer.
    private var wakeTimer: Timer?

    override init() {
        super.init()
        observeCameras()
        loadEnrollment()
        hasPassword = Keychain.get(Self.passwordAccount) != nil
    }

    // MARK: - Caméra débranchée, rebranchée ou en erreur

    private func observeCameras() {
        let center = NotificationCenter.default
        for name in [AVCaptureDevice.wasConnectedNotification, AVCaptureDevice.wasDisconnectedNotification,
                     AVCaptureSession.runtimeErrorNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let self else { return }
                if let device = note.object as? AVCaptureDevice, !device.hasMediaType(.video) { return }
                if let other = note.object as? AVCaptureSession, other !== self.session { return }
                Diagnostics.log("Face Unlock : changement de caméra, reconfiguration")
                self.videoQueue.async {
                    let wasRunning = self.session.isRunning || self.analysisPurpose != .none
                    if self.session.isRunning { self.session.stopRunning() }
                    self.configured = false
                    guard wasRunning else { return }
                    self.configure()
                    self.session.startRunning()
                }
            }
        }
    }

    // MARK: - Essais

    /// File vidéo : nouveau geste à demander.
    private func newAttempt() {
        challenge = LivenessChallenge()
        sawFaceThisScan = false
    }

    /// Le Mac a été déverrouillé : les compteurs repartent de zéro.
    func resetFailures() { failures = 0 }

    private func countFailure() {
        failures += 1
        if isBlocked {
            Diagnostics.log("Face Unlock : \(failures) échecs, mot de passe demandé jusqu'au prochain déverrouillage")
        }
    }

    // MARK: - Mot de passe

    /// Vérifie le mot de passe auprès de macOS avant de le ranger : un mot de passe faux
    /// ferait échouer chaque déverrouillage (et pourrait verrouiller le compte après plusieurs essais).
    @discardableResult
    func savePassword(_ password: String) -> Bool {
        guard Self.verifyMacPassword(password) else { return false }
        hasPassword = Keychain.set(Data(password.utf8), for: Self.passwordAccount)
        return hasPassword
    }

    func deletePassword() {
        Keychain.delete(Self.passwordAccount)
        hasPassword = false
    }

    static func verifyMacPassword(_ password: String) -> Bool {
        guard !password.isEmpty,
              let node = try? ODNode(session: ODSession.default(), type: ODNodeType(kODNodeTypeLocalNodes)),
              let record = try? node.record(withRecordType: kODRecordTypeUsers, name: NSUserName(), attributes: nil)
        else { return false }
        return (try? record.verifyPassword(password)) != nil
    }

    // MARK: - Enregistrement

    private func loadEnrollment() {
        guard let data = Keychain.get(Self.printsAccount) else { enrolled = []; isEnrolled = false; return }
        // Une empreinte Vision contient des dictionnaires imbriqués : il faut les autoriser au décodage,
        // sinon la relecture échoue et le visage semble « oublié » à chaque lancement.
        guard let prints = Self.decodePrints(data), !prints.isEmpty else {
            Diagnostics.log("Face Unlock : empreintes illisibles dans le Trousseau, réenregistrez votre visage")
            enrolled = []; isEnrolled = false; return
        }
        Diagnostics.log("Face Unlock : \(prints.count) empreintes chargées", key: "face-load")
        enrolled = prints
        isEnrolled = !prints.isEmpty
    }

    static func decodePrints(_ data: Data) -> [VNFeaturePrintObservation]? {
        let classes: [AnyClass] = [NSArray.self, VNFeaturePrintObservation.self, NSDictionary.self, NSString.self,
                                   NSNumber.self, NSData.self, NSValue.self, NSUUID.self, NSDate.self]
        return (try? NSKeyedUnarchiver.unarchivedObject(ofClasses: classes, from: data)) as? [VNFeaturePrintObservation]
    }

    func startEnrollment() {
        videoQueue.async {
            self.pending = []
            self.coveredBuckets = []
        }
        enrollProgress = 0
        hint = String(localized: "Placez votre visage dans le cercle")
        begin(.enroll, timeout: 45)
    }

    func deleteEnrollment() {
        Keychain.delete(Self.printsAccount)
        videoQueue.async { self.enrolled = [] }
        isEnrolled = false
    }

    // MARK: - Scan

    /// Lance la reconnaissance. `.unlockMac` tape le mot de passe en cas de succès.
    func startScan(for purpose: Purpose, timeout: TimeInterval) {
        guard isEnrolled else { phase = .failed(String(localized: "Visage non enregistré")); return }
        if purpose != .test && !hasPassword { phase = .failed(String(localized: "Mot de passe non enregistré")); return }
        if purpose == .unlockMac && isBlocked { return }
        begin(purpose, timeout: timeout)
        hint = purpose == .test ? String(localized: "Regardez la caméra") : String(localized: "Regardez l'écran et clignez des yeux")
    }

    /// Mac verrouillé : attend votre absence puis votre retour devant la caméra, puis lance le scan.
    /// `armed` : le clavier ou la souris vient d'être touché, le premier visage vu lance le scan.
    func startPresenceWatch(armed: Bool = false) {
        guard isReady, !isBlocked else { return }
        videoQueue.async {
            self.presenceArmed = armed
            self.absentSince = nil
            self.lastFaceSeen = .distantPast
            self.watchStarted = Date()
        }
        Diagnostics.log("Face Unlock : surveillance de présence (Mac verrouillé)")
        begin(.presence, timeout: Self.presenceWindow)
    }

    private static var secondsSinceInput: TimeInterval {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    /// Personne à reconnaître : la caméra s'éteint jusqu'à la prochaine touche ou au prochain geste de souris.
    private func sleepPresenceWatch() {
        stopCamera()
        Diagnostics.log("Face Unlock : caméra coupée, en attente du clavier ou de la souris")
        let since = Date()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            guard LockScreenController.shared.isLocked, Prefs.shared.faceUnlockEnabled else { self.stop(); return }
            let idle = Self.secondsSinceInput
            if idle < 1.5 && idle < Date().timeIntervalSince(since) { self.startPresenceWatch(armed: true) }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        wakeTimer = timer
    }

    func stop() {
        timeoutWork?.cancel()
        wakeTimer?.invalidate()
        videoQueue.async {
            self.analysisPurpose = .none
            if self.session.isRunning { self.session.stopRunning() }
        }
        faceVisible = false
        if phase == .enrolling || phase == .scanning { phase = .idle }
        if phase == .idle { purpose = .none }
    }

    private func begin(_ newPurpose: Purpose, timeout: TimeInterval?) {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async {
                guard granted else { self.fail(String(localized: "Accès à la caméra refusé")); return }
                self.purpose = newPurpose
                // En surveillance de présence, rien n'est affiché tant que personne ne revient.
                self.phase = newPurpose == .enroll ? .enrolling : (newPurpose == .presence ? .idle : .scanning)
                self.livenessOK = false
                self.lastDistance = nil
                self.videoQueue.async {
                    self.analysisPurpose = newPurpose
                    self.consecutiveMatches = 0
                    self.eyesWereOpen = false
                    self.blinkSeen = false
                    self.yawRange = (.infinity, -.infinity)
                    self.newAttempt()
                    if !self.configured { self.configure() }
                    if !self.session.isRunning { self.session.startRunning() }
                }
                self.timeoutWork?.cancel()
                self.wakeTimer?.invalidate()
                guard let timeout else { return }
                let work = DispatchWorkItem { self.scanTimedOut() }
                self.timeoutWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)
            }
        }
    }

    private func scanTimedOut() {
        if purpose == .presence && phase == .idle {
            sleepPresenceWatch()
            return
        }
        guard phase == .scanning || phase == .enrolling else { return }
        if purpose == .unlockMac && LockScreenController.shared.isLocked && Prefs.shared.faceUnlockEnabled {
            // Pas reconnu : on se remet à attendre (une absence puis un retour) au lieu d'abandonner.
            phase = .failed(String(localized: "Visage non reconnu"))
            videoQueue.async {
                let saw = self.sawFaceThisScan
                DispatchQueue.main.async { if saw { self.countFailure() } }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                guard LockScreenController.shared.isLocked else { return }
                self.phase = .idle
                self.startPresenceWatch()
            }
            videoQueue.async { self.analysisPurpose = .none }
            return
        }
        fail(purpose == .enroll ? String(localized: "Enregistrement interrompu") : String(localized: "Visage non reconnu"))
    }

    private func fail(_ message: String) {
        stopCamera()
        phase = .failed(message)
        Diagnostics.log("Face Unlock : \(message)")
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            if case .failed = self.phase { self.phase = .idle; self.purpose = .none }
        }
    }

    private func stopCamera() {
        timeoutWork?.cancel()
        wakeTimer?.invalidate()
        videoQueue.async {
            self.analysisPurpose = .none
            if self.session.isRunning { self.session.stopRunning() }
        }
        faceVisible = false
    }

    private func configure() {
        session.beginConfiguration()
        session.inputs.forEach { session.removeInput($0) }
        session.outputs.forEach { session.removeOutput($0) }
        session.sessionPreset = .high
        // Caméra externe (USB, ex. Logitech) en priorité, puis caméra intégrée, puis iPhone (Continuity).
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.external, .builtInWideAngleCamera, .continuityCamera],
            mediaType: .video, position: .unspecified)
        let device = discovery.devices.first(where: { $0.deviceType == .external })
            ?? discovery.devices.first(where: { $0.deviceType == .builtInWideAngleCamera })
            ?? discovery.devices.first
            ?? AVCaptureDevice.default(for: .video)
        Diagnostics.log("Face Unlock : caméra « \(device?.localizedName ?? "aucune") »", key: "camera")
        if let device, let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
            session.addInput(input)
        }
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: videoQueue)
        if session.canAddOutput(output) { session.addOutput(output) }
        session.commitConfiguration()
        configured = !session.inputs.isEmpty
    }

    // MARK: - Analyse (file vidéo)

    private struct FaceSample {
        let print: VNFeaturePrintObservation
        let yaw: Double
        let eyeOpenness: Double?
        /// Décalage du nez par rapport au milieu des yeux, en fraction de la largeur du visage.
        let turn: Double
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        frameCounter += 1
        guard analysisPurpose != .none, let pixels = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        if analysisPurpose == .presence {
            // Détection légère (~5 fois par seconde) : y a-t-il un visage ?
            guard frameCounter % 6 == 0 else { return }
            watchPresence(Self.hasFace(pixels))
            return
        }
        guard frameCounter % 3 == 0 else { return }

        guard let sample = analyze(pixels) else {
            DispatchQueue.main.async { if self.faceVisible { self.faceVisible = false } }
            return
        }
        DispatchQueue.main.async { if !self.faceVisible { self.faceVisible = true } }

        // Vivacité : clignement (yeux ouverts → fermés) ou mouvement de tête.
        if let eyes = sample.eyeOpenness {
            if eyes > 0.22 { eyesWereOpen = true }
            if eyesWereOpen && eyes < 0.12 { blinkSeen = true }
        }
        yawRange = (min(yawRange.min, sample.yaw), max(yawRange.max, sample.yaw))
        var alive = blinkSeen || (yawRange.max - yawRange.min) > 0.18
        sawFaceThisScan = true
        // Geste tiré au sort (réglage) : une image retournée inverse la gauche et la droite.
        var instruction: String?
        var wrongGesture = false
        if analysisPurpose != .enroll && Prefs.shared.faceRandomGesture {
            let turn = connection.isVideoMirrored ? -sample.turn : sample.turn
            let result = challenge.update(turn: turn, eyes: sample.eyeOpenness)
            alive = result == .passed
            wrongGesture = result == .failed
            instruction = result == .passed ? String(localized: "Geste reconnu") : challenge.gesture.instruction
        }

        switch analysisPurpose {
        case .enroll:
            pending.append(sample.print)
            let bucket = Int(((sample.yaw + 0.6) / 1.2 * Double(Self.yawBuckets)).rounded(.down))
            coveredBuckets.insert(min(max(bucket, 0), Self.yawBuckets - 1))
            // Progression : nombre d'images et diversité des angles.
            let byCount = Double(pending.count) / Double(Self.enrollTarget)
            let byAngles = Double(coveredBuckets.count) / Double(Self.yawBuckets / 2)
            let progress = min(1, min(byCount, max(byAngles, byCount * 0.6)))
            let hint = coveredBuckets.count < 3 ? String(localized: "Tournez lentement la tête à gauche puis à droite") : String(localized: "Encore un peu…")
            DispatchQueue.main.async {
                self.enrollProgress = progress
                self.hint = hint
            }
            if progress >= 1 { finishEnrollment() }

        case .unlockMac, .test:
            let distance = enrolled.compactMap { e -> Float? in
                var d: Float = 0
                return (try? e.computeDistance(&d, to: sample.print)) != nil ? d : nil
            }.min() ?? .infinity
            let threshold = Float(Prefs.shared.faceThreshold)
            consecutiveMatches = distance < threshold ? consecutiveMatches + 1 : 0
            DispatchQueue.main.async {
                self.lastDistance = distance
                self.livenessOK = alive
                if let instruction { self.hint = instruction }
            }
            if wrongGesture {
                if analysisPurpose == .test { newAttempt(); return }
                analysisPurpose = .none
                DispatchQueue.main.async {
                    self.countFailure()
                    self.fail(String(localized: "Geste incorrect"))
                }
                return
            }
            let livenessRequired = Prefs.shared.faceRequireLiveness || Prefs.shared.faceRandomGesture
            if analysisPurpose != .test && consecutiveMatches >= 2 && (alive || !livenessRequired) {
                let purpose = analysisPurpose
                analysisPurpose = .none
                DispatchQueue.main.async { self.matched(purpose) }
            }
        case .none, .presence:
            break
        }
    }

    private static func hasFace(_ pixels: CVPixelBuffer) -> Bool {
        let request = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up).perform([request])
        return request.results?.contains(where: { $0.boundingBox.width > 0.1 }) ?? false
    }

    /// Le scan part comme sur un iPhone : quand vous touchez le clavier ou la souris (ou le trackpad)
    /// devant le Mac verrouillé, ou quand vous revenez après au moins 4 s d'absence.
    /// Rester assis sans rien toucher juste après avoir verrouillé ne déverrouille donc pas.
    private func watchPresence(_ face: Bool) {
        let now = Date()
        if !presenceArmed, now.timeIntervalSince(watchStarted) > 2.5 {
            if Self.secondsSinceInput < 1.2 {
                presenceArmed = true
                Diagnostics.log("Face Unlock : clavier ou souris touché, scan dès qu'un visage est vu")
            }
        }
        if face {
            lastFaceSeen = now
            absentSince = nil
            guard presenceArmed else { return }
            presenceArmed = false
            analysisPurpose = .unlockMac
            consecutiveMatches = 0
            eyesWereOpen = false
            blinkSeen = false
            yawRange = (.infinity, -.infinity)
            newAttempt()
            Diagnostics.log("Face Unlock : retour détecté, scan")
            DispatchQueue.main.async {
                self.purpose = .unlockMac
                self.phase = .scanning
                self.hint = String(localized: "Regardez l'écran et clignez des yeux")
                let work = DispatchWorkItem { self.scanTimedOut() }
                self.timeoutWork?.cancel()
                self.wakeTimer?.invalidate()
                self.timeoutWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
            }
        } else {
            if absentSince == nil { absentSince = now }
            if !presenceArmed, let since = absentSince, now.timeIntervalSince(since) >= 4 {
                presenceArmed = true
                Diagnostics.log("Face Unlock : absence constatée, en attente de votre retour")
            }
        }
    }

    private func analyze(_ pixels: CVPixelBuffer) -> FaceSample? {
        let landmarks = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up)
        try? handler.perform([landmarks])
        guard let face = landmarks.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }),
              face.boundingBox.width > 0.12 else { return nil }

        let image = CIImage(cvPixelBuffer: pixels)
        let w = image.extent.width, h = image.extent.height
        var box = VNImageRectForNormalizedRect(face.boundingBox, Int(w), Int(h))
        box = box.insetBy(dx: -box.width * 0.12, dy: -box.height * 0.12).intersection(image.extent)
        // Visage redressé (inclinaison annulée) et en niveaux de gris : comparaison plus stable.
        var crop = image.cropped(to: box)
        if let roll = face.roll?.doubleValue {
            let center = CGPoint(x: box.midX, y: box.midY)
            crop = crop.transformed(by: CGAffineTransform(translationX: -center.x, y: -center.y)
                .concatenating(CGAffineTransform(rotationAngle: -roll))
                .concatenating(CGAffineTransform(translationX: center.x, y: center.y)))
                .cropped(to: box)
        }
        crop = crop.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.1])
        guard let cg = ciContext.createCGImage(crop, from: box) else { return nil }

        let printRequest = VNGenerateImageFeaturePrintRequest()
        try? VNImageRequestHandler(cgImage: cg, orientation: .up).perform([printRequest])
        guard let print = printRequest.results?.first else { return nil }

        return FaceSample(print: print, yaw: face.yaw?.doubleValue ?? 0, eyeOpenness: Self.eyeOpenness(face.landmarks),
                          turn: Self.noseOffset(face.landmarks))
    }

    private static func noseOffset(_ landmarks: VNFaceLandmarks2D?) -> Double {
        func meanX(_ region: VNFaceLandmarkRegion2D?) -> Double? {
            guard let pts = region?.normalizedPoints, !pts.isEmpty else { return nil }
            return pts.map { Double($0.x) }.reduce(0, +) / Double(pts.count)
        }
        guard let nose = meanX(landmarks?.nose), let left = meanX(landmarks?.leftEye),
              let right = meanX(landmarks?.rightEye) else { return 0 }
        return nose - (left + right) / 2
    }

    /// Ouverture moyenne des yeux (hauteur / largeur du contour de l'œil).
    private static func eyeOpenness(_ landmarks: VNFaceLandmarks2D?) -> Double? {
        func ratio(_ region: VNFaceLandmarkRegion2D?) -> Double? {
            guard let pts = region?.normalizedPoints, pts.count > 3 else { return nil }
            let xs = pts.map(\.x), ys = pts.map(\.y)
            let width = Double((xs.max() ?? 0) - (xs.min() ?? 0))
            guard width > 0 else { return nil }
            return Double((ys.max() ?? 0) - (ys.min() ?? 0)) / width
        }
        let values = [ratio(landmarks?.leftEye), ratio(landmarks?.rightEye)].compactMap { $0 }
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    private func finishEnrollment() {
        let prints = pending
        analysisPurpose = .none
        // Calibrage : distances entre les images de votre propre visage → seuil adapté.
        var distances: [Float] = []
        for i in prints.indices {
            for j in prints.indices where j > i {
                var d: Float = 0
                if (try? prints[i].computeDistance(&d, to: prints[j])) != nil { distances.append(d) }
            }
        }
        let mean = distances.isEmpty ? 0.5 : distances.reduce(0, +) / Float(distances.count)
        let variance = distances.isEmpty ? 0 : distances.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Float(distances.count)
        let threshold = Double(min(max(mean + sqrt(variance), 0.25), 0.95))
        enrolled = prints

        let saved = (try? NSKeyedArchiver.archivedData(withRootObject: prints, requiringSecureCoding: true))
            .map { Keychain.set($0, for: Self.printsAccount) } ?? false
        Diagnostics.log(String(format: "Face Unlock : visage enregistré (%d images, distance moyenne %.2f, seuil %.2f)", prints.count, mean, threshold))
        DispatchQueue.main.async {
            guard saved else { self.fail(String(localized: "Le Trousseau a refusé l'enregistrement")); return }
            Prefs.shared.faceThreshold = threshold
            self.isEnrolled = true
            self.enrollProgress = 1
            self.hint = String(localized: "Visage enregistré")
            self.stopCamera()
            self.phase = .matched
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if self.phase == .matched { self.phase = .idle; self.purpose = .none }
            }
        }
    }

    private func matched(_ purpose: Purpose) {
        stopCamera()
        phase = .matched
        hint = String(localized: "Reconnu")
        Diagnostics.log("Face Unlock : visage reconnu (\(purpose))")
        switch purpose {
        case .unlockMac where LockScreenController.shared.isLocked:
            typePasswordOnLockScreen()
        default:
            break
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            if self.phase == .matched { self.phase = .idle; self.purpose = .none }
        }
    }

    // MARK: - Saisie du mot de passe

    static var hasAccessibility: Bool { AXIsProcessTrusted() }

    static func requestAccessibility() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    private func typePasswordOnLockScreen() {
        guard Self.hasAccessibility else {
            fail(String(localized: "Autorisez Platine dans Accessibilité"))
            return
        }
        guard let data = Keychain.get(Self.passwordAccount), let password = String(data: data, encoding: .utf8) else {
            fail(String(localized: "Mot de passe non enregistré"))
            return
        }
        // Réveille l'écran et fait apparaître le champ mot de passe.
        var assertion: IOPMAssertionID = 0
        IOPMAssertionDeclareUserActivity("Platine Face Unlock" as CFString, kIOPMUserActiveLocal, &assertion)

        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + 0.4) {
            if !KeystrokeInjector.typeAndReturn(password, canContinue: { LockScreenController.sessionIsLocked }) {
                Diagnostics.log("Face Unlock : Mac déjà déverrouillé ou écran de verrouillage introuvable, saisie abandonnée")
            }
        }
    }
}
