import CoreLocation
import HealthKit
import MapKit
import SwiftUI

/// Rota (GPS) de um treino feito, lida do app Saúde. Fica só no iPhone: não sobe para o servidor.
enum RouteLoader {
    /// Trecho da rota com uma cor conforme o ritmo (azul = mais lento, vermelho = mais rápido).
    struct Segment: Identifiable {
        let id: Int
        let coordinates: [CLLocationCoordinate2D]
        /// 0 = trecho mais lento, 1 = mais rápido.
        let relativeSpeed: Double

        var color: Color { Color(hue: 0.6 * (1 - relativeSpeed), saturation: 0.85, brightness: 0.95) }
    }

    static func load(_ workout: HKWorkout, store: HKHealthStore, maxAccuracy: Double = 50) async -> [CLLocation] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        guard let routes = try? await descriptor.result(for: store) else { return [] }
        var locations: [CLLocation] = []
        for route in routes {
            do {
                for try await location in HKWorkoutRouteQueryDescriptor(route).results(for: store) {
                    if location.horizontalAccuracy >= 0 && location.horizontalAccuracy <= maxAccuracy {
                        locations.append(location)
                    }
                }
            } catch {
                // Sem permissão para rotas ou rota ilegível: fica sem mapa.
            }
        }
        return locations
    }

    /// Tira o começo e o fim da rota (para não mostrar onde a pessoa mora ao compartilhar).
    static func trimmed(_ locations: [CLLocation], meters: Double) -> [CLLocation] {
        guard locations.count > 10, totalDistance(locations) > meters * 5 else { return locations }
        func cut(_ list: [CLLocation]) -> Int {
            var distance = 0.0
            for i in 1..<list.count {
                distance += list[i].distance(from: list[i - 1])
                if distance >= meters { return i }
            }
            return 0
        }
        let start = cut(locations)
        let end = locations.count - cut(locations.reversed())
        return end - start > 2 ? Array(locations[start..<end]) : locations
    }

    static func totalDistance(_ locations: [CLLocation]) -> Double {
        zip(locations, locations.dropFirst()).reduce(0) { $0 + $1.1.distance(from: $1.0) }
    }

    /// No máximo `limit` pontos, mantendo o primeiro e o último.
    static func simplified(_ locations: [CLLocation], limit: Int = 600) -> [CLLocation] {
        guard locations.count > limit, let last = locations.last else { return locations }
        let step = Double(locations.count - 1) / Double(limit - 1)
        var result = (0..<(limit - 1)).map { locations[Int(Double($0) * step)] }
        result.append(last)
        return result
    }

    /// Divide a rota em trechos coloridos pelo ritmo.
    static func paceSegments(_ locations: [CLLocation], count: Int = 60) -> [Segment] {
        guard locations.count > 3 else { return [] }
        let pieces = min(count, locations.count / 2)
        let size = Double(locations.count - 1) / Double(pieces)
        var raw: [(coordinates: [CLLocationCoordinate2D], speed: Double)] = []
        for i in 0..<pieces {
            let from = Int(Double(i) * size), to = min(locations.count - 1, Int(Double(i + 1) * size))
            guard to > from else { continue }
            let slice = Array(locations[from...to])
            let seconds = slice[slice.count - 1].timestamp.timeIntervalSince(slice[0].timestamp)
            let speed = seconds > 0 ? totalDistance(slice) / seconds : 0
            raw.append((slice.map(\.coordinate), speed))
        }
        // Normaliza entre os 10% mais lentos e os 10% mais rápidos, para um trecho parado não achatar o resto.
        let speeds = raw.map(\.speed).sorted()
        guard let slow = speeds[safe: speeds.count / 10], let fast = speeds[safe: speeds.count * 9 / 10] else { return [] }
        return raw.enumerated().map { index, piece in
            let relative = fast > slow ? min(1, max(0, (piece.speed - slow) / (fast - slow))) : 0.5
            return Segment(id: index, coordinates: piece.coordinates, relativeSpeed: relative)
        }
    }

    /// Área do mapa que enquadra a rota, com folga.
    static func mapRect(_ locations: [CLLocation]) -> MKMapRect {
        let coordinates = locations.map(\.coordinate)
        let rect = MKPolyline(coordinates: coordinates, count: coordinates.count).boundingMapRect
        let side = max(rect.width, rect.height, 400)
        return rect.insetBy(dx: -side * 0.15 - (side - rect.width) / 2, dy: -side * 0.15 - (side - rect.height) / 2)
    }

    /// Variação de altitude (m) em cada parcial: positiva subindo, negativa descendo.
    /// `splitMeters` e `totalMeters` vêm da análise; a rota é escalada para a mesma distância.
    static func elevationDeltas(_ locations: [CLLocation], splitMeters: Double, totalMeters: Double) -> [Double] {
        let usable = locations.filter { $0.verticalAccuracy >= 0 }
        guard usable.count > 10, totalMeters > 0 else { return [] }
        // Altitude suavizada (média de 9 pontos): o GPS treme alguns metros.
        let altitudes: [Double] = usable.indices.map { i in
            let window = usable[max(0, i - 4)...min(usable.count - 1, i + 4)]
            return window.reduce(0) { $0 + $1.altitude } / Double(window.count)
        }
        var cumulative = [0.0]
        for i in 1..<usable.count {
            cumulative.append(cumulative[i - 1] + usable[i].distance(from: usable[i - 1]))
        }
        guard let routeTotal = cumulative.last, routeTotal > 0 else { return [] }
        let scale = routeTotal / totalMeters

        func altitude(at meters: Double) -> Double {
            let target = meters * scale
            let index = cumulative.firstIndex { $0 >= target } ?? (cumulative.count - 1)
            return altitudes[index]
        }
        var deltas: [Double] = []
        var mark = 0.0
        while mark < totalMeters - 50 {
            let next = min(mark + splitMeters, totalMeters)
            deltas.append(altitude(at: next) - altitude(at: mark))
            mark = next
        }
        return deltas
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// Mapa da rota, colorido pelo ritmo.
struct RouteMapView: View {
    let locations: [CLLocation]

    var body: some View {
        let shown = RouteLoader.simplified(locations)
        Map(initialPosition: .rect(RouteLoader.mapRect(shown))) {
            ForEach(RouteLoader.paceSegments(shown)) { segment in
                MapPolyline(coordinates: segment.coordinates)
                    .stroke(segment.color, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            if let first = shown.first {
                Annotation("Início", coordinate: first.coordinate) { marker(.green) }
            }
            if let last = shown.last {
                Annotation("Fim", coordinate: last.coordinate) { marker(.red) }
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
    }

    private func marker(_ color: Color) -> some View {
        Circle()
            .fill(color)
            .frame(width: 12, height: 12)
            .overlay(Circle().stroke(.white, lineWidth: 2))
    }
}
