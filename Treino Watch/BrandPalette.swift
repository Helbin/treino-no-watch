import Foundation

/// Cores semânticas do app em RGB (0…1), para o modo claro e o escuro. Fica sem SwiftUI para o teste de
/// contraste rodar no Mac (`scripts/testar-app.sh`). `Theme.swift` transforma em `Color`.
enum BrandPalette {
    struct RGB { let r: Double, g: Double, b: Double }
    struct Pair { let light: RGB, dark: RGB }

    static func hex(_ value: Int) -> RGB {
        RGB(r: Double((value >> 16) & 255) / 255, g: Double((value >> 8) & 255) / 255, b: Double(value & 255) / 255)
    }

    // Texto sobre o fundo padrão dos cartões (escala do portal do SportOS: emerald, amber, red, cyan, violet).
    static let successText = Pair(light: hex(0x047857), dark: hex(0x34D399))
    static let warningText = Pair(light: hex(0xB45309), dark: hex(0xFBBF24))
    static let dangerText = Pair(light: hex(0xB91C1C), dark: hex(0xF87171))
    static let infoText = Pair(light: hex(0x0E7490), dark: hex(0x22D3EE))
    static let strengthText = Pair(light: hex(0x6D28D9), dark: hex(0xC4B5FD))

    // Fundos suaves (cartões e etiquetas) e o texto que vai sobre cada um.
    static let successSoft = Pair(light: hex(0xD1FAE5), dark: hex(0x0B3B2E))
    static let warningSoft = Pair(light: hex(0xFEF3C7), dark: hex(0x3B2A0A))
    static let onWarningSoft = Pair(light: hex(0x78350F), dark: hex(0xFDE68A))
    static let accentSoft = Pair(light: hex(0xFFEDD5), dark: hex(0x431407))
    static let onAccentSoft = Pair(light: hex(0x7C2D12), dark: hex(0xFDBA74))
    static let dangerSoft = Pair(light: hex(0xFEE2E2), dark: hex(0x3F1518))

    /// Texto sobre a cor de destaque do app: branco no claro (ciano escuro), quase preto no escuro (ciano da marca).
    static let onAccent = Pair(light: hex(0xFFFFFF), dark: hex(0x060B12))
    /// A cor de destaque em si (a do `AccentColor` dos recursos), para o teste. No claro é o ciano escurecido
    /// (`cyan-700` do portal): o ciano da marca não dá contraste para texto sobre branco.
    static let accent = Pair(light: hex(0x0E7490), dark: hex(0x00CFFA))

    // Superfícies do SportOS: fundo da tela, cartão e linha fina.
    static let background = Pair(light: hex(0xF8FAFC), dark: hex(0x060B12))
    static let surface = Pair(light: hex(0xFFFFFF), dark: hex(0x111B27))
    static let hairline = Pair(light: hex(0xE2E8F0), dark: hex(0x1A2A3A))
    static let fill = Pair(light: hex(0xF1F5F9), dark: hex(0x1A2A3A))

    // Fundos de referência, para o teste.
    static let cardLight = hex(0xFFFFFF), groupedLight = hex(0xF8FAFC)
    static let cardDark = hex(0x111B27), groupedDark = hex(0x060B12)

    /// Contraste WCAG entre duas cores (1 a 21).
    static func contrast(_ a: RGB, _ b: RGB) -> Double {
        func channel(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        func luminance(_ c: RGB) -> Double { 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b) }
        let (la, lb) = (luminance(a), luminance(b))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }
}
