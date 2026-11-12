import Foundation
import HealthKit
import Observation

/// Noites de sono lidas do app Saúde (só leitura). Nesta fase o sono fica só no iPhone: nada sobe para o servidor.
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
        let start = Calendar.current.date(byAdding: .day, value: -60, to: Date()) ?? Date()
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis),
                                         predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        guard let samples = try? await descriptor.result(for: store) else { return }
        let intervals = samples.compactMap { sample -> SleepInterval? in
            guard let value = HKCategoryValueSleepAnalysis(rawValue: sample.value) else { return nil }
            let kind: SleepInterval.Kind
            switch value {
            case .inBed: kind = .inBed
            case .awake: kind = .awake
            default: kind = .asleep
            }
            return SleepInterval(start: sample.startDate, end: sample.endDate, kind: kind)
        }
        nights = SleepMath.nights(from: intervals)
        lastLoad = Date()
    }
}
