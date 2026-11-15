import CoreGraphics
import Foundation

/// Onde ficam os números no cartão de compartilhar. Só geometria (sem SwiftUI), para dar para testar no Mac.
///
/// A regra: os números ocupam um retângulo (`metricsRect`) e o percurso é enquadrado no que sobra
/// (`routeArea`), então um nunca cobre o outro. Com foto, o modo automático (`best`) escolhe o lugar que menos
/// cobre as pessoas e os objetos principais que o iPhone encontrou na imagem.
enum ShareLayout: String, CaseIterable, Identifiable {
    case stripBottom, stripTop
    case boxBottomLeading, boxBottomTrailing, boxTopLeading, boxTopTrailing
    case columnLeading, columnTrailing

    var id: String { rawValue }

    enum Shape { case strip, box, column }

    var shape: Shape {
        switch self {
        case .stripTop, .stripBottom: return .strip
        case .columnLeading, .columnTrailing: return .column
        default: return .box
        }
    }

    var isTop: Bool { [.stripTop, .boxTopLeading, .boxTopTrailing].contains(self) }
    var isLeading: Bool { [.boxTopLeading, .boxBottomLeading, .columnLeading].contains(self) }

    static let margin: CGFloat = 16
    /// Folga entre os números e o percurso.
    static let gap: CGFloat = 10
    /// Distância mínima do percurso até a borda do cartão.
    static let routeInset: CGFloat = 24

    static func stripHeight(_ size: CGSize) -> CGFloat { size.height < 420 ? 168 : 186 }
    static func boxSize(_ size: CGSize) -> CGSize { CGSize(width: min(204, size.width * 0.62), height: 178) }
    static func columnWidth(_ size: CGSize) -> CGFloat { min(150, size.width * 0.42) }

    /// Retângulo dos números (com o fundo escurecido que os acompanha), em pontos do cartão.
    func metricsRect(in size: CGSize) -> CGRect {
        let m = Self.margin
        switch shape {
        case .strip:
            let h = Self.stripHeight(size)
            return CGRect(x: 0, y: isTop ? 0 : size.height - h, width: size.width, height: h)
        case .column:
            let w = Self.columnWidth(size)
            return CGRect(x: isLeading ? 0 : size.width - w, y: 0, width: w, height: size.height)
        case .box:
            let box = Self.boxSize(size)
            return CGRect(x: isLeading ? m : size.width - m - box.width,
                          y: isTop ? m : size.height - m - box.height,
                          width: box.width, height: box.height)
        }
    }

    /// Onde o percurso pode ser desenhado: o maior retângulo livre ao lado dos números.
    func routeArea(in size: CGSize) -> CGRect {
        let r = metricsRect(in: size), inset = Self.routeInset, gap = Self.gap
        let full = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
        // Acima/abaixo dos números (largura toda) e ao lado deles (altura toda).
        let vertical = isTop
            ? CGRect(x: full.minX, y: r.maxY + gap, width: full.width, height: full.maxY - r.maxY - gap)
            : CGRect(x: full.minX, y: full.minY, width: full.width, height: r.minY - gap - full.minY)
        let horizontal = isLeading
            ? CGRect(x: r.maxX + gap, y: full.minY, width: full.maxX - r.maxX - gap, height: full.height)
            : CGRect(x: full.minX, y: full.minY, width: r.minX - gap - full.minX, height: full.height)
        switch shape {
        case .strip: return vertical
        case .column: return horizontal
        case .box: return Self.area(vertical) >= Self.area(horizontal) ? vertical : horizontal
        }
    }

    /// Lugar que menos cobre as áreas importantes (em pontos do cartão). Empate fica com a ordem de `allCases`
    /// (faixa embaixo primeiro, o jeito mais comum).
    static func best(avoiding important: [CGRect], size: CGSize) -> ShareLayout {
        guard !important.isEmpty else { return .stripBottom }
        let card = CGRect(origin: .zero, size: size)
        let visible = important.map { $0.intersection(card) }.filter { !$0.isNull && area($0) > 0 }
        // Diferenças menores que 1% do cartão não contam: prefere o lugar mais comum.
        let tolerance = area(card) * 0.01
        var choice = ShareLayout.stripBottom
        var lowest = CGFloat.greatestFiniteMagnitude
        for layout in allCases {
            let rect = layout.metricsRect(in: size)
            let covered = visible.reduce(0) { $0 + area($1.intersection(rect)) }
            if covered < lowest - tolerance {
                lowest = covered
                choice = layout
            }
        }
        return choice
    }

    static func area(_ rect: CGRect) -> CGFloat {
        rect.isNull || rect.width <= 0 || rect.height <= 0 ? 0 : rect.width * rect.height
    }
}

/// Enquadramento da foto no cartão: preenche o cartão todo, com zoom e deslocamento escolhidos pela pessoa.
enum SharePhotoFrame {
    /// Retângulo onde a foto é desenhada (pode passar das bordas do cartão).
    static func displayed(image: CGSize, card: CGSize, zoom: CGFloat, offset: CGSize) -> CGRect {
        guard image.width > 0, image.height > 0 else { return CGRect(origin: .zero, size: card) }
        let scale = max(card.width / image.width, card.height / image.height) * max(1, zoom)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(x: (card.width - size.width) / 2 + offset.width,
                      y: (card.height - size.height) / 2 + offset.height,
                      width: size.width, height: size.height)
    }

    /// Deslocamento limitado para a foto nunca deixar borda vazia no cartão.
    static func clamped(_ offset: CGSize, image: CGSize, card: CGSize, zoom: CGFloat) -> CGSize {
        let rect = displayed(image: image, card: card, zoom: zoom, offset: .zero)
        let maxX = max(0, (rect.width - card.width) / 2), maxY = max(0, (rect.height - card.height) / 2)
        return CGSize(width: min(maxX, max(-maxX, offset.width)), height: min(maxY, max(-maxY, offset.height)))
    }

    /// Converte uma caixa da Vision (0…1, origem embaixo à esquerda) para pontos do cartão.
    static func toCard(_ box: CGRect, displayed rect: CGRect) -> CGRect {
        CGRect(x: rect.minX + box.minX * rect.width,
               y: rect.minY + (1 - box.maxY) * rect.height,
               width: box.width * rect.width,
               height: box.height * rect.height)
    }
}
