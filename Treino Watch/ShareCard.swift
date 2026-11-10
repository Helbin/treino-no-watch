import CoreLocation
import MapKit
import SwiftUI

/// Cartão do treino para redes sociais: mapa (ou só o traçado, com fundo transparente) e os números.
struct ShareCardOptions: Equatable {
    enum Format: String, CaseIterable, Identifiable {
        case story, square
        var id: String { rawValue }
        /// Tamanho em pontos; a imagem sai com 3× (1080 × 1920 ou 1080 × 1080).
        var size: CGSize { self == .story ? CGSize(width: 360, height: 640) : CGSize(width: 360, height: 360) }
        var label: String { self == .story ? String(localized: "Stories") : String(localized: "Quadrado") }
    }

    enum Style: String, CaseIterable, Identifiable {
        case map, transparent
        var id: String { rawValue }
        var label: String { self == .map ? String(localized: "Mapa") : String(localized: "Transparente") }
    }

    var format: Format = .story
    var style: Style = .map
    /// Corta ~200 m do começo e do fim, para não mostrar onde a pessoa mora.
    var hideEnds = true
    /// Nome que assina o cartão: a assessoria (professor) ou, vazio, o próprio Treino no Watch.
    var brand: String? = nil
}

/// Números mostrados no cartão.
struct ShareCardStats {
    let title: String
    let date: String
    let distance: String?
    let duration: String
    let pace: String?
    /// Destaque de recorde pessoal, quando o treino bateu um.
    var record: String? = nil

    /// Marcas que a pessoa pode pôr no cartão: os professores (assessorias) aos quais está ligada.
    static func brands(_ account: AccountStore) -> [ShareBrand] {
        var list = (account.people?.professores ?? []).map {
            ShareBrand(name: $0.marca?.nome ?? $0.nome, logo: account.brandLogos[$0.id], colorHex: $0.marca?.cor)
        }
        // O professor também assina os próprios treinos com a marca dele.
        if let me = account.user, let mine = account.myBrand {
            list.insert(ShareBrand(name: mine.nome ?? me.nome, logo: account.brandLogos[me.id], colorHex: mine.cor), at: 0)
        }
        return list
    }
}

/// Marca que pode assinar o cartão: nome e, se o professor enviou, a logo.
struct ShareBrand: Hashable, Identifiable {
    let name: String
    let logo: Data?
    /// Cor da assessoria (#RRGGBB): pinta o traçado da rota no cartão.
    var colorHex: String? = nil
    var id: String { name }
}

/// Desenho do cartão. É renderizado fora da tela pelo `ImageRenderer`.
struct ShareCardView: View {
    let stats: ShareCardStats
    let options: ShareCardOptions
    /// Mapa já pronto (só no estilo com mapa).
    let background: UIImage?
    /// Traçado em pontos do cartão.
    let path: [CGPoint]
    /// Logo da assessoria, quando a marca escolhida tem uma.
    var logo: UIImage? = nil
    /// Cor do traçado: a da assessoria, quando há uma; senão, laranja.
    var accent: Color = .orange

    var body: some View {
        let size = options.format.size
        ZStack {
            if options.style == .map {
                if let background {
                    Image(uiImage: background).resizable()
                } else {
                    LinearGradient(colors: [Color(white: 0.16), Color(white: 0.06)], startPoint: .top, endPoint: .bottom)
                }
                LinearGradient(colors: [.black.opacity(0.55), .clear, .black.opacity(0.75)],
                               startPoint: .top, endPoint: .bottom)
            }
            if path.count > 1 {
                Path { p in
                    p.move(to: path[0])
                    for point in path.dropFirst() { p.addLine(to: point) }
                }
                .stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                .shadow(color: .black.opacity(0.5), radius: 3)
            }
            VStack(alignment: .leading, spacing: 0) {
                if let brand = options.brand {
                    HStack(spacing: 8) {
                        if let logo {
                            Image(uiImage: logo)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 34, height: 34)
                                .background(.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        Text(brand)
                            .font(.system(size: 13, weight: .heavy))
                            .textCase(.uppercase)
                            .lineLimit(2)
                    }
                    .padding(.bottom, 6)
                }
                Text(stats.title)
                    .font(.system(size: 22, weight: .bold))
                    .lineLimit(2)
                Text(stats.date)
                    .font(.system(size: 13, weight: .medium))
                    .opacity(0.85)
                Spacer()
                if let record = stats.record {
                    Label(record, systemImage: "trophy.fill")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(Brand.navy)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Brand.lime, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .shadow(color: .clear, radius: 0)
                        .padding(.bottom, 12)
                }
                HStack(alignment: .bottom, spacing: 18) {
                    if let distance = stats.distance { number(distance, String(localized: "Distância")) }
                    number(stats.duration, String(localized: "Tempo"))
                    if let pace = stats.pace { number(pace, String(localized: "Ritmo")) }
                }
                Text(options.brand == nil ? "Treino no Watch" : String(localized: "feito com Treino no Watch"))
                    .font(.system(size: 11, weight: .semibold))
                    .opacity(0.8)
                    .padding(.top, 12)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.6), radius: 4)
            .padding(22)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    private func number(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 24, weight: .heavy).monospacedDigit())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(label.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .opacity(0.85)
        }
    }
}

enum ShareCardRenderer {
    /// Gera o PNG do cartão (com transparência quando o estilo pede) e devolve a imagem e o arquivo.
    @MainActor
    static func render(stats: ShareCardStats, locations: [CLLocation], options: ShareCardOptions, logo: UIImage? = nil, accent: Color = .orange) async -> (image: UIImage, url: URL)? {
        let size = options.format.size
        let route = RouteLoader.simplified(options.hideEnds ? RouteLoader.trimmed(locations, meters: 200) : locations)
        // Área útil do traçado: o meio do cartão, longe do título e dos números.
        let area = CGRect(x: 30, y: size.height * 0.2, width: size.width - 60, height: size.height * 0.5)

        var background: UIImage?
        var path: [CGPoint] = []
        if options.style == .map, route.count > 1, let snapshot = await snapshot(route, size: size, area: area) {
            background = snapshot.image
            path = route.map { snapshot.point(for: $0.coordinate) }
        } else {
            path = projected(route, into: area)
        }

        let renderer = ImageRenderer(content: ShareCardView(stats: stats, options: options, background: background, path: path, logo: logo, accent: accent))
        renderer.scale = 3
        renderer.isOpaque = options.style == .map
        guard let image = renderer.uiImage, let data = image.pngData() else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("treino-\(options.format.rawValue)-\(options.style.rawValue).png")
        do {
            try data.write(to: url, options: .atomic)
            return (image, url)
        } catch {
            return nil
        }
    }

    private static func snapshot(_ route: [CLLocation], size: CGSize, area: CGRect) async -> MKMapSnapshotter.Snapshot? {
        let coordinates = route.map(\.coordinate)
        let bounds = MKPolyline(coordinates: coordinates, count: coordinates.count).boundingMapRect
        guard bounds.width > 0 || bounds.height > 0 else { return nil }
        // Amplia a área do mapa para o traçado cair dentro de `area` no cartão.
        let scale = max(bounds.width / area.width, bounds.height / area.height, 1)
        let rect = MKMapRect(x: bounds.midX - (area.midX) * scale,
                             y: bounds.midY - (area.midY) * scale,
                             width: size.width * scale,
                             height: size.height * scale)
        let options = MKMapSnapshotter.Options()
        options.mapRect = rect
        options.size = size
        options.scale = 3
        options.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        let configuration = MKStandardMapConfiguration(emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = configuration
        return try? await MKMapSnapshotter(options: options).start()
    }

    /// Sem mapa: projeta a rota direto no retângulo, mantendo a proporção.
    private static func projected(_ route: [CLLocation], into area: CGRect) -> [CGPoint] {
        let points = route.map { MKMapPoint($0.coordinate) }
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return [] }
        let width = max(maxX - minX, 1), height = max(maxY - minY, 1)
        let scale = min(area.width / width, area.height / height)
        let offsetX = area.midX - width * scale / 2, offsetY = area.midY - height * scale / 2
        return points.map { CGPoint(x: offsetX + ($0.x - minX) * scale, y: offsetY + ($0.y - minY) * scale) }
    }
}

/// Tela para escolher formato e estilo do cartão e compartilhar.
struct ShareCardSheet: View {
    let stats: ShareCardStats
    let locations: [CLLocation]
    /// Assessorias (professores) que podem assinar o cartão.
    var brands: [ShareBrand] = []

    @Environment(\.dismiss) private var dismiss
    @State private var options = ShareCardOptions()
    @State private var image: UIImage?
    @State private var url: URL?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Group {
                        if let image {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .background(options.style == .transparent ? Color(white: 0.35) : .clear)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                        } else {
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 320)
                }
                Section {
                    Picker("Formato", selection: $options.format) {
                        ForEach(ShareCardOptions.Format.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Estilo", selection: $options.style) {
                        ForEach(ShareCardOptions.Style.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if !brands.isEmpty {
                        Picker("Marca no cartão", selection: $options.brand) {
                            ForEach(brands) { Text($0.name).tag(String?.some($0.name)) }
                            Text(verbatim: "Treino no Watch").tag(String?.none)
                        }
                    }
                    if !locations.isEmpty {
                        Toggle("Esconder início e fim", isOn: $options.hideEnds)
                    }
                } footer: {
                    Text("Transparente: só o traçado e os números, para colar sobre uma foto. Esconder início e fim corta cerca de 200 m de cada ponta, para não mostrar de onde você saiu.")
                }
                if let url {
                    Section {
                        ShareLink(item: url) {
                            Label("Compartilhar imagem", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .navigationTitle("Compartilhar treino")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
        }
        .onAppear {
            if options.brand == nil { options.brand = brands.first?.name }
        }
        .task(id: options) {
            image = nil
            url = nil
            let brand = brands.first { $0.name == options.brand }
            let logo = brand?.logo.flatMap(UIImage.init(data:))
            if let result = await ShareCardRenderer.render(stats: stats, locations: locations, options: options, logo: logo,
                                                           accent: Color(hex: brand?.colorHex) ?? .orange) {
                image = result.image
                url = result.url
            }
        }
    }
}
