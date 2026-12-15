import SwiftUI

/// Forme de l'île : coins inférieurs arrondis, petites ailettes en haut qui épousent l'encoche.
struct IslandShape: Shape {
    var bottomRadius: CGFloat
    var topFlare: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(bottomRadius, topFlare) }
        set { bottomRadius = newValue.first; topFlare = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        let r = min(bottomRadius, rect.height / 2, rect.width / 2)
        let f = topFlare
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + f, y: rect.minY + f), control: CGPoint(x: rect.minX + f, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + f, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + f + r, y: rect.maxY), control: CGPoint(x: rect.minX + f, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - f - r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - f, y: rect.maxY - r), control: CGPoint(x: rect.maxX - f, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - f, y: rect.minY + f))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - f, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

/// Apparition floue → nette.
private struct BlurModifier: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View { content.blur(radius: radius) }
}

extension AnyTransition {
    static var blurIn: AnyTransition { .modifier(active: BlurModifier(radius: 8), identity: BlurModifier(radius: 0)) }
}

struct IslandRootView: View {
    @ObservedObject var state: IslandState
    @ObservedObject var music = MusicController.shared
    @ObservedObject var prefs = Prefs.shared
    @ObservedObject var lyricsStore = LyricsStore.shared
    @ObservedObject var autoSync = LyricsAutoSync.shared

    private var accent: Color {
        prefs.islandUseArtworkColor ? Color(nsColor: music.accentColor) : Color(hex: prefs.islandAccentHex)
    }

    var body: some View {
        // L'île est une forme centrée en haut de sa fenêtre, qui change de taille avec un ressort
        // (la fenêtre est agrandie avant chaque animation) ; la bulle du minuteur la suit.
        ZStack(alignment: .top) {
            island
            if state.showsBubble {
                TimerBubble(diameter: state.bubbleDiameter)
                    .offset(x: state.currentSize.width / 2 + IslandState.bubbleGap + state.bubbleDiameter / 2)
                    .transition(.scale(scale: 0.3, anchor: .leading).combined(with: .opacity))
                    .onTapGesture { IslandController.shared.openTimer() }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(IslandController.morph, value: state.tab)
        .animation(IslandController.morph, value: state.showsBubble)
        .preferredColorScheme(.dark)
    }

    private var island: some View {
        let size = state.currentSize
        let expanded = state.mode == .expanded
        let radius: CGFloat = expanded ? prefs.islandCornerRadius
            : (state.mode == .peek ? 22 : min(state.hasNotch ? 10 : 14, size.height / 2))
        // Ailettes en haut : l'île semble sortir du bord de l'écran, comme l'encoche.
        let shape = IslandShape(bottomRadius: radius, topFlare: 6)
        return ZStack(alignment: .top) {
            // Pas d'ombre : elle serait coupée par le bord de l'écran et laisserait un halo gris.
            shape.fill(Color.black)

            Group {
                if expanded {
                    Group {
                        expandedContent
                    }
                    // Le contenu arrive juste après la forme : flou → net, léger zoom depuis l'encoche.
                    .transition(.asymmetric(
                        insertion: AnyTransition.blurIn.combined(with: .opacity).combined(with: .scale(scale: 0.92, anchor: .top))
                            .animation(.spring(response: 0.4, dampingFraction: 0.86).delay(0.06)),
                        removal: AnyTransition.blurIn.combined(with: .opacity).animation(.easeIn(duration: 0.12))))
                } else if state.mode == .peek {
                    peekContent
                        .transition(.asymmetric(
                            insertion: AnyTransition.blurIn.combined(with: .opacity)
                                .animation(.spring(response: 0.38, dampingFraction: 0.86).delay(0.06)),
                            removal: AnyTransition.blurIn.combined(with: .opacity).animation(.easeIn(duration: 0.1))))
                } else if state.mode == .compact {
                    compactContent
                        .transition(.asymmetric(
                            insertion: AnyTransition.blurIn.combined(with: .opacity).animation(.easeOut(duration: 0.22).delay(0.12)),
                            removal: .opacity.animation(.easeIn(duration: 0.08))))
                }
            }
            .padding(.horizontal, 6)
        }
        .frame(width: size.width, height: size.height)
        .opacity(state.mode == .hidden && !state.hasNotch ? 0 : 1)
        .clipShape(shape)   // le contenu ne déborde jamais pendant la transformation
        .contentShape(shape)
        .onTapGesture { IslandController.shared.expandByClick() }
        // Fichiers glissés sur l'île : elle s'ouvre sur l'étagère.
        .onDrop(of: [.fileURL], isTargeted: Binding(get: { false }, set: { targeted in
            if targeted && prefs.shelfEnabled { IslandController.shared.openForDrop() }
        })) { providers in
            guard prefs.shelfEnabled else { return false }
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { ShelfStore.shared.add([url]) } }
                }
            }
            return true
        }
    }

    // MARK: - Aperçu passager

    @ObservedObject private var timer = TimerStore.shared

    @ViewBuilder
    private var peekContent: some View {
        let top = max(state.notchSize.height - 4, 8)
        HStack(spacing: 12) {
            switch state.peek {
            case .nowPlaying, nil:
                ArtworkView(image: music.artwork, cornerRadius: 8).frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text(music.track?.title ?? "").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(music.track?.artist ?? "").font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 0)
                VisualizerBars(color: accent, bars: 5).frame(width: 26, height: 18)
            case .volume(let v):
                Image(systemName: v == 0 ? "speaker.slash.fill" : (v < 0.33 ? "speaker.wave.1.fill" : (v < 0.66 ? "speaker.wave.2.fill" : "speaker.wave.3.fill")))
                    .font(.system(size: 15)).frame(width: 24)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.15))
                        Capsule().fill(.white).frame(width: g.size.width * CGFloat(v))
                    }
                }
                .frame(height: 6)
                Text("\(Int(v * 100))").font(.system(size: 12, weight: .semibold).monospacedDigit()).frame(width: 30)
                    .contentTransition(.numericText(value: Double(v)))
                    .animation(.snappy(duration: 0.25), value: v)
            case .charging(let pct):
                Image(systemName: "bolt.fill").font(.system(size: 15)).foregroundStyle(.green)
                Text(String(localized: "En charge")).font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
                Text("\(pct) %").font(.system(size: 13, weight: .semibold).monospacedDigit()).foregroundStyle(.green)
            case .timerDone:
                Image(systemName: "timer").font(.system(size: 15, weight: .semibold)).foregroundStyle(.orange)
                Text(String(localized: "Minuteur terminé")).font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.top, top)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: - Compact

    /// Le minuteur prend l'île fermée quand rien ne joue ; sinon il passe dans la bulle détachée.
    private var timerOwnsCompact: Bool { timer.isActive && music.track == nil && state.hud == nil }

    @ViewBuilder
    private var compactContent: some View {
        let h = state.notchSize.height
        HStack(spacing: 0) {
            leftWing.frame(width: prefs.islandWingWidth, height: h)
            if state.hasNotch || state.hud != nil || timerOwnsCompact {
                Spacer(minLength: 0)
            } else {
                // Pas d'encoche : le milieu est libre, on y affiche le morceau.
                Text(music.track.map { "\($0.title) · \($0.artist)" } ?? "")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity)
            }
            rightWing.frame(width: prefs.islandWingWidth, height: h)
        }
    }

    @ViewBuilder
    private var leftWing: some View {
        let h = state.notchSize.height
        switch state.hud {
        case .airpods:
            Image(systemName: "airpodspro").font(.system(size: h * 0.45)).foregroundStyle(.white)
        case nil:
            if timerOwnsCompact {
                Image(systemName: "timer")
                    .font(.system(size: h * 0.42, weight: .semibold))
                    .foregroundStyle(.orange)
            } else if music.track != nil {
                ArtworkView(image: music.artwork, cornerRadius: h * 0.16)
                    .frame(width: h * 0.62, height: h * 0.62)
            }
        }
    }

    @ViewBuilder
    private var rightWing: some View {
        let h = state.notchSize.height
        switch state.hud {
        case .airpods(let info):
            Text(info.summary)
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.green)
        case nil:
            if timerOwnsCompact {
                // Minuteur en cours : activité en direct dans l'île fermée, chiffres orange comme sur l'iPhone.
                TimerCountdown(font: .system(size: h * 0.4, weight: .semibold))
                    .foregroundStyle(.orange)
                    .fixedSize()
            } else if music.track != nil && prefs.islandShowVisualizer {
                VisualizerBars(color: accent, bars: 4)
                    .frame(width: h * 0.62, height: h * 0.5)
                    .opacity(music.isPlaying ? 1 : 0.35)
            }
        }
    }

    // MARK: - Ouvert

    private var expandedContent: some View {
        VStack(spacing: 10) {
            // Laisser la place de l'encoche (ou de la barre des menus).
            HStack {
                tabPicker
                Spacer()
                if let t = music.track, currentTab == .music {
                    Text(t.source.label).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.4))
                }
            }
            .frame(height: state.header)
            .padding(.horizontal, 20)

            Group {
                switch currentTab {
                case .music: musicTab
                case .calendar: CalendarTab()
                case .weather: WeatherTab()
                case .mirror:
                    MirrorTab()
                case .system: SystemTab(accent: accent)
                case .timer: TimerTab()
                case .shelf: ShelfTab()
                }
            }
            .padding(.horizontal, 20)
            .frame(maxHeight: .infinity, alignment: .top)
            .id(currentTab)
            .transition(.opacity.combined(with: AnyTransition.blurIn))
        }
        .padding(.bottom, 12)
        .gesture(DragGesture(minimumDistance: 30).onEnded { v in
            let tabs = IslandTab.enabled
            guard let i = tabs.firstIndex(of: currentTab) else { return }
            if v.translation.width < 0, i + 1 < tabs.count { state.tab = tabs[i + 1] }
            if v.translation.width > 0, i > 0 { state.tab = tabs[i - 1] }
        })
    }

    /// L'onglet affiché ; si celui choisi a été désactivé dans les réglages, on revient à la musique.
    private var currentTab: IslandTab {
        IslandTab.enabled.contains(state.tab) ? state.tab : .music
    }

    /// Onglets : simples symboles, l'actif en blanc sur une pastille discrète (pas de gros boutons).
    private var tabPicker: some View {
        GlassGroup(spacing: 4) { HStack(spacing: 2) {
            ForEach(IslandTab.enabled) { tab in
                Button { state.tab = tab } label: {
                    Image(systemName: tab.symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(currentTab == tab ? Color.white : Color.white.opacity(0.38))
                        .frame(width: 26, height: 20)
                        .background {
                            if currentTab == tab {
                                GlassCapsule().matchedGeometryEffect(id: "tab", in: tabNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(currentTab == tab ? [.isSelected] : [])
            }
        } }
        .accessibilityElement(children: .contain)
    }

    @Namespace private var tabNamespace

    /// Disposition du lecteur de l'île d'iOS : pochette et titres en haut, barres à droite,
    /// barre de progression avec les temps de part et d'autre, commandes centrées.
    private var musicTab: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                ArtworkView(image: music.artwork, cornerRadius: 11)
                    .frame(width: 56, height: 56)
                    .id(music.track?.title)
                    .transition(.blurReplace)
                    .onTapGesture { music.openSourceApp() }
                VStack(alignment: .leading, spacing: 2) {
                    Text(music.track?.title ?? String(localized: "Rien en lecture"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(music.track?.artist ?? "")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1)
                }
                .id(music.track?.title)
                .transition(.blurReplace)
                .contentShape(Rectangle())
                .onTapGesture { music.openSourceApp() }   // ouvre Spotify, Musique ou le navigateur
                Spacer(minLength: 8)
                if prefs.islandShowVisualizer {
                    VisualizerBars(color: accent, bars: 5, spacing: 2.5)
                        .frame(width: 30, height: 22)
                        .opacity(music.isPlaying ? 1 : 0.3)
                }
            }
            .frame(height: 56)
            .animation(IslandController.morph, value: music.track?.title)
            if music.track?.hasTimeline == true {
                IslandProgress(tint: .white)
                    .frame(height: 14)
            } else {
                Spacer().frame(height: 14)
            }
            HStack(spacing: 0) {
                shareButton.frame(width: 60, alignment: .leading)
                Spacer(minLength: 0)
                HStack(spacing: 34) {
                    controlButton("backward.fill", size: 19) { music.previous() }
                    controlButton(music.isPlaying ? "pause.fill" : "play.fill", size: 27) { music.playPause() }
                        .contentTransition(.symbolEffect(.replace))
                    controlButton("forward.fill", size: 19) { music.next() }
                }
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    lyricsTimingMenu
                    if prefs.lyricsEnabled {
                        Button { LyricsStageController.shared.toggle() } label: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.55))
                                .frame(width: 26, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressScaleStyle())
                        .help(String(localized: "Paroles en grand (⌃⌥L)"))
                        .accessibilityLabel(String(localized: "Paroles en grand"))
                    }
                }
                .frame(width: 60, alignment: .trailing)
            }
            .frame(height: 30)
            if prefs.islandShowLyricLine && prefs.lyricsEnabled {
                LyricsView(style: .karaoke, fontSize: 14, accent: accent, showStatus: false)
                    .lineLimit(1)
                    .frame(height: 20)
            }
        }
    }

    /// Partager le morceau (image « J'écoute ») avec le menu de partage de macOS.
    @ViewBuilder private var shareButton: some View {
        if let t = music.track {
            ShareLink(item: NowPlayingShareItem(title: t.title, artist: t.artist, artwork: music.artwork, accent: accent),
                      preview: SharePreview("\(t.title) — \(t.artist)", image: Image(nsImage: music.artwork ?? NSImage()))) {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressScaleStyle())
            .help(String(localized: "Partager ce morceau"))
            .accessibilityLabel(String(localized: "Partager ce morceau"))
        }
    }

    /// Paroles en avance / en retard sur CE morceau (retenu pour les prochaines écoutes).
    @ViewBuilder private var lyricsTimingMenu: some View {
        if prefs.lyricsEnabled && lyricsStore.status == .synced {
            Menu {
                switch autoSync.state {
                case .listening: Text(String(localized: "Calage automatique : écoute de la voix…"))
                case .applied(let ms): Text(String(localized: "Calé automatiquement : \(String(format: "%+.2f", ms / 1000)) s"))
                case .unsure: Text(String(localized: "Calage automatique : pas assez net, rien changé"))
                case .noSound: Text(String(localized: "Calage automatique : le son ne sort pas de ce Mac"))
                case .idle: EmptyView()
                }
                Button(String(localized: "Recaler sur la voix (40 s d'écoute)")) { autoSync.recalibrate() }
                Divider()
                Button(String(localized: "Paroles en retard : les avancer de 0,25 s")) { lyricsStore.nudge(250) }
                Button(String(localized: "Paroles en avance : les retarder de 0,25 s")) { lyricsStore.nudge(-250) }
                if lyricsStore.songOffsetMs != 0 {
                    Divider()
                    Button(String(localized: "Réinitialiser pour ce morceau (\(String(format: "%+.2f", lyricsStore.songOffsetMs / 1000)) s)")) {
                        lyricsStore.setSongOffset(0, manual: true)
                    }
                }
            } label: {
                Image(systemName: { if case .listening = autoSync.state { return "waveform" }
                                    return lyricsStore.songOffsetMs == 0 ? "text.quote" : "clock.arrow.2.circlepath" }())
                    .symbolEffect(.variableColor.iterative, isActive: { if case .listening = autoSync.state { return true }; return false }())
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(lyricsStore.songOffsetMs == 0 ? 0.55 : 0.9))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(String(localized: "Synchroniser les paroles de ce morceau"))
        }
    }

    private func controlButton(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        let label: String = { switch symbol {
            case "backward.fill": return String(localized: "Morceau précédent")
            case "forward.fill": return String(localized: "Morceau suivant")
            case "pause.fill": return String(localized: "Pause")
            default: return String(localized: "Lecture") } }()
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .foregroundStyle(.white)
                .frame(width: size * 1.6, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(label)
    }
}

/// Bouton qui se tasse sous le doigt, comme les commandes de l'île sur l'iPhone.
/// Bouton « physique » : il s'enfonce (plus petit, un peu plus sombre, 1 pt plus bas) avec un petit clic,
/// et se soulève légèrement au survol.
struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration)
    }

    private struct PressBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .brightness(configuration.isPressed ? -0.12 : (hovering ? 0.05 : 0))
                .scaleEffect(configuration.isPressed ? 0.88 : (hovering ? 1.04 : 1))
                .offset(y: configuration.isPressed ? 0.8 : 0)
                .animation(Motion.reduced ? .easeOut(duration: 0.1) : .spring(duration: 0.28, bounce: 0.35), value: configuration.isPressed)
                .animation(.easeOut(duration: 0.15), value: hovering)
                .onHover { hovering = $0 }
                .onChange(of: configuration.isPressed) { _, pressed in
                    if pressed { UISound.play(.click) }
                }
        }
    }
}

/// Barre de progression de l'île : temps écoulé à gauche, restant à droite, barre fine au milieu
/// qui s'épaissit au survol et se règle en glissant.
struct IslandProgress: View {
    @ObservedObject var music = MusicController.shared
    var tint: Color
    @State private var hovering = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.5, paused: !music.isPlaying)) { _ in
            HStack(spacing: 10) {
                Text(formatTime(music.currentPosition))
                    .frame(width: 36, alignment: .trailing)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.2))
                        Capsule().fill(tint).frame(width: geo.size.width * music.progress)
                    }
                    .frame(height: hovering ? 7 : 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                        guard let t = music.track, t.duration > 0 else { return }
                        music.seek(to: min(max(v.location.x / geo.size.width, 0), 1) * t.duration)
                    })
                }
                Text("-" + formatTime(max((music.track?.duration ?? 0) - music.currentPosition, 0)))
                    .frame(width: 36, alignment: .leading)
            }
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.5))
        }
        .onHover { h in withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { hovering = h } }
    }
}

// MARK: - Onglet Agenda

struct CalendarTab: View {
    @ObservedObject var calendar = CalendarService.shared

    var body: some View {
        Group {
            if !calendar.isAuthorized {
                VStack(spacing: 8) {
                    Text(String(localized: "Autorisez l'accès au Calendrier pour voir vos événements."))
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                    Button("Autoriser") { calendar.requestAccessIfNeeded() }
                        .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if calendar.items.isEmpty {
                Text(String(localized: "Rien de prévu aujourd'hui ni demain"))
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(calendar.items) { item in
                        Button { Launcher.app("com.apple.iCal") } label: {
                        HStack(spacing: 8) {
                            Capsule().fill(Color(nsColor: item.color)).frame(width: 3, height: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                Text(Self.when(item)).font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
                            }
                            Spacer()
                        }
                        .contentShape(Rectangle())
                        }
                        .buttonStyle(PressScaleStyle())
                        .accessibilityLabel("\(item.title), \(Self.when(item))")
                        .help(String(localized: "Ouvrir le Calendrier"))
                    }
                }
                .foregroundStyle(.white)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .onAppear { calendar.refresh() }
    }

    static func when(_ item: CalendarService.Item) -> String {
        let day = Calendar.current.isDateInToday(item.start) ? String(localized: "Aujourd'hui") : String(localized: "Demain")
        if item.isAllDay { return String(localized: "\(day) · toute la journée") }
        let start = item.start.formatted(date: .omitted, time: .shortened)
        let end = item.end.formatted(date: .omitted, time: .shortened)
        return item.start < Date() ? String(localized: "En cours · jusqu'à \(end)") : "\(day) · \(start) – \(end)"
    }
}

// MARK: - Onglet Météo

struct WeatherTab: View {
    @ObservedObject var weather = WeatherService.shared
    @ObservedObject var prefs = Prefs.shared

    var body: some View {
        if let current = weather.current {
            HStack(alignment: .center, spacing: 10) {
                // Colonne de gauche : jamais tronquée (elle passe avant les prévisions).
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 3) {
                        if prefs.weatherUseLocation {
                            Image(systemName: "location.fill").font(.system(size: 8))
                        }
                        Text(weather.cityName).lineLimit(1)
                    }
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                    HStack(spacing: 6) {
                        Image(systemName: WeatherService.symbol(for: current.code, isDay: current.isDay))
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 24))
                        Text(weather.format(current.temperature))
                            .font(.system(size: 30, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .fixedSize()
                    }
                    Text(WeatherService.label(for: current.code))
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(minWidth: 120, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
                Spacer(minLength: 6)
                // Prévisions : autant d'heures que la place le permet.
                ViewThatFits(in: .horizontal) {
                    hourly(6); hourly(5); hourly(4); hourly(3)
                }
            }
            .foregroundStyle(.white)
        } else {
            Text(weather.error ?? String(localized: "Chargement de la météo…"))
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension WeatherTab {
    fileprivate func hourly(_ n: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(weather.hourly.prefix(n)) { h in
                VStack(spacing: 5) {
                    Text(h.date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted))))
                        .font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                        .lineLimit(1).fixedSize()
                    Image(systemName: WeatherService.symbol(for: h.code, isDay: h.isDay))
                        .symbolRenderingMode(.multicolor).font(.system(size: 14))
                        .frame(height: 18)
                    Text(weather.format(h.temperature)).font(.system(size: 11, weight: .semibold)).monospacedDigit()
                }
                .frame(width: 36)
            }
        }
    }
}

// MARK: - Onglet Système

struct SystemTab: View {
    var accent: Color
    @State private var volume: Double = Double(SystemControls.volume ?? 0.5)
    @State private var brightness: Double = Double(SystemControls.brightness ?? 0.7)
    @ObservedObject var airpods = AirPodsMonitor.shared
    @ObservedObject var keys = KeySoundService.shared

    var body: some View {
        VStack(spacing: 10) {
            sliderRow("speaker.wave.2.fill", value: $volume) { SystemControls.volume = Float($0) }
            if SystemControls.hasAdjustableBrightness {
                sliderRow("sun.max.fill", value: $brightness) { SystemControls.brightness = Float($0) }
            }
            HStack {
                if let a = airpods.lastConnected {
                    Label(a.name + " · " + a.summary, systemImage: "airpodspro")
                } else {
                    Label("Aucun AirPods connecté", systemImage: "airpodspro")
                        .foregroundStyle(.white.opacity(0.45))
                }
                Spacer()
                Text("\(keys.mascotFace) \(keys.wordsPerMinute) mots/min")
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.white)
        }
        .onAppear {
            volume = Double(SystemControls.volume ?? 0.5)
            brightness = Double(SystemControls.brightness ?? 0.7)
        }
    }

    private func sliderRow(_ symbol: String, value: Binding<Double>, onChange: @escaping (Double) -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(.white.opacity(0.8)).frame(width: 16)
            Slider(value: value, in: 0...1)
                .tint(accent)
                .onChange(of: value.wrappedValue) { _, v in onChange(v) }
        }
    }
}
