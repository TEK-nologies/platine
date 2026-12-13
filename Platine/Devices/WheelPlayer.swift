import AppKit
import SwiftUI

/// Baladeur à molette (à dessiner).
final class WheelPlayerView: DeckView {
    override func drawBody(_ ctx: CGContext) { drawCase(ctx) }
}
