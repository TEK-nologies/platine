import SwiftUI

/// Assistant du premier lancement : présentation, ce Mac, autorisations, choix des fonctions.
/// Rouvrable depuis le menu de Platine (« Assistant de bienvenue… »).
struct WelcomeView: View {
    var onFinish: () -> Void = {}
    @State private var page: Int
    init(startPage: Int = 0, onFinish: @escaping () -> Void = {}) {
        _page = State(initialValue: startPage)
        self.onFinish = onFinish
    }
    @State private var forward = true
    @ObservedObject private var prefs = Prefs.shared
    @ObservedObject private var perms = Permissions.shared
    private let info = SystemInfo.current()
    private let pageCount = 4

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Group {
                    switch page {
                    case 0: hello
                    case 1: thisMac
                    case 2: permissions
                    default: choices
                    }
                }
                .id(page)
                .transition(.asymmetric(
                    insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                    removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            Divider()
            HStack {
                if page > 0 {
                    Button("Retour") { go(page - 1) }
                        .keyboardShortcut(.cancelAction)
                }
                Spacer()
                HStack(spacing: 7) {
                    ForEach(0..<pageCount, id: \.self) { i in
                        Capsule()
                            .fill(i == page ? Color.accentColor : Color.secondary.opacity(0.35))
                            .frame(width: i == page ? 18 : 7, height: 7)
                    }
                }
                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: page)
                Spacer()
                Button(page == pageCount - 1 ? "Terminer" : "Continuer") {
                    if page == pageCount - 1 { finish() } else { go(page + 1) }
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(16)
        }
        .frame(width: 640, height: 600)
        .onAppear { perms.refresh() }
    }

    private func go(_ p: Int) {
        forward = p > page
        withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) { page = p }
    }

    private func finish() {
        prefs.welcomeDone = true
        prefs.hasOnboarded = true
        onFinish()
    }

    // MARK: - Pages

    private var hello: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 112, height: 112)
                .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
            Text(String(localized: "Bienvenue dans Platine")).font(.system(size: 30, weight: .bold))
            Text(String(localized: "Votre musique dans l'encoche, sur le bureau et sur l'écran verrouillé."))
                .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 14) {
                feature("menubar.rectangle", .pink, String(localized: "L'île"), String(localized: "Le morceau en cours dans l'encoche, qui s'ouvre au survol : commandes, paroles, minuteur, météo, AirDrop."))
                feature("record.circle.fill", .orange, String(localized: "Une vraie platine"), String(localized: "Sur le bureau, un tourne-disque à courroie qui suit la lecture. Posez le bras ou faites tourner le disque à la souris."))
                feature("quote.bubble.fill", .purple, String(localized: "Les paroles en direct"), String(localized: "Synchronisées, en karaoké mot à mot, sur le bureau et l'écran verrouillé."))
            }
            .padding(.top, 8)
            .frame(maxWidth: 470)
            Spacer()
        }
        .padding(.horizontal, 40)
    }

    private var thisMac: some View {
        VStack(alignment: .leading, spacing: 18) {
            pageTitle(String(localized: "Votre Mac"), String(localized: "Platine s'adapte à ce qu'il trouve. Rien de tout ça ne quitte votre Mac."))
            GroupBox { MacHeader(info: info).padding(.horizontal, 6) }
            VStack(alignment: .leading, spacing: 12) {
                adapt(info.hasNotch ? "checkmark.circle.fill" : "info.circle.fill", info.hasNotch ? .green : .blue,
                      info.hasNotch ? String(localized: "Écran avec encoche : l'île s'y loge, comme sur iPhone.")
                                    : String(localized: "Pas d'encoche : l'île s'affiche en haut de l'écran, en pastille noire. Tout fonctionne pareil."))
                adapt(info.displays.count > 1 ? "display.2" : "display", .secondary,
                      info.displays.count > 1 ? String(localized: "\(info.displays.count) écrans : choisissez lequel accueille l'île et la platine dans les réglages.")
                                              : String(localized: "Un écran : \(info.displays.first?.name ?? "écran principal")."))
                adapt(info.cameras.isEmpty ? "video.slash.fill" : "web.camera.fill", info.cameras.isEmpty ? .orange : .green,
                      info.cameras.isEmpty ? String(localized: "Aucune caméra : Face Unlock et le miroir resteront cachés tant qu'aucune webcam n'est branchée.")
                                           : String(localized: "Caméra : \(info.cameras.map(\.name).joined(separator: ", "))."))
                if info.touchID {
                    adapt("touchid", .pink, String(localized: "Touch ID détecté : plus sûr que Face Unlock pour déverrouiller."))
                }
                let players = info.players.filter(\.installed).map(\.name)
                adapt(players.isEmpty ? "exclamationmark.triangle.fill" : "music.note", players.isEmpty ? .orange : .green,
                      players.isEmpty ? String(localized: "Aucun lecteur trouvé : installez Spotify ou utilisez Musique.")
                                      : "Lecteurs : \(players.joined(separator: ", ")).")
            }
            Spacer()
        }
        .padding(32)
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 14) {
            pageTitle(String(localized: "Autorisations"), String(localized: "Accordez seulement ce que vous utilisez. Tout reste modifiable dans Réglages › Autorisations."))
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(String(localized: "POUR LA MUSIQUE")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(Permissions.Kind.allCases.filter(\.essential)) { PermissionRow(kind: $0) }
                    Text(String(localized: "SELON LES FONCTIONS")).font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 8)
                    ForEach(Permissions.Kind.allCases.filter { !$0.essential }) { PermissionRow(kind: $0) }
                }
                .padding(.trailing, 6)
            }
        }
        .padding(32)
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 16) {
            pageTitle(String(localized: "Vos réglages"), String(localized: "Choisissez ce que Platine affiche. Vous pourrez tout changer ensuite."))
            Form {
                Toggle(String(localized: "L'île dans l'encoche"), isOn: $prefs.islandEnabled)
                Picker(String(localized: "Sur le bureau"), selection: $prefs.desktopStyle) {
                    ForEach(DesktopStyle.allCases) { Text($0.label).tag($0) }
                }
                Toggle(String(localized: "Paroles sur le bureau"), isOn: $prefs.lyricsOnDesktop)
                Toggle(String(localized: "Lecteur sur l'écran verrouillé"), isOn: $prefs.lockEnabled)
                Toggle(String(localized: "Contour lumineux au rythme (Beat Glow)"), isOn: $prefs.glowEnabled)
                Toggle(String(localized: "Sons de l'interface"), isOn: $prefs.uiSoundsEnabled)
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            Spacer(minLength: 0)
        }
        .padding(32)
    }

    // MARK: - Éléments

    private func pageTitle(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 26, weight: .bold))
            Text(subtitle).foregroundStyle(.secondary)
        }
    }

    private func feature(_ symbol: String, _ color: Color, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(color)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func adapt(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 22)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
