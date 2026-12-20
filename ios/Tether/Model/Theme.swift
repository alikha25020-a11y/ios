import Perception
import SwiftUI
import UIKit

/// User-selected light / dark / system appearance, stored in UserDefaults.
enum AppAppearance: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    static let key = "appAppearance"

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

/// User-selected accent colour, stored in UserDefaults (Green by default, like Apple's Phone app).
enum AppAccent: String, CaseIterable, Identifiable, Sendable {
    case green, blue, orange, pink, purple, graphite

    static let key = "appAccent"

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .green: .green
        case .blue: .blue
        case .orange: .orange
        case .pink: .pink
        case .purple: .purple
        case .graphite:
            Color(uiColor: UIColor { tc in
                tc.userInterfaceStyle == .dark ? UIColor(white: 0.72, alpha: 1) : UIColor(white: 0.36, alpha: 1)
            })
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .green: "Green"
        case .blue: "Blue"
        case .orange: "Orange"
        case .pink: "Pink"
        case .purple: "Purple"
        case .graphite: "Graphite"
        }
    }
}

/// Reactive appearance & accent settings persisted in UserDefaults.
@MainActor @Perceptible
final class ThemeSettings {
    static let shared = ThemeSettings()

    var appearance: AppAppearance {
        didSet { UserDefaults.standard.set(appearance.rawValue, forKey: AppAppearance.key) }
    }

    var accent: AppAccent {
        didSet { UserDefaults.standard.set(accent.rawValue, forKey: AppAccent.key) }
    }

    init() {
        let defaults = UserDefaults.standard
        appearance = defaults.string(forKey: AppAppearance.key).flatMap(AppAppearance.init(rawValue:)) ?? .system
        accent = defaults.string(forKey: AppAccent.key).flatMap(AppAccent.init(rawValue:)) ?? .green
    }
}

private struct ThemeKey: EnvironmentKey {
    @MainActor static var defaultValue: ThemeSettings { ThemeSettings.shared }
}

extension EnvironmentValues {
    var theme: ThemeSettings {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

private struct AppThemeModifier: ViewModifier {
    @Environment(\.theme) private var theme

    func body(content: Content) -> some View {
        WithPerceptionTracking {
            content
                .preferredColorScheme(theme.appearance.colorScheme)
                .tint(theme.accent.color)
        }
    }
}

extension View {
    /// Applies the user's chosen appearance and accent colour (used at the root and on every presented sheet).
    func appTheme() -> some View {
        environment(\.theme, ThemeSettings.shared)
            .modifier(AppThemeModifier())
    }
}
