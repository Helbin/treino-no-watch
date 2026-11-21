import Foundation
import HealthKit
import Observation

/// Noites de sono lidas do app Saúde (só leitura). O resumo por dia sobe para o servidor em `HealthStore.readinessDays`,
/// só com o consentimento de sono.
@MainActor
@Observable
final class SleepStore {
    private(set) var nights: [SleepNight] = []
    private(set) var lastLoad: Date?

    @ObservationIgnored private let store = HKHealthStore()

    /// A noite que terminou hoje, quando há registro.
    var lastNight: SleepNight? {
        let today = Calendar.current.startOfDay(for: Date())
        return nights.last { $0.day == today }
    }

    /// O normal da pessoa (mediana das noites anteriores a hoje).
    var baseline: TimeInterval? {
        SleepMath.baseline(nights, before: Calendar.current.startOfDay(for: Date()))
    }

    /// Quantas noites faltam para o app conhecer o normal da pessoa.
    var nightsUntilBaseline: Int {
        let today = Calendar.current.startOfDay(for: Date())
        return max(0, SleepMath.minimumBaselineNights - nights.filter { $0.day < today }.count)
    }

    /// Lê as noites dos últimos 60 dias. A permissão é pedida junto das outras, em `HealthStore.load`.
    func load() async {
        guard HKHealthStore.isHealthDataAvailable(),
              UserDefaults.standard.bool(forKey: HealthStore.allowedKey) else { return }
        guard let read = await Self.nights(days: 60, store: store) else { return }
        nights = read
        lastLoad = Date()
    }

    /// Noites dos últimos `days` dias, com as fases quando o relógio registra. Nil se o app Saúde não respondeu.
    static func nights(days: Int, store: HKHealthStore) async -> [SleepNight]? {
        let start = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis),
                                         predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        guard let samples = try? await descriptor.result(for: store) else { return nil }
        let intervals = samples.compactMap { sample -> SleepInterval? in
            guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { return nil }
            switch value {
            case .inBed: return SleepInterval(start: sample.startDate, end: sample.endDate, kind: .inBed)
            case .awake: return SleepInterval(start: sample.startDate, end: sample.endDate, kind: .awake)
            case .asleepDeep: return SleepInterval(start: sample.startDate, end: sample.endDate, kind: .asleep, stage: .deep)
            case .asleepREM: return SleepInterval(start: sample.startDate, end: sample.endDate, kind: .asleep, stage: .rem)
            default: return SleepInterval(start: sample.startDate, end: sample.endDate, kind: .asleep)
            }
        }
        return SleepMath.nights(from: intervals)
    }
}
