import SwiftUI

/// Cores e formas da identidade do app: as da marca SportOS, como estão no portal (`packages/web` do SportOS).
/// Ciano da marca sobre superfícies azul-escuras, neutros da escala "slate", cantos de 16 pt nos cartões.
/// O verde-limão e o azul-marinho do app antigo saíram daqui; o limão ficou só nas barras do ícone.
enum Brand {
    /// Ciano da marca (`#00CFFA`): botão principal, destaques e progresso. O texto sobre ele é escuro (`onPrimary`).
    static let primary = Color(BrandPalette.hex(0x00CFFA))
    static let primaryPressed = Color(BrandPalette.hex(0x00B8E0))
    static let onPrimary = Color(BrandPalette.hex(0x060B12))
    /// Superfície escura da marca (cabeçalhos, cartões de destaque, tela de gravação), nos dois modos.
    static let ink = Color(BrandPalette.hex(0x0F1923))
    static let inkSoft = Color(BrandPalette.hex(0x1A2A3A))
    static let inkTrack = Color(BrandPalette.hex(0x24384D))
    /// Texto secundário sobre `ink`.
    static let inkMuted = Color(BrandPalette.hex(0xCBD5E1))
    /// Fundo da tela e dos cartões (mudam com o modo claro/escuro).
    static let background = Color(BrandPalette.background)
    static let surface = Color(BrandPalette.surface)
    static let hairline = Color(BrandPalette.hairline)
    /// Preenchimento discreto de etiquetas e campos, sobre o cartão.
    static let fill = Color(BrandPalette.fill)
    static let orange = Color(BrandPalette.hex(0xF97316))
    static let peach = Color(BrandPalette.hex(0xFFEDD5))
    static let peachText = Color(BrandPalette.hex(0x7C2D12))
    static let amber = Color(BrandPalette.hex(0xFEF3C7))
    static let amberText = Color(BrandPalette.hex(0x78350F))
    static let mint = Color(BrandPalette.hex(0xD1FAE5))
    static let mintText = Color(BrandPalette.hex(0x047857))
    // Medalhas e desafios: cores vivas, que aparecem no fundo claro e no escuro.
    static let sky = Color(BrandPalette.hex(0x38BDF8))
    static let aqua = Color(BrandPalette.hex(0x22D3EE))
    static let flame = Color(BrandPalette.hex(0xFB923C))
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
    /// Texto sobre a cor de destaque (`Color.accentColor`): branco no claro (ciano escuro), quase preto no escuro
    /// (ciano da marca).
    static let onAccent = Color(BrandPalette.onAccent)

    static let corner: CGFloat = 16
    static let buttonCorner: CGFloat = 14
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
    func brandCard(_ background: Color = Brand.surface, padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background, in: RoundedRectangle(cornerRadius: Brand.corner, style: .continuous))
    }
}

/// O tema, para os arquivos que têm um tipo próprio chamado `Brand` (a marca do relógio, em `WatchConnectView`).
typealias AppBrand = Brand

/// Botão principal: ciano da marca com texto escuro.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.bold))
            // Desabilitado: cinza da marca com texto secundário. Antes era o ciano a 45%, e o texto quase sumia.
            .foregroundStyle(isEnabled ? AnyShapeStyle(Brand.onPrimary) : AnyShapeStyle(.secondary))
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(!isEnabled ? Brand.fill : configuration.isPressed ? Brand.primaryPressed : Brand.primary,
                        in: RoundedRectangle(cornerRadius: Brand.buttonCorner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Brand.buttonCorner, style: .continuous)
                .strokeBorder(isEnabled ? Color.clear : Brand.hairline))
    }
}

/// Botão principal pequeno, para dentro de uma linha (Enviar, Aplicar): cápsula ciano, do tamanho do texto.
struct CompactPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.bold))
            .foregroundStyle(Brand.onPrimary)
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .background(configuration.isPressed ? Brand.primaryPressed : Brand.primary, in: Capsule())
    }
}

/// Botão secundário: superfície escura da marca com texto branco.
struct InkButtonStyle: ButtonStyle {
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        // No modo escuro o fundo da tela (`#060B12`) é quase a cor de `ink`: o botão sumia. Sobe um tom e ganha contorno.
        let dark = colorScheme == .dark
        let shape = RoundedRectangle(cornerRadius: Brand.buttonCorner, style: .continuous)
        return configuration.label
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background(configuration.isPressed ? (dark ? Brand.inkTrack : Brand.inkSoft) : (dark ? Brand.inkSoft : Brand.ink),
                        in: shape)
            .overlay(shape.strokeBorder(dark ? Brand.inkTrack : Color.clear))
    }
}

/// Campo de texto fora de formulário (entrar na conta, código de convite): preenchimento discreto e canto da marca,
/// no lugar da caixa do sistema, que fica preta no modo escuro.
struct BrandFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(Brand.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Brand.hairline))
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

extension UIColor {
    /// Cor do UIKit que muda com o modo claro/escuro.
    convenience init(_ pair: BrandPalette.Pair) {
        self.init { traits in
            let c = traits.userInterfaceStyle == .dark ? pair.dark : pair.light
            return UIColor(red: c.r, green: c.g, blue: c.b, alpha: 1)
        }
    }
}

extension Color {
    /// Cor fixa a partir dos valores da paleta.
    init(_ c: BrandPalette.RGB) {
        self.init(red: c.r, green: c.g, blue: c.b)
    }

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

extension ActivityKind {
    /// Cor do ícone da modalidade: corrida na cor de destaque, força em roxo, descanso discreto.
    var tint: Color {
        switch self {
        case .running: return .accentColor
        case .strength: return Brand.strengthText
        case .rest: return .secondary
        }
    }
}
