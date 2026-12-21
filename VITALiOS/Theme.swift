import SwiftUI

enum VITALTheme {
    static let background = Color(red: 0.035, green: 0.047, blue: 0.059)
    static let surface = Color(red: 0.075, green: 0.090, blue: 0.105)
    static let surfaceRaised = Color(red: 0.105, green: 0.125, blue: 0.145)
    static let accent = Color(red: 0.31, green: 0.91, blue: 0.72)
    static let secondaryAccent = Color(red: 0.40, green: 0.71, blue: 0.96)
    static let muted = Color(red: 0.56, green: 0.61, blue: 0.66)
    static let warning = Color(red: 1.0, green: 0.72, blue: 0.32)
}

struct ScreenBackground<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            VITALTheme.background.ignoresSafeArea()
            content
        }
    }
}

struct SectionHeading: View {
    let title: String
    var subtitle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .tracking(1.5)
                .foregroundStyle(VITALTheme.muted)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 13))
                    .foregroundStyle(VITALTheme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Panel<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(VITALTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(.white.opacity(0.055), lineWidth: 1)
        }
    }
}
