import SwiftUI
import LocalAuthentication
import Combine
import ServiceManagement

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, permissions, island, lyrics, desktop, glow, lock, face, weather, sounds, diary, mac, support
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return String(localized: "Général")
        case .permissions: return String(localized: "Autorisations")
        case .mac: return String(localized: "Ce Mac")
        case .island: return String(localized: "Île")
        case .lyrics: return String(localized: "Paroles")
        case .desktop: return String(localized: "Bureau")
        case .glow: return String(localized: "Beat Glow")
        case .lock: return String(localized: "Écran verrouillé")
        case .face: return String(localized: "Face Unlock")
        case .weather: return String(localized: "Météo")
        case .sounds: return String(localized: "Sons du clavier")
        case .diary: return String(localized: "Journal d'écoute")
        case .support: return String(localized: "Soutenir Platine")
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .permissions: return "hand.raised"
        case .mac: return "desktopcomputer"
        case .island: return "capsule.portrait"
        case .lyrics: return "quote.bubble"
        case .desktop: return "record.circle"
        case .glow: return "rays"
        case .lock: return "lock"
        case .face: return "faceid"
        case .weather: return "cloud.sun"
        case .sounds: return "keyboard"
        case .diary: return "book"
        case .support: return "heart"
        }
    }
}

struct SettingsView: View {
    @State private var section: SettingsSection
    init(section: SettingsSection = .general) { _section = State(initialValue: section) }

    var body: some View {
        NavigationSplitView {
            List(SettingsSection.allCases, selection: $section) { s in
                Label(s.title, systemImage: s.symbol).tag(s)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 200)
        } detail: {
            ScrollView {
                Group {
                    switch section {
                    case .general: GeneralSettings()
                    case .permissions: PermissionsSettings()
                    case .mac: MacSettings()
                    case .island: IslandSettings()
                    case .lyrics: LyricsSettings()
                    case .desktop: DesktopSettings()
                    case .glow: GlowSettings()
                    case .lock: LockSettings()
                    case .face: FaceSettings()
                    case .weather: WeatherSettings()
                    case .sounds: SoundSettings()
                    case .diary: DiarySettings()
                    case .support: SupportSettings()
                    }
                }
                .padding(.vertical, 8)
            }
            .navigationTitle(section.title)
        }
        .frame(minWidth: 760, minHeight: 540)
    }
}

// MARK: - Composants

private struct ScreenPicker: View {
    let title: String
    @Binding var selection: String

    var body: some View {
        Picker(title, selection: $selection) {
            Text(String(localized: "Automatique (écran avec encoche)")).tag("")
            ForEach(NSScreen.screens, id: \.localizedName) { s in
                Text(s.localizedName).tag(s.localizedName)
            }
        }
    }
}

private struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double? = nil
    var format: (Double) -> String = { String(format: "%.0f", $0) }

    var body: some View {
        LabeledContent(title) {
            HStack {
                if let step {
                    Slider(value: $value, in: range, step: step)
                } else {
                    Slider(value: $value, in: range)
                }
                Text(format(value)).monospacedDigit().frame(width: 56, alignment: .trailing).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Général

private struct GeneralSettings: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var music = MusicController.shared
    @ObservedObject var audio = AudioLevelMonitor.shared
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Ouvrir Platine à l'ouverture de session"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, on in
                        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
                        catch { launchAtLogin = SMAppService.mainApp.status == .enabled }
                    }
                Picker("Lecteur", selection: $prefs.preferredPlayer) {
                    ForEach(PreferredPlayer.allCases) { Text($0.label).tag($0) }
                }
            }
            Section(String(localized: "En ce moment")) {
                if let t = music.track {
                    LabeledContent("Morceau", value: "\(t.title) — \(t.artist)")
                    LabeledContent("Source", value: t.source.label)
                } else {
                    Text(String(localized: "Lancez un morceau dans Spotify ou Musique.")).foregroundStyle(.secondary)
                }
                if let err = music.lastError {
                    Text(err).font(.caption).foregroundStyle(.orange)
                    PermissionRow(kind: .spotify)
                    PermissionRow(kind: .music)
                }
            }
            Section {
                Toggle(String(localized: "Suivre le vrai rythme de la musique"), isOn: $prefs.useAudioCapture)
                if prefs.useAudioCapture {
                    if audio.isCapturing {
                        Label("Écoute du son active", systemImage: "waveform").foregroundStyle(.green)
                    } else if let err = audio.captureError {
                        Text(err).font(.caption).foregroundStyle(.orange)
                    } else {
                        Text(String(localized: "L'écoute démarre dès qu'un morceau joue.")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Rythme")
            } footer: {
                Text(String(localized: "Platine écoute le son du Mac (sans l'enregistrer) pour animer le visualiseur, le Beat Glow et les fonds. macOS demande l'autorisation « Enregistrement audio » la première fois. Sans elle, un rythme simulé est utilisé."))
            }
            Section {
                Toggle(String(localized: "Vidéos YouTube du navigateur"), isOn: $prefs.browserVideosEnabled)
            } footer: {
                Text(String(localized: "Quand ni Spotify ni Musique ne jouent, Platine affiche la vidéo YouTube ouverte dans Safari, Chrome, Arc, Brave ou Edge. Lecture/pause et suivant passent par les touches multimédia."))
            }
            Section {
                Toggle(String(localized: "Sons de l'interface"), isOn: $prefs.uiSoundsEnabled)
                Button(String(localized: "Rouvrir l'assistant de bienvenue…")) { (NSApp.delegate as? AppDelegate)?.openWelcome() }
            } footer: {
                Text(String(localized: "Petits sons discrets : clic des boutons, ouverture de l'île, diamant qui se pose sur le disque. Les autorisations et l'état de ce Mac sont dans « Autorisations » et « Ce Mac »."))
            }
            Section {
                Toggle(String(localized: "Raccourcis clavier"), isOn: $prefs.shortcutsEnabled)
                LabeledContent(String(localized: "Ouvrir ou fermer l'île"), value: "⌃⌥P")
                LabeledContent("Lecture / pause", value: "⌃⌥Espace")
                LabeledContent(String(localized: "Paroles en grand (Scène)"), value: "⌃⌥L")
                Toggle(String(localized: "Publier le morceau en cours pour les scripts (JSON)"), isOn: $prefs.exportNowPlaying)
                if prefs.exportNowPlaying {
                    Button(String(localized: "Afficher now-playing.json")) {
                        NSWorkspace.shared.activateFileViewerSelecting([NowPlayingExport.fileURL])
                    }
                }
            } header: {
                Text(String(localized: "Clavier, Raccourcis et Siri"))
            } footer: {
                Text(String(localized: "Dans l'app Raccourcis (et avec Siri ou Spotlight), Platine propose : lecture/pause, morceau suivant ou précédent, « Qu'est-ce qui passe ? », minuterie de sommeil, et la carte « J'écoute » à partager."))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Île

private struct IslandSettings: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Afficher l'île"), isOn: $prefs.islandEnabled)
                ScreenPicker(title: String(localized: "Écran"), selection: $prefs.islandScreen)
                Toggle(String(localized: "S'ouvre au survol (sinon au clic)"), isOn: $prefs.islandExpandOnHover)
                Toggle(String(localized: "Se cache quand rien ne joue"), isOn: $prefs.islandHideWhenIdle)
            }
            Section("Apparence") {
                SliderRow(title: String(localized: "Largeur ouverte"), value: $prefs.islandWidth, range: 360...640, step: 10) { "\(Int($0)) pt" }
                SliderRow(title: String(localized: "Largeur des ailes"), value: $prefs.islandWingWidth, range: 30...90, step: 2) { "\(Int($0)) pt" }
                SliderRow(title: String(localized: "Arrondi"), value: $prefs.islandCornerRadius, range: 10...40, step: 1) { "\(Int($0))" }
                Toggle(String(localized: "Couleur tirée de la pochette"), isOn: $prefs.islandUseArtworkColor)
                if #available(macOS 26, *) {
                    Toggle(String(localized: "Liquid Glass (macOS 26)"), isOn: $prefs.liquidGlass)
                }
                if !prefs.islandUseArtworkColor {
                    ColorPicker("Couleur d'accent", selection: hexColorBinding($prefs.islandAccentHex), supportsOpacity: false)
                }
            }
            Section(String(localized: "Onglets de l'île ouverte")) {
                Toggle("Agenda (Calendrier)", isOn: $prefs.calendarEnabled)
                Toggle(String(localized: "Météo"), isOn: $prefs.weatherEnabled)
                Toggle("Minuteur", isOn: $prefs.timerEnabled)
                Toggle(String(localized: "Étagère (glisser des fichiers, AirDrop)"), isOn: $prefs.shelfEnabled)
                Toggle(String(localized: "Miroir (caméra)"), isOn: $prefs.mirrorEnabled)
            }
            Section {
                Toggle(String(localized: "Aperçu du nouveau morceau"), isOn: $prefs.islandPeekOnTrackChange)
                Toggle(String(localized: "Volume et charge dans l'île"), isOn: $prefs.islandSystemHUD)
                Toggle(String(localized: "Retour haptique à l'ouverture (trackpad)"), isOn: $prefs.islandHaptics)
            } header: {
                Text("Comportement")
            } footer: {
                Text(String(localized: "Gestes sur l'île : glisser vers le bas pour l'ouvrir, vers le haut pour la fermer, sur le côté pour changer d'onglet. Cliquer sur le titre ou la pochette ouvre l'app qui joue."))
            }
            Section("Contenu") {
                Toggle(String(localized: "Visualiseur dans l'aile droite"), isOn: $prefs.islandShowVisualizer)
                Toggle(String(localized: "Ligne de paroles quand l'île est ouverte"), isOn: $prefs.islandShowLyricLine)
                Toggle(String(localized: "AirPods à la connexion"), isOn: $prefs.islandShowAirPods)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Paroles

private struct LyricsSettings: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var store = LyricsStore.shared
    @ObservedObject var music = MusicController.shared

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Paroles"), isOn: $prefs.lyricsEnabled)
                Picker("Style", selection: $prefs.lyricsStyle) {
                    ForEach(LyricsStyle.allCases) { Text($0.label).tag($0) }
                }
                SliderRow(title: String(localized: "Taille"), value: $prefs.lyricsFontSize, range: 16...60, step: 1) { "\(Int($0)) pt" }
                SliderRow(title: String(localized: "Décalage"), value: $prefs.lyricsOffsetMs, range: -2000...2000, step: 50) {
                    String(format: "%+.2f s", $0 / 1000)
                }
                Toggle(String(localized: "Caler automatiquement sur la voix"), isOn: $prefs.lyricsAutoSync)
                Toggle(String(localized: "Sur le bureau"), isOn: $prefs.lyricsOnDesktop)
                Toggle(String(localized: "Sur l'écran verrouillé"), isOn: $prefs.lyricsOnLockScreen)
            } footer: {
                Text(String(localized: "Paroles fournies par LRCLIB (lrclib.net), une bibliothèque publique. Le décalage avance ou retarde les paroles si elles ne tombent pas juste.\n\nCalage automatique : à la première écoute d'un morceau, Platine compare pendant 40 s l'énergie de la voix (des niveaux, jamais du son enregistré) aux débuts de mots prévus, et corrige le décalage s'il est sûr de lui. Il faut l'autorisation « Enregistrement audio ». Un réglage à la main dans l'île reste prioritaire."))
            }
            Section {
                Picker(String(localized: "Style de la Scène"), selection: $prefs.stageStyle) {
                    ForEach(StageStyle.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
                Button(String(localized: "Ouvrir la Scène")) { LyricsStageController.shared.open() }
            } header: {
                Text(String(localized: "Paroles en grand (Scène)"))
            } footer: {
                Text(String(localized: "Plein écran : défilement façon Musique d'Apple (cliquez une ligne pour y aller), constellations sur tout le morceau, ou karaoké géant qui bat au rythme. ⌃⌥L l'ouvre de n'importe où ; Échap la ferme, S change de style."))
            }
            Section(String(localized: "Aperçu")) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14).fill(Color.black)
                    LyricsView(style: prefs.lyricsStyle, fontSize: min(prefs.lyricsFontSize, 34),
                               accent: Color(nsColor: music.accentColor))
                        .padding()
                    if store.status == .idle || store.status == .loading {
                        Text(store.status == .loading ? String(localized: "Recherche des paroles…") : String(localized: "Lancez un morceau pour voir l'aperçu"))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .frame(height: 170)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Bureau

private struct DesktopSettings: View {
    @ObservedObject var prefs = Prefs.shared

    /// Le mode d'emploi de l'appareil choisi.
    private var help: String {
        switch prefs.desktopStyle {
        case .turntable:
            return String(localized: "Marche/arrêt ou levier : lecture et pause. Posez le bras sur le disque pour aller à ce moment du morceau, reposez-le sur son support pour mettre en pause. Vous pouvez aussi tourner le disque à la main.")
        case .cassette:
            return String(localized: "Touches à piano : lecture, pause, morceau précédent ou suivant, éjection. La molette « Niveau » règle le volume du Mac.")
        case .reel:
            return String(localized: "Glissez une bobine en rond pour avancer (sens inverse des aiguilles) ou reculer. La vitesse 9,5 / 19 change seulement la rotation des bobines.")
        case .cd:
            return String(localized: "OPEN/CLOSE lève le couvercle ; couvercle levé, cliquez sur le disque pour le retourner. La barre de l'afficheur permet de se déplacer dans le morceau.")
        case .portableCD:
            return String(localized: "Levier : précédent, lecture, suivant. Le loquet OPEN ouvre le couvercle, HOLD verrouille le levier.")
        case .minidisc:
            return String(localized: "Touches ou télécommande pour piloter. La molette sur le côté avance dans le morceau, OPEN éjecte la cartouche.")
        case .wheel:
            return String(localized: "Glissez en cercle sur la molette pour avancer dans le morceau. MENU ouvre la liste des vues, HOLD verrouille tout.")
        case .stick:
            return String(localized: "Le pavé pilote la lecture, la touche VUE change de page. Cliquez sur le capuchon pour découvrir la prise.")
        case .radio:
            return String(localized: "Faites glisser l'aiguille du cadran ou la molette RECHERCHE pour vous déplacer. La molette VOLUME règle le volume du Mac.")
        case .jukebox:
            return String(localized: "Précédent, lecture, suivant : le bras va chercher un disque à chaque nouveau morceau. Les touches A à H et 1 à 8 sont décoratives.")
        case .sleeve: return String(localized: "Cliquez sur la pochette pour mettre en pause.")
        case .aura, .scene: return String(localized: "Ce fond remplit l'écran derrière vos fenêtres.")
        case .off: return String(localized: "Aucun appareil sur le bureau.")
        }
    }

    var body: some View {
        Form {
            Section {
                DeviceGallery(selection: $prefs.desktopStyle, finish: prefs.deviceFinish)
                if prefs.desktopStyle.hasFinish {
                    Picker("Finition", selection: $prefs.deviceFinish) {
                        ForEach(DeviceFinish.allCases) { Text($0.label).tag($0) }
                    }
                }
            } footer: {
                if prefs.desktopStyle.deviceClass != nil || prefs.desktopStyle == .turntable {
                    Text(help + String(localized: " Avec une vidéo dans le navigateur, on ne peut pas se déplacer dans le morceau."))
                } else {
                    Text(help)
                }
            }
            Section {
                Button(String(localized: "Ouvrir les réglages de concentration")) {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Focus-Settings.extension") {
                        NSWorkspace.shared.open(url)
                    }
                }
            } header: {
                Text(String(localized: "Une ambiance par mode de concentration"))
            } footer: {
                Text(String(localized: "Choisissez un mode (Travail, Sommeil, Personnel…), puis « Filtres de concentration » › « Ajouter un filtre » › Platine. Vous y réglez l'appareil, sa finition et le fond d'écran. Quand le mode se termine, vos réglages habituels reviennent. Les modes activés sur votre iPhone suivent aussi, si « Partager entre les appareils » est activé."))
            }
            Section("Disposition") {
                ScreenPicker(title: String(localized: "Écran"), selection: $prefs.desktopScreen)
                Picker("Position", selection: $prefs.desktopPosition) {
                    ForEach(DesktopPosition.allCases) { Text($0.label).tag($0) }
                }
                SliderRow(title: String(localized: "Taille"), value: $prefs.desktopScale, range: 0.5...1.6) { "\(Int($0 * 100)) %" }
                if prefs.desktopStyle == .turntable || prefs.desktopStyle == .sleeve {
                    SliderRow(title: String(localized: "Vitesse du disque"), value: $prefs.desktopSpinRPM, range: 10...78, step: 0.1) {
                        String(format: "%.1f tr/min", $0)
                    }
                }
                Toggle(String(localized: "Cacher quand la musique est en pause"), isOn: $prefs.desktopHideWhenPaused)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Beat Glow

private struct GlowSettings: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Beat Glow"), isOn: $prefs.glowEnabled)
                ScreenPicker(title: String(localized: "Écran"), selection: $prefs.glowScreen)
                SliderRow(title: String(localized: "Épaisseur"), value: $prefs.glowThickness, range: 2...30, step: 1) { "\(Int($0)) pt" }
                SliderRow(title: String(localized: "Intensité"), value: $prefs.glowIntensity, range: 0.1...1) { "\(Int($0 * 100)) %" }
                Toggle(String(localized: "Couleurs de la pochette"), isOn: $prefs.glowUseArtworkColor)
                if !prefs.glowUseArtworkColor {
                    ColorPicker("Couleur", selection: hexColorBinding($prefs.glowColorHex), supportsOpacity: false)
                }
            } footer: {
                Text(String(localized: "Une ligne de lumière fait le tour de l'écran, au rythme de la musique. Elle ne bloque jamais les clics."))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Écran verrouillé

private struct LockSettings: View {
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Musique sur l'écran verrouillé"), isOn: $prefs.lockEnabled)
                Picker("Afficher", selection: $prefs.lockStyle) {
                    ForEach(LockStyle.allCases) { Text($0.label).tag($0) }
                }
                Picker("Position", selection: $prefs.lockCardPosition) {
                    ForEach(LockCardPosition.allCases) { Text($0.label).tag($0) }
                }
                if prefs.lockStyle == .card {
                    Toggle(String(localized: "Grande pochette"), isOn: $prefs.lockLargeArtwork)
                }
                Toggle(String(localized: "Paroles"), isOn: $prefs.lyricsOnLockScreen)
            } footer: {
                Text(String(localized: "macOS affiche déjà l'heure et son propre lecteur en haut de l'écran verrouillé, votre photo et le mot de passe en bas. Platine se place entre les deux et ne les recouvre jamais. « Paroles seulement » complète le lecteur d'Apple sans le doubler.\n\nExpérimental : macOS ne prévoit pas d'API pour l'écran verrouillé. Platine passe par un framework privé (SkyLight) ; si une mise à jour de macOS le bloque, rien n'apparaîtra."))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Face Unlock

private struct FaceSettings: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var face = FaceUnlockService.shared
    @State private var password = ""
    @State private var passwordError = false
    /// Vrai après Touch ID ou le mot de passe du Mac : les réglages sensibles sont modifiables.
    @State private var unlocked = false
    @FocusState private var passwordFocused: Bool
    @ObservedObject private var perms = Permissions.shared
    @State private var hasCamera = !SystemInfo.current().cameras.isEmpty
    private var accessibility: Bool { perms.state(.accessibility) == .granted }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 14) {
                    FaceScanRing(phase: face.phase, progress: face.enrollProgress, size: 170) {
                        if face.phase == .enrolling || face.purpose == .test && face.phase == .scanning {
                            FaceCameraPreview()
                        } else {
                            FaceGlyph(phase: face.phase)
                        }
                    }
                    Text(statusText).font(.headline)
                    Text(subtitleText).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            if !hasCamera {
                Section {
                    Label("Aucune caméra détectée. Branchez une webcam USB ou approchez un iPhone (Caméra de Continuité), puis rouvrez cette page.", systemImage: "video.slash")
                        .foregroundStyle(.orange)
                }
            }

            Section {
                if unlocked {
                    Label("Réglages déverrouillés", systemImage: "lock.open.fill").foregroundStyle(.secondary)
                } else {
                    LabeledContent(String(localized: "Réglages protégés")) {
                        Button(String(localized: "Déverrouiller…"), action: unlock)
                    }
                    Text(String(localized: "Touch ID ou le mot de passe du Mac, pour enregistrer un visage, activer Face Unlock ou assouplir la reconnaissance."))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("1. Autorisations") {
                PermissionRow(kind: .accessibility)
                PermissionRow(kind: .camera)
            }

            Section(String(localized: "2. Mot de passe de session")) {
                if face.hasPassword {
                    LabeledContent(String(localized: "Mot de passe")) {
                        HStack {
                            Label("Vérifié, dans le Trousseau", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            Button("Effacer", role: .destructive) { face.deletePassword() }
                        }
                    }
                } else {
                    LabeledContent(String(localized: "Mot de passe de ce Mac")) {
                        SecureField("", text: $password, prompt: Text(String(localized: "Celui de votre session")))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(minWidth: 220, maxWidth: 280)
                            .focused($passwordFocused)
                            .onSubmit(save)
                    }
                    HStack {
                        Text(String(localized: "Vérifié par macOS avant d'être rangé dans le Trousseau.")).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button(String(localized: "Vérifier et enregistrer"), action: save)
                            .buttonStyle(.borderedProminent)
                            .disabled(password.isEmpty)
                    }
                    if passwordError {
                        Text(String(localized: "Ce n'est pas le mot de passe de cette session : rien n'a été enregistré."))
                            .font(.caption).foregroundStyle(.red)
                    }
                }
            }

            Section(String(localized: "3. Votre visage")) {
                HStack {
                    Button(face.isEnrolled ? String(localized: "Réenregistrer mon visage") : String(localized: "Enregistrer mon visage")) { face.startEnrollment() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!unlocked || face.phase == .enrolling)
                    if face.isEnrolled {
                        Button(face.phase == .scanning && face.purpose == .test ? String(localized: "Arrêter le test") : "Tester") {
                            if face.phase == .scanning { face.stop() } else { face.startScan(for: .test, timeout: 30) }
                        }
                        Button("Supprimer", role: .destructive) { face.deleteEnrollment() }
                    }
                }
                if face.purpose == .test, face.phase == .scanning, let d = face.lastDistance, d.isFinite {
                    LabeledContent("Correspondance") {
                        Text(Double(d) < prefs.faceThreshold ? "Reconnu ✓" : String(localized: "Pas reconnu"))
                            .foregroundStyle(Double(d) < prefs.faceThreshold ? .green : .red)
                    }
                    LabeledContent(String(localized: "Vivacité (clignement ou mouvement)")) {
                        Text(face.livenessOK ? "Vue ✓" : (prefs.faceRandomGesture ? face.hint : String(localized: "Clignez des yeux…")))
                            .foregroundStyle(face.livenessOK ? .green : .secondary)
                    }
                }
            }

            Section("Utilisation") {
                Toggle(String(localized: "Déverrouiller le Mac en le regardant"), isOn: $prefs.faceUnlockEnabled)
                    .disabled(!unlocked && !prefs.faceUnlockEnabled)   // désactiver reste toujours possible
                if prefs.faceUnlockEnabled && !face.missingSteps.isEmpty {
                    Label(String(localized: "Face Unlock ne peut pas démarrer : il manque \(face.missingSteps.joined(separator: ", "))."),
                          systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                } else if prefs.faceUnlockEnabled {
                    HStack {
                        Label("Prêt", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Spacer()
                        Button(String(localized: "Verrouiller pour essayer")) { LockScreenController.lockNow() }
                    }
                }
                Toggle(String(localized: "Exiger un clignement ou un mouvement de tête (anti-photo)"), isOn: $prefs.faceRequireLiveness)
                    .disabled(!unlocked && prefs.faceRequireLiveness)
                Toggle(String(localized: "Demander un geste tiré au sort (contre les vidéos)"), isOn: $prefs.faceRandomGesture)
                    .disabled(!unlocked && prefs.faceRandomGesture)
                Text(String(localized: "Tourner la tête d'un côté ou cligner des yeux, selon le tirage. Essayez d'abord avec « Tester ». Après \(FaceUnlockService.maxFailures) échecs, il faut taper le mot de passe."))
                    .font(.caption).foregroundStyle(.secondary)
                Picker(String(localized: "Pendant le scan"), selection: $prefs.faceUnlockMode) {
                    ForEach(FaceUnlockMode.allCases) { Text($0.label).tag($0) }
                }
                SliderRow(title: String(localized: "Exigence"), value: $prefs.faceThreshold, range: 0.2...1.0, step: 0.01) {
                    String(format: "%.2f", $0)
                }
                .disabled(!unlocked)
                Text(String(localized: "Le seuil est réglé automatiquement à l'enregistrement. Plus bas = plus strict. Mac verrouillé, la caméra s'allume ; la reconnaissance démarre quand vous touchez le clavier, la souris ou le trackpad, quand l'écran se rallume, ou quand vous revenez devant le Mac. Jamais au moment même où vous verrouillez. Sans personne à reconnaître, la caméra s'éteint au bout d'une minute ; une touche ou la souris la rallume."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Label {
                    Text(String(localized: "Ce n'est pas Face ID : sans capteur infrarouge ni de profondeur, la sécurité est moindre (le contrôle anti-photo aide, sans être infaillible). Le mot de passe et l'empreinte du visage restent dans le Trousseau du Mac ; aucune image n'est enregistrée ni envoyée."))
                } icon: {
                    Image(systemName: "exclamationmark.shield").foregroundStyle(.orange)
                }
                .font(.caption)
            }
        }
        .formStyle(.grouped)
        .onAppear { perms.refresh() }
        .onDisappear { unlocked = false }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in unlocked = false }
        .onReceive(LockScreenController.shared.$isLocked) { if $0 { unlocked = false } }
    }

    private func unlock() {
        LAContext().evaluatePolicy(.deviceOwnerAuthentication,
                                   localizedReason: String(localized: "modifier les réglages de Face Unlock")) { success, _ in
            DispatchQueue.main.async { if success { unlocked = true } }
        }
    }

    private func save() {
        passwordError = !face.savePassword(password)
        password = ""
    }

    private var statusText: String {
        switch face.phase {
        case .enrolling: return "Enregistrement…"
        case .scanning: return String(localized: "Recherche de votre visage…")
        case .matched: return face.purpose == .enroll ? String(localized: "Visage enregistré") : String(localized: "Reconnu")
        case .failed(let msg): return msg
        case .idle:
            if face.isReady && accessibility { return prefs.faceUnlockEnabled ? String(localized: "Face Unlock est prêt") : String(localized: "Prêt — activez-le ci-dessous") }
            return String(localized: "Configurez Face Unlock en 3 étapes")
        }
    }

    private var subtitleText: String {
        switch face.phase {
        case .enrolling, .scanning: return face.hint
        default:
            var missing: [String] = []
            if !accessibility { missing.append(String(localized: "l'Accessibilité")) }
            if !face.hasPassword { missing.append(String(localized: "le mot de passe")) }
            if !face.isEnrolled { missing.append(String(localized: "votre visage")) }
            return missing.isEmpty ? String(localized: "Regardez votre Mac pour le déverrouiller.") : String(localized: "Reste à faire : ") + missing.joined(separator: ", ")
        }
    }
}

// MARK: - Météo

private struct WeatherSettings: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var weather = WeatherService.shared

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Météo dans l'île"), isOn: $prefs.weatherEnabled)
                Toggle(String(localized: "Utiliser ma position"), isOn: $prefs.weatherUseLocation)
                TextField(prefs.weatherUseLocation ? String(localized: "Ville (si la position est indisponible)") : "Ville", text: $prefs.weatherCity)
                Picker(String(localized: "Unité"), selection: $prefs.weatherCelsius) {
                    Text("°C").tag(true)
                    Text("°F").tag(false)
                }
                .pickerStyle(.segmented)
                if let err = weather.error { Text(err).foregroundStyle(.orange) }
                if let c = weather.current {
                    LabeledContent(weather.cityName, value: "\(weather.format(c.temperature)) · \(WeatherService.label(for: c.code))")
                }
                Button("Actualiser") { weather.refresh() }
            } footer: {
                Text(String(localized: "Données Open-Meteo, sans compte ni clé. Seule la position approximative (ou le nom de la ville) est envoyée."))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Sons du clavier

private struct SoundSettings: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var keys = KeySoundService.shared
    @State private var testText = ""

    var body: some View {
        Form {
            Section {
                Picker("Son", selection: $prefs.keySoundProfile) {
                    ForEach(KeySoundProfile.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                SliderRow(title: String(localized: "Volume"), value: $prefs.keySoundVolume, range: 0...1) { "\(Int($0 * 100)) %" }
            } footer: {
                Text(String(localized: "Pour entendre les touches dans toutes les apps, Platine a besoin de l'autorisation Accessibilité."))
            }
            Section("Essayez") {
                HStack(spacing: 16) {
                    VStack {
                        Text(keys.mascotFace).font(.system(size: 44))
                        Text("Touche").font(.caption).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading) {
                        Text("\(keys.wordsPerMinute)").font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                        Text(String(localized: "mots par minute")).foregroundStyle(.secondary)
                    }
                }
                TextField(String(localized: "Tapez ici pour entendre les touches"), text: $testText, axis: .vertical)
                    .lineLimit(3...6)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Journal

private struct DiarySettings: View {
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var diary = ListeningDiary.shared
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section {
                Toggle(String(localized: "Tenir un journal d'écoute"), isOn: $prefs.diaryEnabled)
                LabeledContent(String(localized: "Morceaux notés"), value: "\(diary.entries.count)")
                HStack {
                    Button(String(localized: "Ouvrir le journal")) { (NSApp.delegate as? AppDelegate)?.openDiary() }
                    Button(String(localized: "Tout effacer"), role: .destructive) { confirmClear = true }
                }
            } footer: {
                Text(String(localized: "Le journal reste sur ce Mac, dans le dossier Application Support de Platine."))
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(String(localized: "Effacer tout le journal d'écoute ?"), isPresented: $confirmClear) {
            Button("Effacer", role: .destructive) { diary.clear() }
        }
    }
}

// MARK: - Soutenir

/// Platine est gratuite et open source : les dons sont libres, les autres coups de pouce aussi.
private struct SupportSettings: View {
    @ObservedObject var diary = ListeningDiary.shared
    private let repo = URL(string: "https://github.com/TEK-nologies/platine")!

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable().frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(String(localized: "Platine est gratuite, ouverte, et le restera."))
                            .font(.headline)
                        Text(diary.entries.isEmpty
                             ? String(localized: "Pas d'abonnement, pas de pub, rien n'est envoyé : juste de la musique sur votre Mac.")
                             : String(localized: "Elle a tourné pour \(diary.entries.count) écoutes. Pas d'abonnement, pas de pub, rien n'est envoyé."))
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                gift("cup.and.saucer.fill", String(localized: "Un café pour la platine"),
                     String(localized: "Elle tourne vite, il faut bien la tenir éveillée."))
                gift("opticaldisc.fill", String(localized: "Une face B"),
                     String(localized: "De quoi dessiner le prochain appareil, du bouton au dernier reflet."))
                gift("hifispeaker.2.fill", String(localized: "Un jukebox"),
                     String(localized: "Pour que les mises à jour continuent, longtemps."))
            } header: {
                Text(String(localized: "Un don, si ça vous fait plaisir"))
            } footer: {
                if Support.url == nil {
                    Text(String(localized: "La page de dons arrive bientôt. En attendant, il y a d'autres façons d'aider, juste en dessous."))
                } else {
                    Text(String(localized: "Le don est libre et ne débloque rien : Platine est la même pour tout le monde."))
                }
            }
            Section(String(localized: "Sans dépenser un euro")) {
                Link(destination: repo) { Label(String(localized: "Mettre une étoile sur GitHub"), systemImage: "star") }
                ShareLink(item: repo, message: Text(String(localized: "Platine : ta musique dans l'encoche du Mac, sur le bureau et sur l'écran verrouillé."))) {
                    Label(String(localized: "En parler à un ami"), systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderless)
                Link(destination: repo.appendingPathComponent("issues")) {
                    Label(String(localized: "Signaler un défaut ou proposer une idée"), systemImage: "bubble.left.and.exclamationmark.bubble.right")
                }
            }
        }
        .formStyle(.grouped)
    }

    private func gift(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(.orange).frame(width: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if Support.url != nil {
                Button(String(localized: "Offrir")) { Support.open() }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
