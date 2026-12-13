import AppKit
import SwiftUI

/// Lecteur MiniDisc (à dessiner).
final class MiniDiscView: DeckView {
    override func drawBody(_ ctx: CGContext) { drawCase(ctx) }
}
