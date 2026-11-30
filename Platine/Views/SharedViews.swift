import SwiftUI

// MARK: - Pochette

struct ArtworkView: View {
    var image: NSImage?
    var cornerRadius: CGFloat = 8

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                LinearGradient(colors: [Color(white: 0.25), Color(white: 0.12)], startPoint: .top, endPoint: .bottom)
                    .overlay(Image(systemName: "music.note").foregroundStyle(.white.opacity(0.6)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: - Visualiseur

struct VisualizerBars: View {
    @ObservedObject var music = MusicController.shared
    var color: Color
    var bars: Int = 4
    var spacing: CGFloat = 2

    var body: some View {
        // 20 images/s suffisent à l'œil pour des barres ; en pause, plus aucun redessin.
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: !music.isPlaying)) { context in
            let s = AudioLevelMonitor.shared.sample()
            let t = context.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                HStack(alignment: .center, spacing: spacing) {
                    ForEach(0..<bars, id: \.self) { i in
                        let wobble = 0.55 + 0.45 * sin(t * (5 + Double(i) * 1.7) + Double(i))
                        let h = max(0.15, min(1, Double(s.level) * wobble + Double(s.beat) * 0.3))
                        Capsule()
                            .fill(color)
                            .frame(height: geo.size.height * h)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

// MARK: - Barre de progression

struct ProgressBar: View {
    @ObservedObject var music = MusicController.shared
    var tint: Color
    var showTimes = true
    /// Rafraîchie de l'extérieur (écran verrouillé, où macOS met les TimelineView en pause).
    var driven = false
    /// Change à chaque tic de l'horloge externe : force le redessin de la vue pilotée.
    var tick: Date? = nil

    var body: some View {
        if driven {
            bar
        } else {
            TimelineView(.animation(minimumInterval: 0.5, paused: !music.isPlaying)) { _ in bar }
        }
    }

    private var bar: some View {
            VStack(spacing: 3) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(tint).frame(width: geo.size.width * music.progress)
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                        guard let t = music.track, t.duration > 0 else { return }
                        let ratio = min(max(v.location.x / geo.size.width, 0), 1)
                        music.seek(to: ratio * t.duration)
                    })
                }
                .frame(height: 4)
                if showTimes {
                    HStack {
                        Text(formatTime(music.currentPosition))
                        Spacer()
                        Text("-" + formatTime(max((music.track?.duration ?? 0) - music.currentPosition, 0)))
                    }
                    .font(.system(size: 9, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.55))
                }
            }
    }
}

// MARK: - Commandes de lecture

struct PlaybackControls: View {
    @ObservedObject var music = MusicController.shared
    var size: CGFloat = 16

    var body: some View {
        HStack(spacing: size * 1.4) {
            button("backward.fill") { music.previous() }
            button(music.isPlaying ? "pause.fill" : "play.fill", scale: 1.35) { music.playPause() }
            button("forward.fill") { music.next() }
        }
        .foregroundStyle(.white)
    }

    private func button(_ symbol: String, scale: CGFloat = 1, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * scale, weight: .semibold))
                .frame(width: size * 1.8, height: size * 1.8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Horloge

struct ClockView: View {
    var style: ClockStyle
    var size: CGFloat = 64
    /// Heure fournie de l'extérieur (écran verrouillé) ; sinon l'horloge se rafraîchit seule.
    var date: Date? = nil

    var body: some View {
        if let date {
            face(date)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { context in face(context.date) }
        }
    }

    private func face(_ now: Date) -> some View {
        let time = now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        let raw = now.formatted(.dateTime.weekday(.wide).day().month(.wide))
        let day = raw.prefix(1).uppercased() + raw.dropFirst()   // « Lundi 30 novembre »
        return VStack(spacing: 2) {
            Text(day)
                .font(.system(size: size * 0.22, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
            Text(time)
                .font(font)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 6)
        }
        .padding(.horizontal, style == .glass ? 28 : 0)
        .padding(.vertical, style == .glass ? 10 : 0)
        .background {
            if style == .glass {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(.white.opacity(0.14))
                    .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(.white.opacity(0.25)))
            }
        }
    }

    private var font: Font {
        switch style {
        case .glass: return .system(size: size, weight: .semibold, design: .rounded)
        case .classic: return .system(size: size, weight: .bold)
        case .mono: return .system(size: size, weight: .medium, design: .monospaced)
        case .serif: return .system(size: size, weight: .regular, design: .serif)
        case .rounded: return .system(size: size, weight: .heavy, design: .rounded)
        case .thin: return .system(size: size, weight: .ultraLight)
        case .bold: return .system(size: size * 1.1, weight: .black)
        }
    }
}
