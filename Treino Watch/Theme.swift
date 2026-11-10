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

    static let corner: CGFloat = 22
}

extension View {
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
