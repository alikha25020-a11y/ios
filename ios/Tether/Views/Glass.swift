import SwiftUI

// Liquid Glass helpers (iOS 26+) with accessible material + hairline-border fallback for iOS 16–25.
// All `#available(iOS 26, *)` checks live here so individual views stay clean.

private struct GlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            if let tint {
                content.glassEffect(interactive ? .regular.tint(tint).interactive() : .regular.tint(tint), in: shape)
            } else {
                content.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
            }
        } else {
            fallback(content)
        }
    }

    @ViewBuilder
    private func fallback(_ content: Content) -> some View {
        let increased = contrast == .increased
        let borderWidth: CGFloat = increased ? 1.0 : 0.5
        let borderColor: Color = {
            if tint != nil {
                return Color.white.opacity(increased ? 0.45 : 0.22)
            }
            if colorScheme == .dark {
                return Color.white.opacity(increased ? 0.36 : 0.16)
            }
            return Color.black.opacity(increased ? 0.28 : 0.10)
        }()

        if let tint {
            if reduceTransparency {
                content
                    .background(tint, in: shape)
                    .overlay(shape.strokeBorder(borderColor, lineWidth: borderWidth))
            } else {
                content
                    .background {
                        ZStack {
                            shape.fill(.ultraThinMaterial)
                            shape.fill(tint.opacity(increased ? 0.90 : 0.78))
                        }
                    }
                    .overlay(shape.strokeBorder(borderColor, lineWidth: borderWidth))
            }
        } else if reduceTransparency {
            content
                .background(Color(.secondarySystemBackground), in: shape)
                .overlay(shape.strokeBorder(borderColor, lineWidth: borderWidth))
        } else {
            content
                .background(.ultraThinMaterial, in: shape)
                .overlay(shape.strokeBorder(borderColor, lineWidth: borderWidth))
        }
    }
}

/// Groups neighbouring floating glass elements so they blend together on iOS 26+.
struct GlassGroup<Content: View>: View {
    let spacing: CGFloat?
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
    }
}

extension View {
    /// Floating capsule surface: interactive Liquid Glass on iOS 26+, ultraThinMaterial with hairline border earlier.
    func glassCapsule(tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(GlassSurfaceModifier(shape: Capsule(), tint: tint, interactive: interactive))
    }

    /// Floating circle surface: interactive Liquid Glass on iOS 26+, ultraThinMaterial with hairline border earlier.
    func glassCircle(tint: Color? = nil, interactive: Bool = true) -> some View {
        modifier(GlassSurfaceModifier(shape: Circle(), tint: tint, interactive: interactive))
    }

    /// Associates a glass element with an identity in a shared namespace so appearing/disappearing capsules morph on iOS 26+.
    @ViewBuilder
    func glassID<ID: Hashable & Sendable>(_ id: ID, in namespace: Namespace.ID) -> some View {
        if #available(iOS 26, *) {
            glassEffectID(id, in: namespace)
        } else {
            self
        }
    }

    /// Minimises the floating tab bar on scroll down on iOS 26+.
    @ViewBuilder
    func tabBarMinimizeOnScrollDown() -> some View {
        if #available(iOS 26, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
}
