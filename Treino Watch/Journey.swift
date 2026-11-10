import Foundation
import Observation
import SwiftUI

/// Indicadores lúdicos da nova interface: sequência de semanas, meta da semana, nível e conquistas.
/// Tudo é calculado no iPhone com o que já foi lido do app Saúde e do calendário.
enum Journey {
    enum DayState {
        case done, planned, rest
    }

    struct WeekGoal {
        /// Treinos planejados na semana (ou o que foi feito, quando não há plano).
        let planned: Int
        let done: Int
        let metersDone: Double
        let metersPlanned: Double
        /// Segunda a domingo.
        let days: [(date: Date, state: DayState)]

        var fraction: Double { planned > 0 ? min(1, Double(done) / Double(planned)) : 0 }
    }

    struct Level {
        let number: Int
        let yearMeters: Double
        /// 0 a 1 dentro do nível atual.
        let fraction: Double
        let metersToNext: Double
    }

    struct Achievement: Identifiable {
        let id: String
        let icon: String
        let title: String
        let unlocked: Bool
        let tint: Color
    }

    /// Cada nível são 100 km corridos no ano.
    static let metersPerLevel = 100_000.0

    /// Semanas seguidas com pelo menos um treino. A semana atual só conta depois do primeiro treino.
    static func streakWeeks(_ entries: [HealthStore.Entry]) -> Int {
        let calendar = Calendar.mondayFirst
        let weeks = Set(entries.filter { $0.activity != nil }.map { Week.start(of: $0.start) })
        guard var cursor = calendar.dateInterval(of: .weekOfYear, for: Date())?.start else { return 0 }
        if !weeks.contains(cursor) {
            guard let previous = calendar.date(byAdding: .weekOfYear, value: -1, to: cursor) else { return 0 }
            cursor = previous
        }
        var count = 0
        while weeks.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .weekOfYear, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }

    static func weekGoal(health: HealthStore, plan: [WorkoutSpec]) -> WeekGoal {
        let calendar = Calendar.current
        let start = Week.start(of: Date())
        let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
        let today = calendar.startOfDay(for: Date())
        let done = health.entries.filter { $0.activity != nil && $0.start >= start && $0.start < end }
        let planned = plan.filter { spec in
            guard let date = spec.fullDate else { return false }
            return date >= start && date < end
        }
        let plannedDone = planned.filter { health.match(for: $0) != nil }.count
        let metersDone = done.filter { $0.activity == .running }.reduce(0.0) { $0 + ($1.meters ?? 0) }
        let metersPlanned = planned.filter { $0.activity == .running }.reduce(0.0) { $0 + $1.totalMeters }
        let days: [(Date, DayState)] = Week.days(from: start).map { day in
            if done.contains(where: { calendar.isDate($0.start, inSameDayAs: day) }) { return (day, .done) }
            let hasPlan = planned.contains { $0.fullDate.map { calendar.isDate($0, inSameDayAs: day) } ?? false }
            return (day, hasPlan && day >= today ? .planned : .rest)
        }
        return WeekGoal(planned: planned.isEmpty ? max(done.count, 3) : max(planned.count, plannedDone),
                        done: planned.isEmpty ? done.count : max(plannedDone, min(done.count, planned.count)),
                        metersDone: metersDone,
                        metersPlanned: max(metersPlanned, 0),
                        days: days)
    }

    static func level(_ entries: [HealthStore.Entry]) -> Level {
        let calendar = Calendar.current
        let yearStart = calendar.date(from: calendar.dateComponents([.year], from: Date())) ?? Date()
        let meters = entries.filter { $0.activity == .running && $0.start >= yearStart }.reduce(0.0) { $0 + ($1.meters ?? 0) }
        let inLevel = meters.truncatingRemainder(dividingBy: metersPerLevel)
        return Level(number: Int(meters / metersPerLevel) + 1, yearMeters: meters,
                     fraction: inLevel / metersPerLevel, metersToNext: metersPerLevel - inLevel)
    }

    /// Conquistas já alcançadas e a próxima de cada tipo (ainda bloqueada).
    static func achievements(_ entries: [HealthStore.Entry]) -> [Achievement] {
        var list: [Achievement] = []
        let calendar = Calendar.current
        let runs = entries.filter { $0.activity == .running }

        let streak = streakWeeks(entries)
        if streak >= 2 {
            list.append(Achievement(id: "sequencia", icon: "flame.fill",
                                    title: String(localized: "\(streak) semanas seguidas"), unlocked: true, tint: Brand.orange))
        } else {
            list.append(Achievement(id: "sequencia", icon: "flame.fill",
                                    title: String(localized: "2 semanas seguidas"), unlocked: false, tint: Brand.orange))
        }

        let longest = runs.compactMap(\.meters).max() ?? 0
        let longMarks = [5_000.0, 10_000, 16_000, 21_097, 30_000, 42_195]
        if let reached = longMarks.last(where: { longest >= $0 }) {
            list.append(Achievement(id: "longa", icon: "mountain.2.fill",
                                    title: String(localized: "Corrida de \(Fmt.km(reached))"), unlocked: true, tint: Brand.teal))
        }
        if let next = longMarks.first(where: { longest < $0 }) {
            list.append(Achievement(id: "longa-proxima", icon: "mountain.2.fill",
                                    title: String(localized: "Corrida de \(Fmt.km(next))"), unlocked: false, tint: Brand.teal))
        }

        let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: Date())) ?? Date()
        let monthMeters = runs.filter { $0.start >= monthStart }.reduce(0.0) { $0 + ($1.meters ?? 0) }
        let monthMarks = [50_000.0, 100_000, 150_000, 200_000, 300_000]
        if let reached = monthMarks.last(where: { monthMeters >= $0 }) {
            list.append(Achievement(id: "mes", icon: "calendar",
                                    title: String(localized: "\(Fmt.km(reached)) no mês"), unlocked: true, tint: Brand.navy))
        }
        if let next = monthMarks.first(where: { monthMeters < $0 }) {
            list.append(Achievement(id: "mes-proxima", icon: "calendar",
                                    title: String(localized: "\(Fmt.km(next)) no mês (faltam \(Fmt.km(next - monthMeters)))"),
                                    unlocked: false, tint: Brand.navy))
        }

        let count = entries.filter { $0.activity != nil }.count
        let countMarks = [10, 25, 50, 100, 200]
        if let reached = countMarks.last(where: { count >= $0 }) {
            list.append(Achievement(id: "treinos", icon: "checkmark.seal.fill",
                                    title: String(localized: "\(reached) treinos no ano"), unlocked: true, tint: Brand.mintText))
        }
        return list
    }
}

/// Recordes pessoais (melhor tempo em 1 km, 5 km, 10 km e meia maratona, e a corrida mais longa).
/// Guardados no iPhone; são calculados uma vez por treino, lendo a linha do tempo do app Saúde.
@MainActor
@Observable
final class RecordsStore {
    struct Record: Codable, Identifiable {
        let meters: Double
        var seconds: Double
        var date: Date
        var workoutID: UUID
        /// Marca anterior, quando este recorde substituiu outro.
        var previousSeconds: Double?

        var id: Double { meters }

        /// Recorde batido nos últimos 7 dias, superando uma marca anterior.
        var isFresh: Bool { previousSeconds != nil && date > Date().addingTimeInterval(-7 * 86_400) }
    }

    private struct Saved: Codable {
        var records: [Record] = []
        var longest: Record?
        var processed: Set<UUID> = []
    }

    static let distances: [Double] = [1_000, 5_000, 10_000, 21_097.5]

    private(set) var records: [Record] = []
    private(set) var longest: Record?
    private(set) var isUpdating = false
    @ObservationIgnored private var processed: Set<UUID> = []

    private static var fileURL: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("recordes.json")
    }

    init() {
        guard let data = try? Data(contentsOf: Self.fileURL),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        records = saved.records
        longest = saved.longest
        processed = saved.processed
    }

    static func label(_ meters: Double) -> String {
        switch meters {
        case 1_000: return "1 km"
        case 5_000: return "5 km"
        case 10_000: return "10 km"
        default: return String(localized: "Meia maratona")
        }
    }

    /// Recordes que este treino estabeleceu.
    func records(setBy workoutID: UUID) -> [Record] {
        (records + [longest].compactMap { $0 }).filter { $0.workoutID == workoutID }
    }

    /// Processa as corridas ainda não vistas, da mais antiga para a mais nova.
    func update(health: HealthStore) async {
        guard !isUpdating else { return }
        let pending = health.entries
            .filter { $0.activity == .running && !processed.contains($0.id) }
            .sorted { $0.start < $1.start }
        guard !pending.isEmpty else { return }
        isUpdating = true
        defer { isUpdating = false }

        for (index, entry) in pending.enumerated() {
            if let meters = entry.meters, meters > (longest?.meters ?? 0) {
                longest = Record(meters: meters, seconds: entry.duration, date: entry.start, workoutID: entry.id,
                                 previousSeconds: nil)
            }
            if let timeline = await health.timeline(for: entry.id) {
                for distance in Self.distances {
                    guard let seconds = timeline.bestEffort(meters: distance) else { continue }
                    if let current = records.firstIndex(where: { $0.meters == distance }) {
                        if seconds < records[current].seconds - 0.5 {
                            records[current] = Record(meters: distance, seconds: seconds, date: entry.start,
                                                      workoutID: entry.id, previousSeconds: records[current].seconds)
                        }
                    } else {
                        records.append(Record(meters: distance, seconds: seconds, date: entry.start,
                                              workoutID: entry.id, previousSeconds: nil))
                    }
                }
            }
            processed.insert(entry.id)
            if index % 10 == 9 { save() }
        }
        records.sort { $0.meters < $1.meters }
        save()
    }

    private func save() {
        let saved = Saved(records: records, longest: longest, processed: processed)
        if let data = try? JSONEncoder().encode(saved) {
            try? data.write(to: Self.fileURL, options: .atomic)
        }
    }
}

extension WorkoutAnalysis {
    /// Menor tempo (em movimento) para cobrir `target` metros dentro deste treino.
    func bestEffort(meters target: Double) -> Double? {
        guard totalMeters >= target, points.count > 1 else { return nil }
        let meters = [0] + points.map(\.meters), seconds = [0] + points.map(\.seconds)
        var best = Double.infinity
        var start = 0
        for end in 1..<meters.count where meters[end] >= target {
            while start + 1 < end, meters[end] - meters[start + 1] >= target { start += 1 }
            // O início exato cai entre dois trechos de 10 s: interpola.
            let startMeters = meters[end] - target
            let span = meters[start + 1] - meters[start]
            let fraction = span > 0 ? min(1, max(0, (startMeters - meters[start]) / span)) : 0
            let startSeconds = seconds[start] + (seconds[start + 1] - seconds[start]) * fraction
            best = min(best, seconds[end] - startSeconds)
        }
        // Mais rápido que 2:30/km é falha de GPS, não recorde.
        guard best.isFinite, best / (target / 1000) >= 150 else { return nil }
        return best
    }
}
