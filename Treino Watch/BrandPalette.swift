import Foundation

/// Cores semânticas do app em RGB (0…1), para o modo claro e o escuro. Fica sem SwiftUI para o teste de
/// contraste rodar no Mac (`scripts/testar-app.sh`). `Theme.swift` transforma em `Color`.
enum BrandPalette {
    struct RGB { let r: Double, g: Double, b: Double }
    struct Pair { let light: RGB, dark: RGB }

    static func hex(_ value: Int) -> RGB {
        RGB(r: Double((value >> 16) & 255) / 255, g: Double((value >> 8) & 255) / 255, b: Double(value & 255) / 255)
    }

    // Texto sobre o fundo padrão dos cartões.
    static let successText = Pair(light: hex(0x0E5A34), dark: hex(0x5FDD8A))
    static let warningText = Pair(light: hex(0x8A4300), dark: hex(0xFFB14A))
    static let dangerText = Pair(light: hex(0xB3261E), dark: hex(0xFF8A80))
    static let infoText = Pair(light: hex(0x2450B8), dark: hex(0x8FB0FF))
    static let strengthText = Pair(light: hex(0x6B35B8), dark: hex(0xC9A6FF))

    // Fundos suaves (cartões e etiquetas) e o texto que vai sobre cada um.
    static let successSoft = Pair(light: hex(0xDDF5E6), dark: hex(0x163A27))
    static let warningSoft = Pair(light: hex(0xFFF4D6), dark: hex(0x3D2B0A))
    static let onWarningSoft = Pair(light: hex(0x4A2E00), dark: hex(0xFFD98A))
    static let accentSoft = Pair(light: hex(0xFFE9DB), dark: hex(0x40210F))
    static let onAccentSoft = Pair(light: hex(0x5C2605), dark: hex(0xFFC9A3))
    static let dangerSoft = Pair(light: hex(0xFDE7E5), dark: hex(0x3F1513))

    /// Texto sobre a cor de destaque do app: branco no claro (fundo azul-marinho), azul-marinho no escuro
    /// (fundo verde-limão).
    static let onAccent = Pair(light: hex(0xFFFFFF), dark: hex(0x1B2556))
    /// A cor de destaque em si (a do `AccentColor` dos recursos), para o teste.
    static let accent = Pair(light: hex(0x1B2556), dark: hex(0xC0F43F))

    // Fundos de referência do sistema, para o teste.
    static let cardLight = hex(0xFFFFFF), groupedLight = hex(0xF2F2F7)
    static let cardDark = hex(0x1C1C1E), groupedDark = hex(0x000000)

    /// Contraste WCAG entre duas cores (1 a 21).
    static func contrast(_ a: RGB, _ b: RGB) -> Double {
        func channel(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func luminance(_ c: RGB) -> Double { 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b) }
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}
