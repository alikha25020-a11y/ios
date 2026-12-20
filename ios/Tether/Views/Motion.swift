import SwiftUI

/// System-style spring animations and transitions, with automatic Reduce Motion cross-fade fallbacks.
enum Motion {
    static var snappy: Animation {
        if #available(iOS 17, *) { return .snappy }
        return .spring(response: 0.35, dampingFraction: 0.86)
    }

    static var smooth: Animation {
        if #available(iOS 17, *) { return .smooth }
        return .spring(response: 0.35, dampingFraction: 0.86)
    }

    /// Returns a subtle cross-fade animation when Reduce Motion is enabled.
    static func adaptive(_ animation: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : animation
    }

    static func capsuleTransition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }

    static func matchTransition(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity)
    }
}

private struct BounceSymbolModifier<V: Equatable>: ViewModifier {
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if #available(iOS 17, *), !reduceMotion {
            content.symbolEffect(.bounce, value: value)
        } else {
            content
        }
    }
}

private struct ZoomSourceModifier<ID: Hashable>: ViewModifier {
    let id: ID
    let namespace: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if #available(iOS 18, *), !reduceMotion {
            content.matchedTransitionSource(id: id, in: namespace)
        } else {
            content
        }
    }
}

private struct ZoomDestinationModifier<ID: Hashable>: ViewModifier {
    let id: ID
    let namespace: Namespace.ID
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if #available(iOS 18, *), !reduceMotion {
            content.navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            content
        }
    }
}

extension View {
    /// One-shot symbol bounce on iOS 17+ (disabled when Reduce Motion is on).
    func bounceSymbol<V: Equatable>(value: V) -> some View {
        modifier(BounceSymbolModifier(value: value))
    }

    /// Marks an avatar / row element as the source for a zoom navigation transition on iOS 18+.
    func zoomSource<ID: Hashable>(id: ID, in namespace: Namespace.ID) -> some View {
        modifier(ZoomSourceModifier(id: id, namespace: namespace))
    }

    /// Presents a pushed detail screen with the system zoom transition from `sourceID` on iOS 18+.
    func zoomDestination<ID: Hashable>(id: ID, in namespace: Namespace.ID) -> some View {
        modifier(ZoomDestinationModifier(id: id, namespace: namespace))
    }

    /// Numeric text transition (e.g. call status to duration and ticking seconds), disabled when Reduce Motion is on.
    @ViewBuilder
    func numericContentTransition(reduceMotion: Bool) -> some View {
        if reduceMotion {
            self
        } else {
            contentTransition(.numericText())
        }
    }
}
