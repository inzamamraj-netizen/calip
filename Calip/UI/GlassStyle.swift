import SwiftUI

struct GlassCard: ViewModifier {
    var cornerRadius: CGFloat = 12
    var material: Material = .ultraThinMaterial
    var strokeOpacity: Double = 0.08

    func body(content: Content) -> some View {
        content
            .background(material, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(strokeOpacity), lineWidth: 0.5)
            )
    }
}

struct GlassPill: ViewModifier {
    var material: Material = .ultraThinMaterial
    func body(content: Content) -> some View {
        content
            .background(material, in: Capsule())
            .overlay(
                Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
            )
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat = 12,
                   material: Material = .ultraThinMaterial,
                   strokeOpacity: Double = 0.08) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius, material: material, strokeOpacity: strokeOpacity))
    }

    func glassPill(material: Material = .ultraThinMaterial) -> some View {
        modifier(GlassPill(material: material))
    }
}
