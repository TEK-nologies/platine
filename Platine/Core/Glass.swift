import SwiftUI

/// Liquid Glass (macOS 26 et après), avec un repli sobre sur macOS 14 et 15.
/// Tout le reste de l'app reste identique : le verre ne sert qu'aux éléments qui bougent sous le doigt.
struct GlassCapsule: View {
    var tint: Color = .white
    var body: some View {
        if #available(macOS 26, *) {
            Color.clear.glassEffect(.regular.tint(tint.opacity(0.10)), in: .capsule)
        } else {
            Capsule().fill(tint.opacity(0.14))
        }
    }
}

/// Regroupe plusieurs éléments de verre pour qu'ils fusionnent et se déplacent ensemble.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 6
    @ViewBuilder var content: () -> Content
    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}
