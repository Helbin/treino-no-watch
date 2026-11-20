import CoreLocation
import MapKit
import PhotosUI
import SwiftUI
import Vision

/// Cartão do treino para redes sociais: foto (da biblioteca ou da câmera), mapa do percurso, cor ou sem fundo,
/// com os números num lugar que não cobre o principal da foto nem o percurso (`ShareLayout`).
struct ShareCardOptions: Equatable {
    enum Format: String, CaseIterable, Identifiable {
        case story, portrait, square
        var id: String { rawValue }
        /// Tamanho em pontos; a imagem sai com 3× (1080 × 1920, 1080 × 1350 ou 1080 × 1080).
        var size: CGSize {
            switch self {
            case .story: return CGSize(width: 360, height: 640)
            case .portrait: return CGSize(width: 360, height: 450)
            case .square: return CGSize(width: 360, height: 360)
            }
        }
        var label: String {
            switch self {
            case .story: return String(localized: "Stories")
            case .portrait: return String(localized: "Retrato")
            case .square: return String(localized: "Quadrado")
            }
        }
    }

    enum Background: String, CaseIterable, Identifiable {
        case photo, map, plain, transparent
        var id: String { rawValue }
        var label: String {
            switch self {
            case .photo: return String(localized: "Foto")
            case .map: return String(localized: "Mapa")
            case .plain: return String(localized: "Cor")
            case .transparent: return String(localized: "Sem fundo")
            }
        }
    }

    enum MapLook: String, CaseIterable, Identifiable {
        case dark, light, satellite
        var id: String { rawValue }
        var label: String {
            switch self {
            case .dark: return String(localized: "Escuro")
            case .light: return String(localized: "Claro")
            case .satellite: return String(localized: "Satélite")
            }
        }
    }

    var format: Format = .story
    var background: Background = .photo
    var mapLook: MapLook = .dark
    /// Lugar dos números; `nil` = automático (o que menos cobre a foto).
    var layout: ShareLayout? = nil
    /// Desenha o percurso por cima da foto ou da cor (no mapa ele sempre aparece).
    var showRoute = true
    /// Corta ~200 m do começo e do fim, para não mostrar onde a pessoa mora.
    var hideEnds = true
    /// Nome que assina o cartão: a assessoria (professor) ou, vazio, o próprio SportOS Training.
    var brand: String? = nil
}

extension ShareLayout {
    var label: String {
        switch self {
        case .stripBottom: return String(localized: "Faixa embaixo")
        case .stripTop: return String(localized: "Faixa em cima")
        case .boxBottomLeading: return String(localized: "Canto inferior esquerdo")
        case .boxBottomTrailing: return String(localized: "Canto inferior direito")
        case .boxTopLeading: return String(localized: "Canto superior esquerdo")
        case .boxTopTrailing: return String(localized: "Canto superior direito")
        case .columnLeading: return String(localized: "Coluna à esquerda")
        case .columnTrailing: return String(localized: "Coluna à direita")
        }
    }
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
        var list = (account.people?.coaches ?? []).map {
            ShareBrand(name: $0.brand?.name ?? $0.name, logo: account.brandLogos[$0.id], colorHex: $0.brand?.color)
        }
        // O professor também assina os próprios treinos com a marca dele.
        if let me = account.user, let mine = account.myBrand {
            list.insert(ShareBrand(name: mine.name ?? me.name, logo: account.brandLogos[me.id], colorHex: mine.color), at: 0)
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

/// Foto escolhida para o fundo, já em pé e reduzida, com as áreas importantes que a Vision achou.
struct SharePhoto: Identifiable {
    let id = UUID()
    let image: UIImage
    /// Pessoas, rostos e objetos principais (0…1, origem embaixo à esquerda, como a Vision devolve).
    let important: [CGRect]

    /// Deixa a foto em pé (a Vision ignora a orientação do EXIF) e com no máximo 2400 px no lado maior.
    nonisolated static func prepare(_ original: UIImage) -> UIImage {
        let longest = max(original.size.width, original.size.height)
        let scale = min(1, 2400 / max(longest, 1))
        let size = CGSize(width: (original.size.width * scale).rounded(), height: (original.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            original.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// Rostos, corpos e objetos que chamam atenção. Rostos e pessoas contam em dobro (aparecem duas vezes).
    nonisolated static func importantAreas(_ image: UIImage) -> [CGRect] {
        guard let cgImage = image.cgImage else { return [] }
        let saliency = VNGenerateObjectnessBasedSaliencyImageRequest()
        let faces = VNDetectFaceRectanglesRequest()
        let people = VNDetectHumanRectanglesRequest()
        people.upperBodyOnly = false
        try? VNImageRequestHandler(cgImage: cgImage).perform([saliency, faces, people])
        var boxes: [CGRect] = []
        for observation in saliency.results ?? [] {
            boxes += (observation.salientObjects ?? []).map(\.boundingBox)
        }
        for face in faces.results ?? [] {
            // O rosto vale com uma folga (cabelo, boné).
            let box = face.boundingBox.insetBy(dx: -face.boundingBox.width * 0.3, dy: -face.boundingBox.height * 0.3)
            boxes += [box, box]
        }
        for person in people.results ?? [] { boxes += [person.boundingBox, person.boundingBox] }
        return boxes
    }

    static func load(_ original: UIImage) async -> SharePhoto {
        await Task.detached(priority: .userInitiated) {
            let image = prepare(original)
            return SharePhoto(image: image, important: importantAreas(image))
        }.value
    }
}

/// Desenho do cartão: a mesma view aparece na prévia (com gestos na foto) e é renderizada pelo `ImageRenderer`.
struct ShareCardView: View {
    let stats: ShareCardStats
    let options: ShareCardOptions
    /// Lugar dos números já resolvido (o automático vira um lugar de verdade antes de desenhar).
    let layout: ShareLayout
    /// Mapa já pronto, no mesmo tamanho do cartão (só no fundo de mapa).
    var map: UIImage? = nil
    var photo: UIImage? = nil
    var photoZoom: CGFloat = 1
    var photoOffset: CGSize = .zero
    /// Traçado em pontos do cartão.
    var path: [CGPoint] = []
    /// Logo da assessoria, quando a marca escolhida tem uma.
    var logo: UIImage? = nil
    /// Cor do traçado: a da assessoria, quando há uma; senão, o ciano da marca.
    var accent: Color = Brand.primary

    private var size: CGSize { options.format.size }
    private var hasBackground: Bool { options.background != .transparent }

    var body: some View {
        ZStack(alignment: .topLeading) {
            background
            if path.count > 1, options.background == .map || options.showRoute {
                Path { p in
                    p.move(to: path[0])
                    for point in path.dropFirst() { p.addLine(to: point) }
                }
                .stroke(accent, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                .shadow(color: .black.opacity(0.5), radius: 3)
            }
            let rect = layout.metricsRect(in: size)
            if hasBackground { scrim.frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY) }
            metrics
                .frame(width: rect.width, height: rect.height, alignment: layout.isTop ? .topLeading : .bottomLeading)
                .offset(x: rect.minX, y: rect.minY)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipped()
    }

    // MARK: Fundo

    @ViewBuilder
    private var background: some View {
        switch options.background {
        case .photo:
            if let photo {
                let rect = SharePhotoFrame.displayed(image: photo.size, card: size, zoom: photoZoom, offset: photoOffset)
                Image(uiImage: photo)
                    .resizable()
                    .frame(width: rect.width, height: rect.height)
                    .offset(x: rect.minX, y: rect.minY)
            } else {
                plain
            }
        case .map:
            if let map {
                Image(uiImage: map).resizable().frame(width: size.width, height: size.height)
            } else {
                plain
            }
        case .plain:
            plain
        case .transparent:
            Color.clear
        }
    }

    private var plain: some View {
        LinearGradient(colors: [accent.mix(with: Brand.ink, by: 0.75), Brand.ink, .black],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .frame(width: size.width, height: size.height)
    }

    /// Escurece só atrás dos números, para lerem bem sobre qualquer foto.
    @ViewBuilder
    private var scrim: some View {
        switch layout.shape {
        case .strip:
            LinearGradient(colors: [.black.opacity(0.7), .black.opacity(0.45), .clear],
                           startPoint: layout.isTop ? .top : .bottom, endPoint: layout.isTop ? .bottom : .top)
        case .column:
            LinearGradient(colors: [.black.opacity(0.7), .black.opacity(0.4), .clear],
                           startPoint: layout.isLeading ? .leading : .trailing, endPoint: layout.isLeading ? .trailing : .leading)
        case .box:
            RoundedRectangle(cornerRadius: Brand.corner, style: .continuous).fill(.black.opacity(0.5))
        }
    }

    // MARK: Números

    @ViewBuilder
    private var metrics: some View {
        Group {
            switch layout.shape {
            case .strip: strip
            case .box: box
            case .column: column
            }
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.6), radius: 3)
    }

    private var strip: some View {
        VStack(alignment: .leading, spacing: 4) {
            brandRow(logoSize: 26)
            Text(stats.title)
                .font(.system(size: 21, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            HStack(spacing: 8) {
                Text(stats.date).font(.system(size: 12, weight: .medium)).opacity(0.85)
                if let record = stats.record { recordBadge(record) }
            }
            HStack(alignment: .bottom, spacing: 18) {
                ForEach(numbers, id: \.label) { number($0.value, $0.label, size: 24) }
            }
            .padding(.top, 4)
            footer
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
    }

    private var box: some View {
        VStack(alignment: .leading, spacing: 3) {
            brandRow(logoSize: 20)
            Text(stats.title)
                .font(.system(size: 16, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(stats.date).font(.system(size: 11, weight: .medium)).opacity(0.85)
            VStack(alignment: .leading, spacing: 1) {
                ForEach(numbers, id: \.label) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(item.value)
                            .font(.system(size: 21, weight: .heavy).monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                        Text(item.label.uppercased())
                            .font(.system(size: 8, weight: .semibold))
                            .opacity(0.85)
                    }
                }
            }
            .padding(.top, 2)
            if let record = stats.record { recordBadge(record) }
            footer
        }
        .padding(14)
        .frame(maxHeight: .infinity, alignment: .topLeading)
    }

    private var column: some View {
        VStack(alignment: .leading, spacing: 4) {
            brandRow(logoSize: 26)
            Text(stats.title)
                .font(.system(size: 19, weight: .bold))
                .lineLimit(3)
                .minimumScaleFactor(0.7)
            Text(stats.date).font(.system(size: 12, weight: .medium)).opacity(0.85)
            Spacer(minLength: 12)
            if let record = stats.record { recordBadge(record).padding(.bottom, 6) }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(numbers, id: \.label) { number($0.value, $0.label, size: 25) }
            }
            footer
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 22)
    }

    private var numbers: [(value: String, label: String)] {
        var list: [(String, String)] = []
        if let distance = stats.distance { list.append((distance, String(localized: "Distância"))) }
        list.append((stats.duration, String(localized: "Tempo")))
        if let pace = stats.pace { list.append((pace, String(localized: "Ritmo"))) }
        return list
    }

    @ViewBuilder
    private func brandRow(logoSize: CGFloat) -> some View {
        if let brand = options.brand {
            HStack(spacing: 6) {
                if let logo {
                    Image(uiImage: logo)
                        .resizable()
                        .scaledToFit()
                        .frame(width: logoSize, height: logoSize)
                        .background(.white, in: RoundedRectangle(cornerRadius: logoSize / 4, style: .continuous))
                        .clipShape(RoundedRectangle(cornerRadius: logoSize / 4, style: .continuous))
                }
                Text(brand)
                    .font(.system(size: 11, weight: .heavy))
                    .textCase(.uppercase)
                    .lineLimit(1)
            }
            .padding(.bottom, 2)
        }
    }

    private func recordBadge(_ record: String) -> some View {
        Label(record, systemImage: "trophy.fill")
            .font(.system(size: 10, weight: .heavy))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(Brand.ink)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Brand.primary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .shadow(color: .clear, radius: 0)
    }

    private var footer: some View {
        Text(options.brand == nil ? "SportOS Training" : String(localized: "feito com SportOS Training"))
            .font(.system(size: 10, weight: .semibold))
            .opacity(0.8)
            .padding(.top, 4)
    }

    private func number(_ value: String, _ label: String, size: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: size, weight: .heavy).monospacedDigit())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text(label.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .opacity(0.85)
        }
    }
}

enum ShareCardRenderer {
    /// Mapa do percurso no tamanho do cartão, com o traçado enquadrado em `area` (o espaço livre dos números).
    static func map(_ route: [CLLocation], size: CGSize, area: CGRect, look: ShareCardOptions.MapLook) async -> (image: UIImage, path: [CGPoint])? {
        guard route.count > 1 else { return nil }
        let coordinates = route.map(\.coordinate)
        let bounds = MKPolyline(coordinates: coordinates, count: coordinates.count).boundingMapRect
        guard bounds.width > 0 || bounds.height > 0, area.width > 0, area.height > 0 else { return nil }
        // Amplia a área do mapa para o traçado cair dentro de `area` no cartão.
        let scale = max(bounds.width / area.width, bounds.height / area.height, 1)
        let rect = MKMapRect(x: bounds.midX - area.midX * scale,
                             y: bounds.midY - area.midY * scale,
                             width: size.width * scale,
                             height: size.height * scale)
        let options = MKMapSnapshotter.Options()
        options.mapRect = rect
        options.size = size
        options.scale = 3
        switch look {
        case .dark, .light:
            options.traitCollection = UITraitCollection(userInterfaceStyle: look == .dark ? .dark : .light)
            let configuration = MKStandardMapConfiguration(emphasisStyle: .muted)
            configuration.pointOfInterestFilter = .excludingAll
            options.preferredConfiguration = configuration
        case .satellite:
            options.preferredConfiguration = MKImageryMapConfiguration()
        }
        guard let snapshot = try? await MKMapSnapshotter(options: options).start() else { return nil }
        return (snapshot.image, route.map { snapshot.point(for: $0.coordinate) })
    }

    /// Sem mapa: projeta a rota direto no retângulo, mantendo a proporção.
    static func projected(_ route: [CLLocation], into area: CGRect) -> [CGPoint] {
        let points = route.map { MKMapPoint($0.coordinate) }
        guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
              let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return [] }
        let width = max(maxX - minX, 1), height = max(maxY - minY, 1)
        let scale = min(area.width / width, area.height / height)
        let offsetX = area.midX - width * scale / 2, offsetY = area.midY - height * scale / 2
        return points.map { CGPoint(x: offsetX + ($0.x - minX) * scale, y: offsetY + ($0.y - minY) * scale) }
    }

    /// Gera o arquivo: JPEG quando há fundo (foto pesa menos), PNG com transparência quando não há.
    static func file(_ card: ShareCardView, transparent: Bool) -> URL? {
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        renderer.isOpaque = !transparent
        guard let image = renderer.uiImage,
              let data = transparent ? image.pngData() : image.jpegData(compressionQuality: 0.9) else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("treino-\(card.options.format.rawValue).\(transparent ? "png" : "jpg")")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}

/// Tela para montar o cartão: fundo (foto, mapa, cor ou nenhum), lugar dos números, formato e marca.
struct ShareCardSheet: View {
    let stats: ShareCardStats
    /// Percurso do treino; pode chegar depois de a tela abrir (o app Saúde demora a entregar a rota).
    let locations: [CLLocation]
    /// Assessorias (professores) que podem assinar o cartão.
    var brands: [ShareBrand] = []

    @Environment(\.dismiss) private var dismiss
    @State private var options = ShareCardOptions()
    @State private var chosenBackground = false
    @State private var photo: SharePhoto?
    @State private var photoZoom: CGFloat = 1
    @State private var photoOffset: CGSize = .zero
    @State private var gestureStart: (zoom: CGFloat, offset: CGSize)?
    @State private var pickerItem: PhotosPickerItem?
    @State private var loadingPhoto = false
    @State private var usingCamera = false
    @State private var map: (image: UIImage, path: [CGPoint])?
    @State private var loadingMap = false
    @State private var shareFile: ShareFile?
    @State private var rendering = false

    private var size: CGSize { options.format.size }
    private var hasRoute: Bool { locations.count > 1 }
    private var brand: ShareBrand? { brands.first { $0.name == options.brand } }
    private var accent: Color { Color(hex: brand?.colorHex) ?? Brand.primary }
    private var route: [CLLocation] {
        RouteLoader.simplified(options.hideEnds ? RouteLoader.trimmed(locations, meters: 200) : locations)
    }

    /// Lugar dos números: o escolhido ou, no automático, o que menos cobre as áreas importantes da foto.
    private var layout: ShareLayout {
        if let chosen = options.layout { return chosen }
        guard options.background == .photo, let photo else { return .stripBottom }
        let rect = SharePhotoFrame.displayed(image: photo.image.size, card: size, zoom: photoZoom, offset: photoOffset)
        return ShareLayout.best(avoiding: photo.important.map { SharePhotoFrame.toCard($0, displayed: rect) }, size: size)
    }

    private var card: ShareCardView {
        let area = layout.routeArea(in: size)
        let showsMap = options.background == .map
        return ShareCardView(stats: stats, options: options, layout: layout,
                             map: showsMap ? map?.image : nil,
                             photo: photo?.image, photoZoom: photoZoom, photoOffset: photoOffset,
                             path: showsMap ? (map?.path ?? []) : (options.showRoute ? ShareCardRenderer.projected(route, into: area) : []),
                             logo: brand?.logo.flatMap(UIImage.init(data:)), accent: accent)
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    preview
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                } footer: {
                    previewHint
                }
                backgroundSection
                layoutSection
                Section {
                    Picker("Formato", selection: $options.format) {
                        ForEach(ShareCardOptions.Format.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if hasRoute, options.background != .map {
                        Toggle("Mostrar o percurso", isOn: $options.showRoute)
                    }
                    if hasRoute {
                        Toggle("Esconder início e fim", isOn: $options.hideEnds)
                    }
                    if !brands.isEmpty {
                        Picker("Marca no cartão", selection: $options.brand) {
                            ForEach(brands) { Text($0.name).tag(String?.some($0.name)) }
                            Text(verbatim: "SportOS Training").tag(String?.none)
                        }
                    }
                } footer: {
                    if hasRoute {
                        Text("Esconder início e fim corta cerca de 200 m de cada ponta, para não mostrar de onde você saiu.")
                    }
                }
            }
            // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
            .listRowBackground(Brand.surface)
            .tint(Color.accentColor)
            }
            .scrollContentBackground(.hidden)
            .background(Brand.background)
            .safeAreaInset(edge: .bottom) { shareButton }
            .navigationTitle("Compartilhar treino")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar") { dismiss() }
                }
            }
        }
        .onAppear {
            if options.brand == nil { options.brand = brands.first?.name }
            // Sem percurso (esteira, musculação) e sem foto, o cartão mostra a cor: o seletor diz isso, e não "Foto".
            if hasRoute { options.background = .map } else if photo == nil { options.background = .plain }
        }
        // O percurso costuma chegar depois de a tela abrir: sem isso o cartão ficava preto, só com os números.
        .onChange(of: locations.count) { _, count in
            if count > 1, !chosenBackground, photo == nil { options.background = .map }
        }
        .task(id: MapKey(count: locations.count, format: options.format, layout: layout, look: options.mapLook,
                         hideEnds: options.hideEnds, active: options.background == .map)) {
            guard options.background == .map, hasRoute else { return }
            loadingMap = true
            map = await ShareCardRenderer.map(route, size: size, area: layout.routeArea(in: size), look: options.mapLook)
            loadingMap = false
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task { await loadPicked(item) }
        }
        .fullScreenCover(isPresented: $usingCamera) {
            CameraPicker { image in
                usingCamera = false
                if let image { Task { await usePhoto(image) } }
            }
            .ignoresSafeArea()
        }
        .sheet(item: $shareFile) { file in
            ActivitySheet(items: [file.url])
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: Prévia

    private var preview: some View {
        let scale = min(300 / size.width, 400 / size.height)
        return card
            .scaleEffect(scale, anchor: .topLeading)
            .frame(width: size.width * scale, height: size.height * scale, alignment: .topLeading)
            .background {
                if options.background == .transparent { Checkerboard() }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                if loadingPhoto || (options.background == .map && loadingMap && map == nil) {
                    ProgressView().tint(.white)
                }
            }
            .gesture(photoGesture(scale: scale), isEnabled: options.background == .photo && photo != nil)
            .animation(.snappy, value: layout)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Prévia do cartão")
            .accessibilityValue(layout.label)
    }

    @ViewBuilder
    private var previewHint: some View {
        if options.background == .photo, photo != nil {
            Text("Arraste a foto para enquadrar e aperte com dois dedos para aproximar.")
        } else if options.background == .map, !hasRoute {
            Text("Este treino não tem percurso de GPS (esteira ou sem permissão de rotas no app Saúde).")
        }
    }

    /// Arrastar move a foto; aproximar com dois dedos dá zoom. Sempre preenchendo o cartão.
    private func photoGesture(scale: CGFloat) -> some Gesture {
        let drag = DragGesture(minimumDistance: 4)
            .onChanged { value in
                let start = gestureStart ?? (photoZoom, photoOffset)
                gestureStart = start
                move(to: CGSize(width: start.offset.width + value.translation.width / scale,
                                height: start.offset.height + value.translation.height / scale))
            }
            .onEnded { _ in gestureStart = nil }
        let pinch = MagnifyGesture()
            .onChanged { value in
                let start = gestureStart ?? (photoZoom, photoOffset)
                gestureStart = start
                photoZoom = min(4, max(1, start.zoom * value.magnification))
                move(to: photoOffset)
            }
            .onEnded { _ in gestureStart = nil }
        return SimultaneousGesture(drag, pinch)
    }

    private func move(to offset: CGSize) {
        guard let photo else { return }
        photoOffset = SharePhotoFrame.clamped(offset, image: photo.image.size, card: size, zoom: photoZoom)
    }

    // MARK: Fundo

    private var backgroundSection: some View {
        Section {
            Picker("Fundo", selection: Binding(get: { options.background }, set: {
                options.background = $0
                chosenBackground = true
            })) {
                ForEach(ShareCardOptions.Background.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            switch options.background {
            case .photo:
                HStack(spacing: 10) {
                    PhotosPicker(selection: $pickerItem, matching: .images, preferredItemEncoding: .current) {
                        Label(photo == nil ? "Escolher foto" : "Trocar foto", systemImage: "photo.on.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button {
                            usingCamera = true
                        } label: {
                            Label("Tirar foto", systemImage: "camera")
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
                .buttonStyle(.bordered)
            case .map:
                if hasRoute {
                    Picker("Mapa", selection: $options.mapLook) {
                        ForEach(ShareCardOptions.MapLook.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            case .plain, .transparent:
                EmptyView()
            }
        } header: {
            Text("Fundo")
        } footer: {
            switch options.background {
            case .photo: Text("A foto fica só no seu iPhone: ela não vai para o servidor do app.")
            case .transparent: Text("Só os números e o percurso, para colar por cima de uma foto no Instagram.")
            default: EmptyView()
            }
        }
    }

    // MARK: Lugar dos números

    private var layoutSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    layoutTile(nil)
                    ForEach(ShareLayout.allCases) { layoutTile($0) }
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text("Lugar dos números")
        } footer: {
            if options.layout == nil {
                Text(options.background == .photo && photo != nil
                     ? "Automático: o iPhone procura pessoas, rostos e objetos principais da foto e põe os números onde cobrem menos. O percurso vai para o espaço livre."
                     : "O percurso é enquadrado no espaço que os números deixam livre.")
            } else {
                Text(layout.label)
            }
        }
    }

    private func layoutTile(_ value: ShareLayout?) -> some View {
        let selected = options.layout == value
        let shown = value ?? layout
        let tile = CGSize(width: 40, height: 40 * size.height / size.width)
        let k = tile.width / size.width
        let metrics = shown.metricsRect(in: size)
        let area = shown.routeArea(in: size)
        return Button {
            options.layout = value
        } label: {
            VStack(spacing: 4) {
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Brand.fill)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.primary.opacity(0.55))
                        .frame(width: metrics.width * k, height: metrics.height * k)
                        .offset(x: metrics.minX * k, y: metrics.minY * k)
                    // Um rabisco no espaço do percurso.
                    Path { p in
                        p.move(to: CGPoint(x: area.minX * k + 3, y: area.maxY * k - 3))
                        p.addCurve(to: CGPoint(x: area.maxX * k - 3, y: area.minY * k + 3),
                                   control1: CGPoint(x: area.midX * k, y: area.maxY * k),
                                   control2: CGPoint(x: area.midX * k, y: area.minY * k))
                    }
                    .stroke(accent, lineWidth: 1.5)
                }
                .frame(width: tile.width, height: tile.height)
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(selected ? Color.accentColor : .clear, lineWidth: 2.5)
                }
                Text(value == nil ? String(localized: "Auto") : " ")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(value?.label ?? String(localized: "Automático"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Compartilhar

    private var shareButton: some View {
        Button {
            Task { await share() }
        } label: {
            HStack(spacing: 8) {
                if rendering { ProgressView().tint(Brand.ink) } else { Image(systemName: "square.and.arrow.up") }
                Text("Compartilhar imagem")
            }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(rendering || (options.background == .map && hasRoute && map == nil))
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func share() async {
        rendering = true
        defer { rendering = false }
        // Deixa o botão mostrar que está trabalhando antes de renderizar (leva um instante com foto).
        try? await Task.sleep(for: .milliseconds(50))
        if let url = ShareCardRenderer.file(card, transparent: options.background == .transparent) {
            shareFile = ShareFile(url: url)
        }
    }

    // MARK: Foto

    private func loadPicked(_ item: PhotosPickerItem) async {
        loadingPhoto = true
        defer { loadingPhoto = false }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
        await usePhoto(image)
    }

    private func usePhoto(_ image: UIImage) async {
        loadingPhoto = true
        let prepared = await SharePhoto.load(image)
        photo = prepared
        photoZoom = 1
        photoOffset = .zero
        options.background = .photo
        chosenBackground = true
        loadingPhoto = false
    }
}

private struct MapKey: Equatable {
    let count: Int
    let format: ShareCardOptions.Format
    let layout: ShareLayout
    let look: ShareCardOptions.MapLook
    let hideEnds: Bool
    let active: Bool
}

private struct ShareFile: Identifiable {
    let id = UUID()
    let url: URL
}

/// Xadrez cinza atrás da prévia sem fundo, como nos editores de imagem.
private struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            let side: CGFloat = 10
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.55)))
            for row in 0...Int(size.height / side) {
                for column in 0...Int(size.width / side) where (row + column).isMultiple(of: 2) {
                    context.fill(Path(CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side)),
                                 with: .color(Color(white: 0.4)))
                }
            }
        }
    }
}

/// Folha de compartilhar do iOS (Instagram, WhatsApp, Salvar imagem…).
private struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Câmera do iPhone para tirar a foto do cartão na hora.
struct CameraPicker: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void
        init(onFinish: @escaping (UIImage?) -> Void) { self.onFinish = onFinish }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onFinish(nil) }
    }
}
