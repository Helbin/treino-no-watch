import Foundation

/// Resumo de um dia para o servidor (campo `days` da sincronização): sono da noite que terminou nesse dia e os sinais
/// de recuperação. O servidor guarda cada parte só com o consentimento da categoria dela (sono: SLEEP; FC de repouso e
/// VFC: HEART_RATE). É dado, não tela: unidades fixas (minutos, bpm, ms, respirações/min, °C).
struct DayUpload: Encodable, Equatable {
    let date: String
    var sleepMin: Int? = nil
    var deepMin: Int? = nil
    var remMin: Int? = nil
    var awakeMin: Int? = nil
    var respiratoryRate: Double? = nil
    /// Temperatura do pulso no sono, em °C, menos o normal da pessoa (mediana das noites anteriores).
    var wristTempDelta: Double? = nil
    var restingHr: Int? = nil
    var hrvMs: Double? = nil

    var isEmpty: Bool {
        sleepMin == nil && respiratoryRate == nil && wristTempDelta == nil && restingHr == nil && hrvMs == nil
    }
}

/// Contas da prontidão que não dependem do HealthKit (testadas no Mac por `scripts/testar-app.sh`).
enum ReadinessMath {
    /// Noites anteriores usadas no normal da temperatura do pulso, e o mínimo para haver normal.
    static let temperatureBaseline = 28
    static let minimumTemperatureNights = 5

    /// Média por dia (início do dia de `date`) de leituras soltas.
    static func dailyAverages(_ samples: [(date: Date, value: Double)], calendar: Calendar = .current) -> [Date: Double] {
        var sums: [Date: (total: Double, count: Int)] = [:]
        for s in samples {
            let day = calendar.startOfDay(for: s.date)
            let current = sums[day] ?? (0, 0)
            sums[day] = (current.total + s.value, current.count + 1)
        }
        return sums.mapValues { $0.total / Double($0.count) }
    }

    /// Diferença de cada noite para a mediana das até 28 noites anteriores. Sem 5 noites antes, não há diferença.
    static func temperatureDeltas(_ temperatures: [Date: Double]) -> [Date: Double] {
        let days = temperatures.keys.sorted()
        var out: [Date: Double] = [:]
        for (i, day) in days.enumerated() {
            let previous = days[max(0, i - temperatureBaseline)..<i].compactMap { temperatures[$0] }.sorted()
            guard previous.count >= minimumTemperatureNights, let value = temperatures[day] else { continue }
            let middle = previous.count / 2
            let median = previous.count % 2 == 1 ? previous[middle] : (previous[middle - 1] + previous[middle]) / 2
            out[day] = value - median
        }
        return out
    }

    /// Junta tudo por dia, do mais antigo ao mais novo, a partir de `since`. Dias sem nada ficam de fora.
    static func days(nights: [SleepNight], restingHr: [Date: Double], hrv: [Date: Double], respiratory: [Date: Double],
                     wristTemperature: [Date: Double], since: Date, calendar: Calendar = .current) -> [DayUpload] {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let deltas = temperatureDeltas(wristTemperature)
        let nightByDay = Dictionary(nights.map { ($0.day, $0) }, uniquingKeysWith: { first, _ in first })
        let start = calendar.startOfDay(for: since)
        let allDays = Set(nightByDay.keys).union(restingHr.keys).union(hrv.keys).union(respiratory.keys).union(deltas.keys)
        func one(_ v: Double?, _ places: Double) -> Double? { v.map { ($0 * places).rounded() / places } }
        return allDays.filter { $0 >= start }.sorted().compactMap { day in
            let night = nightByDay[day]
            var d = DayUpload(date: formatter.string(from: day))
            if let night {
                d.sleepMin = Int((night.asleep / 60).rounded())
                d.awakeMin = Int((night.awake / 60).rounded())
                // Fases só existem com relógio (sono estimado pelo tempo na cama não tem).
                if !night.estimated, night.deep + night.rem > 0 {
                    d.deepMin = Int((night.deep / 60).rounded())
                    d.remMin = Int((night.rem / 60).rounded())
                }
            }
            d.respiratoryRate = one(respiratory[day], 10)
            d.wristTempDelta = one(deltas[day], 100)
            d.restingHr = restingHr[day].map { Int($0.rounded()) }
            d.hrvMs = one(hrv[day], 10)
            return d.isEmpty ? nil : d
        }
    }
}
