import SwiftUI

public enum DSTheme {
    // Deep anodized boutique hardware palette
    public static let chassisTop     = Color(red: 0.085, green: 0.095, blue: 0.12)
    public static let chassisBottom  = Color(red: 0.045, green: 0.050, blue: 0.068)
    public static let chassisBg      = Color(red: 0.065, green: 0.072, blue: 0.092)

    public static let panelTop       = Color(red: 0.125, green: 0.135, blue: 0.165)
    public static let panelBottom    = Color(red: 0.090, green: 0.098, blue: 0.122)
    public static let panelBg        = Color(red: 0.110, green: 0.118, blue: 0.145)
    public static let stripBg        = Color(red: 0.14, green: 0.15, blue: 0.18)

    public static let borderSubtle   = Color.white.opacity(0.09)
    public static let borderTopSheen = Color.white.opacity(0.18)
    public static let borderStrong   = Color.white.opacity(0.24)

    // Signature neon-analog LEDs
    public static let impactOrange   = Color(red: 1.00, green: 0.42, blue: 0.14)
    public static let ledRed         = Color(red: 1.00, green: 0.24, blue: 0.34)
    public static let ledBlue        = Color(red: 0.22, green: 0.66, blue: 1.00)
    public static let ledPurple      = Color(red: 0.76, green: 0.38, blue: 1.00)
    public static let ledCyanPLock   = Color(red: 0.08, green: 0.92, blue: 0.86)
    public static let ledAmber       = Color(red: 1.00, green: 0.72, blue: 0.18)
    public static let ledGreen       = Color(red: 0.20, green: 0.90, blue: 0.52)
    public static let focusGold      = Color(red: 1.00, green: 0.86, blue: 0.30)

    // Per-instrument family signature accents
    public static let accentKick     = Color(red: 1.00, green: 0.43, blue: 0.15)
    public static let accentSnare1   = Color(red: 1.00, green: 0.27, blue: 0.38)
    public static let accentSnare2   = Color(red: 1.00, green: 0.56, blue: 0.18)
    public static let accentTom      = Color(red: 0.98, green: 0.74, blue: 0.20)
    public static let accentCym      = Color(red: 0.24, green: 0.76, blue: 1.00)
    public static let accentCH       = Color(red: 0.18, green: 0.85, blue: 0.76)
    public static let accentOH       = Color(red: 0.14, green: 0.88, blue: 0.96)
    public static let accentFM       = Color(red: 0.76, green: 0.44, blue: 1.00)

    public static let textPrimary    = Color(white: 0.95)
    public static let textSecondary  = Color(white: 0.64)
    public static let textMuted      = Color(white: 0.44)

    public static func accentColor(for inst: DrumSoupInstrumentID) -> Color {
        switch inst {
        case DSInstrumentKick:      return accentKick
        case DSInstrumentSnare1:    return accentSnare1
        case DSInstrumentSnare2:    return accentSnare2
        case DSInstrumentTomHi,
             DSInstrumentTomLow:    return accentTom
        case DSInstrumentCymbal,
             DSInstrumentCowbell:   return accentCym
        case DSInstrumentClosedHat: return accentCH
        case DSInstrumentOpenHat:   return accentOH
        case DSInstrumentFM:        return accentFM
        default:                    return impactOrange
        }
    }

    public static var chassisGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.11, green: 0.12, blue: 0.155),
                Color(red: 0.075, green: 0.082, blue: 0.108),
                Color(red: 0.055, green: 0.058, blue: 0.078)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Iridescent ("schillernd") prism gradient for modern OP-1 / boutique groovebox rim accents
    public static var iridescentGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.20, green: 0.88, blue: 0.98),
                Color(red: 0.68, green: 0.44, blue: 1.00),
                Color(red: 1.00, green: 0.36, blue: 0.58),
                Color(red: 1.00, green: 0.64, blue: 0.18),
                Color(red: 0.24, green: 0.94, blue: 0.72)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    public static var iridescentAngular: AngularGradient {
        AngularGradient(
            colors: [
                Color(red: 0.20, green: 0.88, blue: 0.98),
                Color(red: 0.68, green: 0.44, blue: 1.00),
                Color(red: 1.00, green: 0.36, blue: 0.58),
                Color(red: 1.00, green: 0.64, blue: 0.18),
                Color(red: 0.24, green: 0.94, blue: 0.72),
                Color(red: 0.20, green: 0.88, blue: 0.98)
            ],
            center: .center
        )
    }

    public static var panelGradient: LinearGradient {
        LinearGradient(colors: [panelTop, panelBottom], startPoint: .top, endPoint: .bottom)
    }

    public static var panelStrokeGradient: LinearGradient {
        LinearGradient(
            colors: [
                Color(red: 0.42, green: 0.85, blue: 1.00).opacity(0.28),
                Color(red: 0.78, green: 0.48, blue: 1.00).opacity(0.18),
                Color(red: 1.00, green: 0.52, blue: 0.26).opacity(0.22),
                Color.black.opacity(0.45)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

public struct HardwareScrew: View {
    public var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(white: 0.32), Color(white: 0.10)],
                        center: .topLeading,
                        startRadius: 0.5,
                        endRadius: 6
                    )
                )
                .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 0.6))
                .frame(width: 9, height: 9)
            Rectangle()
                .fill(Color.black.opacity(0.75))
                .frame(width: 5.5, height: 1.2)
                .rotationEffect(.degrees(-32))
        }
    }
}

public struct SpeakerGrilleMatrix: View {
    public var columns: Int = 8
    public var rows: Int = 3

    public var body: some View {
        VStack(spacing: 2.5) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(spacing: 2.5) {
                    ForEach(0..<columns, id: \.self) { _ in
                        Circle()
                            .fill(Color.black.opacity(0.78))
                            .overlay(Circle().stroke(Color.white.opacity(0.10), lineWidth: 0.4))
                            .frame(width: 2.6, height: 2.6)
                    }
                }
            }
        }
    }
}

public struct ModuleCard<Content: View>: View {
    public var glowColor: Color = .clear
    public var borderColor: Color? = nil
    public let content: Content

    public init(glowColor: Color = .clear, borderColor: Color? = nil, @ViewBuilder content: () -> Content) {
        self.glowColor = glowColor
        self.borderColor = borderColor
        self.content = content()
    }

    public var body: some View {
        content
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(DSTheme.panelGradient)
                    if glowColor != .clear {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(
                                RadialGradient(
                                    colors: [glowColor.opacity(0.16), .clear],
                                    center: .top,
                                    startRadius: 8,
                                    endRadius: 220
                                )
                            )
                    }
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        borderColor.map { AnyShapeStyle($0) } ?? AnyShapeStyle(DSTheme.panelStrokeGradient),
                        lineWidth: borderColor != nil ? 1.4 : 1.0
                    )
            )
            .shadow(color: Color.black.opacity(0.45), radius: 8, x: 0, y: 4)
    }
}

public struct KeycapBadge: View {
    public let text: String
    public var accent: Color = DSTheme.textSecondary

    public init(_ text: String, accent: Color = DSTheme.textSecondary) {
        self.text = text
        self.accent = accent
    }

    public var body: some View {
        Text(text)
            .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
            .foregroundColor(accent)
            .padding(.horizontal, 4)
            .padding(.vertical, 1.5)
            .background(
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(Color.black.opacity(0.62))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .stroke(accent.opacity(0.38), lineWidth: 0.75)
                    )
            )
    }
}

public struct HardwareButton: View {
    public let title: String
    public var subLabel: String? = nil
    public var keyHint: String? = nil
    public var isLit: Bool = false
    public var litColor: Color = DSTheme.impactOrange
    public var width: CGFloat? = nil
    public var height: CGFloat = 28
    public let action: () -> Void

    @State private var isHovered: Bool = false

    public var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: isLit
                                    ? [litColor.opacity(0.42), litColor.opacity(0.20)]
                                    : [Color(white: isHovered ? 0.27 : 0.21), Color(white: 0.13)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(
                                    isLit ? litColor : Color.white.opacity(isHovered ? 0.34 : 0.16),
                                    lineWidth: isLit ? 1.4 : 0.9
                                )
                        )

                    // Top micro LED pipe
                    VStack {
                        Capsule()
                            .fill(isLit ? litColor : Color.white.opacity(0.14))
                            .frame(width: (width ?? 48) * 0.48, height: 2.2)
                            .padding(.top, 2.5)
                        Spacer()
                    }

                    HStack(spacing: 3) {
                        Text(title)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(isLit ? .white : DSTheme.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                        if let hint = keyHint {
                            KeycapBadge(hint, accent: isLit ? .white.opacity(0.95) : DSTheme.textSecondary)
                        }
                    }
                    .padding(.top, 2)
                    .padding(.horizontal, 5)
                }
                .frame(width: width, height: height)

                if let sub = subLabel {
                    Text(sub)
                        .font(.system(size: 8, weight: .medium))
                        .foregroundColor(DSTheme.textSecondary)
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
