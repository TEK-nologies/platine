import SwiftUI

/// Liquid Glass, uniquement si l'utilisateur l'a choisi dans Réglages › Île › Apparence, sur macOS 26 et après.
/// Principes d'Apple respectés : le verre reste sur la couche des commandes (ici, l'onglet actif de l'île),
/// jamais sur le contenu ; un seul élément, sans empilement ; et il disparaît si « Réduire la transparence »
/// est activé dans Accessibilité. Dans tous les autres cas, la pastille discrète d'avant s'affiche.
struct GlassCapsule: View {
    @ObservedObject private var prefs = Prefs.shared
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if #available(macOS 26, *), prefs.liquidGlass, !reduceTransparency {
            Color.clear.glassEffect(.regular, in: .capsule)
        } else {
            Capsule().fill(.white.opacity(0.14))
        }
    }
}
