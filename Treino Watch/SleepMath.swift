import Foundation

/// Um trecho de sono como o app Saúde grava: dormindo, acordado no meio da noite ou só "na cama".
struct SleepInterval {
    enum Kind {
        case asleep, awake, inBed
    }

    enum Stage {
        case deep, rem
    }

    let start: Date
    let end: Date
    let kind: Kind
    /// Fase do sono (só com relógio): profundo ou REM. O resto do sono não tem fase aqui.
    var stage: Stage? = nil
}

/// Uma noite de sono, já somada. `day` é o dia em que a pessoa acordou.
struct SleepNight: Identifiable {
    let day: Date
    /// Tempo dormindo (segundos), sem contar duas vezes quando iPhone e relógio gravam a mesma noite.
    let asleep: TimeInterval
    /// Tempo acordado no meio da noite.
    let awake: TimeInterval
    let bedtime: Date
    let wake: Date
    /// Sem fases de sono (quem dorme sem relógio): estimado pelo tempo na cama menos o tempo acordado.
    let estimated: Bool
    /// Sono profundo e REM (segundos), quando o relógio registra as fases.
    var deep: TimeInterval = 0
    var rem: TimeInterval = 0

    var id: Date { day }
}

/// Contas do sono que não dependem do HealthKit (testadas no Mac por `scripts/testar-app.sh`).
enum SleepMath {
    /// Noites com menos que isso de registro são tratadas como relógio fora do pulso, não como noite em claro.
    static let minimumNight: TimeInterval = 3600
    static let baselineNights = 28
    static let minimumBaselineNights = 7

    /// Agrupa os trechos por noite (das 18h de um dia ao meio-dia do seguinte). Cochilos da tarde ficam de fora.
    static func nights(from intervals: [SleepInterval], calendar: Calendar = .current) -> [SleepNight] {
        var groups: [Date: [SleepInterval]] = [:]
        for interval in intervals where interval.end > interval.start {
            let middle = interval.start.addingTimeInterval(interval.end.timeIntervalSince(interval.start) / 2)
            let hour = calendar.component(.hour, from: middle)
            if hour >= 12 && hour < 18 { continue }
            // Tudo o que cai depois das 18h pertence à noite do dia seguinte.
            let day = calendar.startOfDay(for: middle.addingTimeInterval(6 * 3600))
            groups[day, default: []].append(interval)
        }
        return groups.compactMap { day, list -> SleepNight? in
            let asleep = union(list.filter { $0.kind == .asleep })
            let awake = union(list.filter { $0.kind == .awake })
            let inBed = union(list.filter { $0.kind == .inBed })
            let estimated = asleep.isEmpty
            let base = estimated ? inBed : asleep
            guard let first = base.first, let last = base.last else { return nil }
            // Quando uma fonte diz "dormindo" e outra diz "acordado" no mesmo trecho, vale o acordado.
            let total = estimated ? max(0, duration(inBed) - duration(awake)) : duration(asleep) - overlap(asleep, awake)
            guard total >= minimumNight else { return nil }
            return SleepNight(day: day, asleep: total, awake: duration(awake),
                              bedtime: first.start, wake: last.end, estimated: estimated,
                              deep: duration(union(list.filter { $0.stage == .deep })),
                              rem: duration(union(list.filter { $0.stage == .rem })))
        }
        .sorted { $0.day < $1.day }
    }

    /// Junta trechos que se sobrepõem (duas fontes gravando a mesma noite).
    static func union(_ intervals: [SleepInterval]) -> [(start: Date, end: Date)] {
        var merged: [(start: Date, end: Date)] = []
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            if let last = merged.last, interval.start <= last.end {
                merged[merged.count - 1].end = max(last.end, interval.end)
            } else {
                merged.append((interval.start, interval.end))
            }
        }
        return merged
    }

    /// Tempo em que dois conjuntos de trechos (já unidos) se sobrepõem.
    private static func overlap(_ a: [(start: Date, end: Date)], _ b: [(start: Date, end: Date)]) -> TimeInterval {
        var total: TimeInterval = 0
        for x in a {
            for y in b {
                let start = max(x.start, y.start), end = min(x.end, y.end)
                if end > start { total += end.timeIntervalSince(start) }
            }
        }
        return total
    }

    private static func duration(_ merged: [(start: Date, end: Date)]) -> TimeInterval {
        merged.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
    }

    /// O normal da pessoa: mediana do tempo dormido nas até 28 noites anteriores a `day`.
    /// Nil enquanto há menos de 7 noites registradas.
    static func baseline(_ nights: [SleepNight], before day: Date) -> TimeInterval? {
        let previous = nights.filter { $0.day < day }.suffix(baselineNights).map(\.asleep).sorted()
        guard previous.count >= minimumBaselineNights else { return nil }
        let middle = previous.count / 2
        return previous.count % 2 == 1 ? previous[middle] : (previous[middle - 1] + previous[middle]) / 2
    }

    /// "6h07"
    static func hoursMinutes(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        return "\(minutes / 60)h" + String(format: "%02d", minutes % 60)
    }
}
