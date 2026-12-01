import SwiftUI

extension Color {
    /// 0xAARRGGBB, the way the Android app writes its colours.
    init(argb: UInt32) {
        self.init(.sRGB,
                  red: Double((argb >> 16) & 0xFF) / 255,
                  green: Double((argb >> 8) & 0xFF) / 255,
                  blue: Double(argb & 0xFF) / 255,
                  opacity: Double((argb >> 24) & 0xFF) / 255)
    }
}

/// The Android app's light and dark palettes.
struct Palette {
    let bg, card, card2, text, sub, accent, onAccent, green, red, nav, navPill, outline, divider, grid: Color
    let types: [Color]
    let dark: Bool

    static let light = Palette(
        bg: Color(argb: 0xFFF4F6FA), card: Color(argb: 0xFFFFFFFF), card2: Color(argb: 0xFFE9EDF4), text: Color(argb: 0xFF14181F),
        sub: Color(argb: 0xFF5F6775), accent: Color(argb: 0xFF2F6FE0), onAccent: .white, green: Color(argb: 0xFF15965A),
        red: Color(argb: 0xFFD63B3B), nav: .white, navPill: Color(argb: 0x262F6FE0), outline: Color(argb: 0x1F14181F),
        divider: Color(argb: 0x1414181F), grid: Color(argb: 0x1414181F),
        types: ([0xFF7C5CE0, 0xFF2F6FE0, 0xFFD98E04, 0xFF0E9AA7, 0xFF15965A, 0xFFD63B3B] as [UInt32]).map { Color(argb: $0) },
        dark: false)

    static let darkPal = Palette(
        bg: Color(argb: 0xFF0E1116), card: Color(argb: 0xFF181C23), card2: Color(argb: 0xFF20252E), text: Color(argb: 0xFFE8EAED),
        sub: Color(argb: 0xFF9AA0A6), accent: Color(argb: 0xFF7FB2FF), onAccent: Color(argb: 0xFF0E1116), green: Color(argb: 0xFF4CD787),
        red: Color(argb: 0xFFFF6B6B), nav: Color(argb: 0xFF151920), navPill: Color(argb: 0x337FB2FF), outline: Color(argb: 0x22FFFFFF),
        divider: Color(argb: 0x14FFFFFF), grid: Color(argb: 0x1AFFFFFF),
        types: ([0xFFB39DFF, 0xFF7FB2FF, 0xFFFFC56B, 0xFF5ED4E0, 0xFF4CD787, 0xFFFF6B6B] as [UInt32]).map { Color(argb: $0) },
        dark: true)

    func change(_ v: Double) -> Color { v >= 0 ? green : red }

    /// Gradients for the Dashboard card stack (the same order as on Android).
    private static let rawGradients: [[UInt32]] = [
        [0xFF5B7CF0, 0xFF8E6CE8], [0xFFE0784F, 0xFFC94F7C], [0xFF2E9C9C, 0xFF3C6FD8], [0xFF7C5CE0, 0xFF5B8DEF],
        [0xFFD98E04, 0xFFE0517A], [0xFF15965A, 0xFF0E9AA7], [0xFFD63B3B, 0xFFE07A2F], [0xFF4B5563, 0xFF1F2937],
    ]
    static let cardGradients: [[Color]] = rawGradients.map { pair in pair.map { Color(argb: $0) } }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Palette.darkPal
}

extension EnvironmentValues {
    var pal: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}
