import SwiftUI
import Combine

/// Journal d'écoute local : chaque morceau écouté au moins 30 s est noté. Rien ne quitte le Mac.
final class ListeningDiary: ObservableObject {
    static let shared = ListeningDiary()

    struct Entry: Codable, Identifiable {
        var id = UUID()
        var date: Date
        var title: String
        var artist: String
        var album: String
        var source: PlayerSource
    }

    @Published private(set) var entries: [Entry] = []
    private var loggedTrackID: String?
    private var timer: Timer?

    private var fileURL: URL { AppFiles.supportDirectory.appendingPathComponent("journal.json") }

    func start() {
        if let data = try? Data(contentsOf: fileURL) {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            entries = (try? decoder.decode([Entry].self, from: data)) ?? []
        }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.check() }
    }

    private func check() {
        let music = MusicController.shared
        guard Prefs.shared.diaryEnabled, let t = music.track, music.isPlaying,
              t.id != loggedTrackID, t.hasTimeline, music.currentPosition >= 30 || music.progress > 0.5 else { return }
        loggedTrackID = t.id
        entries.insert(Entry(date: Date(), title: t.title, artist: t.artist, album: t.album, source: t.source), at: 0)
        if entries.count > 5000 { entries.removeLast(entries.count - 5000) }   // ~1 Mo au maximum
        save()
    }

    func clear() {
        entries = []
        save()
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(entries) { try? data.write(to: fileURL, options: .atomic) }
    }

    func topArtists(days: Int) -> [(String, Int)] {
        let since = Date().addingTimeInterval(-Double(days) * 86_400)
        var counts: [String: Int] = [:]
        for e in entries where e.date >= since { counts[e.artist, default: 0] += 1 }
        return counts.sorted { $0.value > $1.value }.prefix(5).map { ($0.key, $0.value) }
    }
}

struct DiaryView: View {
    @ObservedObject var diary = ListeningDiary.shared

    private var grouped: [(Date, [ListeningDiary.Entry])] {
        let cal = Calendar.current
        let dict = Dictionary(grouping: diary.entries) { cal.startOfDay(for: $0.date) }
        return dict.sorted { $0.key > $1.key }
    }

    var body: some View {
        VStack(spacing: 0) {
            let top = diary.topArtists(days: 7)
            if !top.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(localized: "Cette semaine")).font(.headline)
                    ForEach(top, id: \.0) { artist, count in
                        HStack { Text(artist); Spacer(); Text(String(localized: "\(count) écoute\(count > 1 ? "s" : "")")).foregroundStyle(.secondary) }
                    }
                }
                .padding()
                Divider()
            }
            if diary.entries.isEmpty {
                ContentUnavailableView("Journal vide", systemImage: "record.circle",
                                       description: Text(String(localized: "Les morceaux écoutés au moins 30 secondes apparaîtront ici.")))
            } else {
                List {
                    ForEach(grouped, id: \.0) { day, items in
                        Section(day.formatted(date: .complete, time: .omitted).capitalized) {
                            ForEach(items) { e in
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(e.title).fontWeight(.medium)
                                        Text("\(e.artist) — \(e.album)").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(e.date.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(minWidth: 420, minHeight: 400)
    }
}
