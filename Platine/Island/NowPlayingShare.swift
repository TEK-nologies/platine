import SwiftUI
import UniformTypeIdentifiers

/// Image « J'écoute » à partager avec le menu de partage d'Apple (Messages, AirDrop, Notes, Mail…).
/// Rendue seulement au moment du partage.
struct NowPlayingShareItem: Transferable {
    let title: String
    let artist: String
    let artwork: NSImage?
    let accent: Color

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            await MainActor.run { item.png() } ?? Data()
        }
        .suggestedFileName(String(localized: "J'écoute.png"))
    }

    @MainActor func png() -> Data? {
        let renderer = ImageRenderer(content: NowPlayingCard(title: title, artist: artist, artwork: artwork, accent: accent))
        renderer.scale = 2
        guard let cg = renderer.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }
}

struct NowPlayingCard: View {
    let title: String
    let artist: String
    let artwork: NSImage?
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ArtworkView(image: artwork, cornerRadius: 18)
                .frame(width: 320, height: 320)
                .shadow(color: .black.opacity(0.45), radius: 24, y: 12)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 26, weight: .bold)).lineLimit(2)
                Text(artist).font(.system(size: 19)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
            }
            HStack(spacing: 6) {
                Image(systemName: "record.circle.fill")
                Text(String(localized: "J'écoute · Platine"))
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white.opacity(0.55))
        }
        .foregroundStyle(.white)
        .padding(36)
        .frame(width: 392, alignment: .leading)
        .background(
            ZStack {
                Color.black
                LinearGradient(colors: [accent.opacity(0.75), accent.opacity(0.25), .black],
                               startPoint: .topLeading, endPoint: .bottom)
            }
        )
    }
}
