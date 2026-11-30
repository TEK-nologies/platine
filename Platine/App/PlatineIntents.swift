import AppIntents
import AppKit

// Actions pour l'app Raccourcis, Siri et Spotlight (App Intents d'Apple).

struct PlayPauseIntent: AppIntent {
    static var title: LocalizedStringResource = "Lecture ou pause"
    static var description = IntentDescription("Met en pause ou relance la musique (Spotify, Musique ou vidéo du navigateur).")
    @MainActor func perform() async throws -> some IntentResult {
        MusicController.shared.playPause()
        return .result()
    }
}

struct NextTrackIntent: AppIntent {
    static var title: LocalizedStringResource = "Morceau suivant"
    @MainActor func perform() async throws -> some IntentResult {
        MusicController.shared.next()
        return .result()
    }
}

struct PreviousTrackIntent: AppIntent {
    static var title: LocalizedStringResource = "Morceau précédent"
    @MainActor func perform() async throws -> some IntentResult {
        MusicController.shared.previous()
        return .result()
    }
}

struct NowPlayingIntent: AppIntent {
    static var title: LocalizedStringResource = "Qu'est-ce qui passe ?"
    static var description = IntentDescription("Donne le titre et l'artiste du morceau en cours.")
    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard let t = MusicController.shared.track else {
            return .result(value: "", dialog: "Rien n'est en lecture.")
        }
        let text = "\(t.title) — \(t.artist)"
        return .result(value: text, dialog: "\(text)")
    }
}

struct SleepTimerIntent: AppIntent {
    static var title: LocalizedStringResource = "Minuterie de sommeil"
    static var description = IntentDescription("Arrête la musique au bout de quelques minutes.")
    @Parameter(title: "Minutes", default: 30, inclusiveRange: (1, 240)) var minutes: Int
    static var parameterSummary: some ParameterSummary { Summary("Arrêter la musique dans \(\.$minutes) minutes") }

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        Prefs.shared.timerStopsMusic = true
        TimerStore.shared.start(minutes: Double(minutes))
        return .result(dialog: "La musique s'arrêtera dans \(minutes) minutes.")
    }
}

struct ShowIslandIntent: AppIntent {
    static var title: LocalizedStringResource = "Ouvrir l'île"
    @MainActor func perform() async throws -> some IntentResult {
        IslandController.shared.toggleFromShortcut()
        return .result()
    }
}

struct LyricsStageIntent: AppIntent {
    static var title: LocalizedStringResource = "Paroles en grand"
    static var description = IntentDescription("Ouvre ou ferme les paroles en plein écran (Scène).")
    @MainActor func perform() async throws -> some IntentResult {
        LyricsStageController.shared.toggle()
        return .result()
    }
}

struct PlatineShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NowPlayingIntent(),
                    phrases: ["Qu'est-ce qui passe dans \(.applicationName)", "Quel morceau dans \(.applicationName)"],
                    shortTitle: "Qu'est-ce qui passe ?", systemImageName: "music.note")
        AppShortcut(intent: PlayPauseIntent(),
                    phrases: ["Pause dans \(.applicationName)", "Lecture dans \(.applicationName)"],
                    shortTitle: "Lecture ou pause", systemImageName: "playpause.fill")
        AppShortcut(intent: NextTrackIntent(),
                    phrases: ["Morceau suivant dans \(.applicationName)"],
                    shortTitle: "Suivant", systemImageName: "forward.fill")
        AppShortcut(intent: LyricsStageIntent(),
                    phrases: ["Paroles en grand dans \(.applicationName)", "Mode scène dans \(.applicationName)"],
                    shortTitle: "Paroles en grand", systemImageName: "music.mic")
        AppShortcut(intent: SleepTimerIntent(),
                    phrases: ["Minuterie de sommeil dans \(.applicationName)"],
                    shortTitle: "Minuterie de sommeil", systemImageName: "moon.zzz.fill")
    }
}
