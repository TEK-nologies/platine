import AppKit
import SwiftUI

/// Clé MP3 (à dessiner).
final class StickPlayerView: DeckView {
    override func drawBody(_ ctx: CGContext) { drawCase(ctx) }
}
