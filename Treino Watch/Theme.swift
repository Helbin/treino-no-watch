import SwiftUI

/// Cores e formas da identidade do app (as do ícone: azul-marinho e verde-limão).
enum Brand {
    static let navy = Color(red: 0.106, green: 0.145, blue: 0.337)
    static let navySoft = Color(red: 0.137, green: 0.184, blue: 0.420)
    static let navyTrack = Color(red: 0.200, green: 0.251, blue: 0.478)
    static let navyMuted = Color(red: 0.788, green: 0.824, blue: 0.949)
    static let lime = Color(red: 0.753, green: 0.957, blue: 0.247)
    static let teal = Color(red: 0.059, green: 0.310, blue: 0.400)
    static let orange = Color(red: 0.949, green: 0.416, blue: 0.106)
    static let peach = Color(red: 1.0, green: 0.914, blue: 0.859)
    static let peachText = Color(red: 0.361, green: 0.149, blue: 0.020)
    static let amber = Color(red: 1.0, green: 0.957, blue: 0.839)
    static let amberText = Color(red: 0.290, green: 0.180, blue: 0.0)
    static let mint = Color(red: 0.867, green: 0.961, blue: 0.902)
    static let mintText = Color(red: 0.055, green: 0.353, blue: 0.204)
    // Medalhas e desafios: cores vivas, que aparecem no fundo claro e no escuro.
    static let sky = Color(red: 0.357, green: 0.549, blue: 1.0)
    static let cyan = Color(red: 0.180, green: 0.769, blue: 0.839)
    static let flame = Color(red: 1.0, green: 0.478, blue: 0.184)
    static let bronze = Color(red: 0.816, green: 0.541, blue: 0.306)
    static let silver = Color(red: 0.780, green: 0.804, blue: 0.839)
    static let gold = Color(red: 0.961, green: 0.773, blue: 0.259)

    // Cores semânticas (mudam com o modo claro/escuro; valores e contraste em BrandPalette).
    static let successText = Color(BrandPalette.successText)
    static let warningText = Color(BrandPalette.warningText)
    static let dangerText = Color(BrandPalette.dangerText)
    static let infoText = Color(BrandPalette.infoText)
    static let strengthText = Color(BrandPalette.strengthText)
    static let successSoft = Color(BrandPalette.successSoft)
    static let warningSoft = Color(BrandPalette.warningSoft)
    static let onWarningSoft = Color(BrandPalette.onWarningSoft)
    static let accentSoft = Color(BrandPalette.accentSoft)
    static let onAccentSoft = Color(BrandPalette.onAccentSoft)
    static let dangerSoft = Color(BrandPalette.dangerSoft)
    /// Texto sobre a cor de destaque (`Color.accentColor`): branco no claro (fundo azul-marinho), azul-marinho no
    /// escuro (fundo verde-limão).
    static let onAccent = Color(BrandPalette.onAccent)

    static let corner: CGFloat = 22
}

extension View {
    /// Listas de conteúdo (Turma, calendário do aluno, Você, detalhe e análise do treino) no visual da marca:
    /// títulos de seção grandes e fortes (sem caixa alta), cartões com folga entre si e linhas mais altas.
    /// Os Ajustes continuam com a lista padrão do iOS.
    func brandList() -> some View {
        self
            .listStyle(.insetGrouped)
            .headerProminence(.increased)
            .listSectionSpacing(18)
            .environment(\.defaultMinListRowHeight, 50)
    }

    /// Cartão arredondado da nova interface.
    func brandCard(_ background: Color = Color(.secondarySystemGroupedBackground), padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background, in: RoundedRectangle(cornerRadius: Brand.corner, style: .continuous))
    }
}

/// Botão principal: verde-limão com texto azul-marinho.
struct LimeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.heavy))
            .foregroundStyle(Brand.navy)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Brand.lime.opacity(configuration.isPressed ? 0.75 : 1),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Botão secundário: azul-marinho com texto branco.
struct NavyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.heavy))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(Brand.navy.opacity(configuration.isPressed ? 0.8 : 1),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Erro de uma ação, sempre do mesmo jeito: ícone, texto legível e fundo suave.
/// Numa linha de lista, acrescente `.errorRow()` para a nota ocupar a linha toda.
struct ErrorNote: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle.fill")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Brand.dangerText)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.dangerSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(localized: "Erro: \(text)"))
    }

    /// Para usar como linha de `List`/`Form`: sem o fundo e as margens da linha.
    func errorRow() -> some View {
        self.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
    }
}

extension Color {
    /// Cor que muda com o modo claro/escuro.
    init(_ pair: BrandPalette.Pair) {
        self.init(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? pair.dark : pair.light
            return UIColor(red: c.r, green: c.g, blue: c.b, alpha: 1)
        })
    }

    /// Cor a partir de "#RRGGBB" (cor da assessoria). Nil se o texto não for uma cor.
    init?(hex: String?) {
        guard let hex, hex.count == 7, hex.hasPrefix("#"), let value = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 255) / 255, green: Double((value >> 8) & 255) / 255, blue: Double(value & 255) / 255)
    }

    /// "#RRGGBB" desta cor.
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> Int { Int((min(1, max(0, v)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(r), byte(g), byte(b))
    }
}
