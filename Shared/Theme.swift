import SwiftUI

/// The look shared by the app and its widgets, taken from a car's instrument lighting: the line being sung is amber.
/// Both colours follow day and night mode, because CarPlay switches between them.
struct Amber: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        environment.colorScheme == .dark ? Color(red: 1, green: 0.70, blue: 0.24) : Color(red: 0.66, green: 0.36, blue: 0)
    }
}

struct Ink: ShapeStyle {
    func resolve(in environment: EnvironmentValues) -> Color {
        environment.colorScheme == .dark ? Color(red: 0.055, green: 0.059, blue: 0.075) : Color(red: 0.98, green: 0.976, blue: 0.965)
    }
}

extension ShapeStyle where Self == Amber { static var amber: Amber { Amber() } }
extension ShapeStyle where Self == Ink { static var ink: Ink { Ink() } }

/// Three lines of lyrics with the middle one half sung, as on the app icon.
struct LyricMark: View {
    var size: CGFloat = 56

    var body: some View {
        VStack(alignment: .leading, spacing: size * 0.13) {
            Capsule().fill(.primary.opacity(0.3)).frame(width: size * 0.62, height: size * 0.16)
            ZStack(alignment: .leading) {
                Capsule().fill(.amber.opacity(0.35)).frame(width: size)
                Capsule().fill(.amber).frame(width: size * 0.64)
            }
            .frame(height: size * 0.2)
            Capsule().fill(.primary.opacity(0.3)).frame(width: size * 0.78, height: size * 0.16)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
