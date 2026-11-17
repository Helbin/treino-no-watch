import Foundation
import HealthKit

/// Análise de um treino feito: linha do tempo (trechos de 10 s), parciais por km,
/// zonas de frequência cardíaca e comparação do planejado com o feito, etapa por etapa.
/// Tudo é calculado no iPhone a partir do app Saúde; nada disso sobe para o servidor.
struct WorkoutAnalysis {
    /// Um trecho de 10 s. `seconds` é tempo em movimento (pausas não contam) até o fim do trecho.
    struct Point: Identifiable {
        let id: Int
        let date: Date
        let seconds: Double
        let meters: Double
        let heartRate: Double?
        /// Ritmo suavizado (30 s), em segundos por km.
        let pace: Double?
    }

    struct Split: Identifiable {
        let id: Int
        let meters: Double
        let seconds: Double
        let heartRate: Double?
        /// Parcial incompleta (o resto no fim do treino).
        var isPartial = false
        var pace: Double { seconds / (meters / 1000) }
    }

    struct Zone: Identifiable {
        let id: Int
        let lower: Int
        let upper: Int?
        let seconds: Double
    }

    enum Verdict {
        case onTarget
        case tooFast(Double)
        case tooSlow(Double)
        case noTarget
    }

    /// De onde vieram os limites de cada etapa.
    enum StepSource {
        /// O relógio gravou o início e o fim de cada etapa.
        case watch
        /// Calculado percorrendo as metas (distância ou tempo) na ordem do plano.
        case estimated
    }

    struct StepResult: Identifiable {
        let id: Int
        let step: StepSpec
        let meters: Double
        let seconds: Double
        let heartRate: Double?

        var pace: Double? { meters > 20 ? seconds / (meters / 1000) : nil }

        var verdict: Verdict {
            guard let pace, let range = step.pace,
                  range.fastSecondsPerKm != nil || range.slowSecondsPerKm != nil else { return .noTarget }
            if let fast = range.fastSecondsPerKm, pace < fast - 2 { return .tooFast(fast - pace) }
            if let slow = range.slowSecondsPerKm, pace > slow + 2 { return .tooSlow(pace - slow) }
            return .onTarget
        }
    }

    static let bucket: TimeInterval = 10

    var points: [Point] = []
    var splits: [Split] = []
    var zones: [Zone] = []
    /// FC máxima usada para calcular as zonas.
    var maxHeartRate: Double = 190
    /// Tamanho das parciais em metros (1 km ou 1 milha), conforme a unidade em uso na leitura.
    var splitMeters: Double = 1000
    /// Divisões que o relógio gravou (atividades, segmentos, voltas), em tempo de movimento.
    private var recordedIntervals: [[ClosedRange<Double>]] = []

    var totalMeters: Double { points.last?.meters ?? 0 }
    var totalSeconds: Double { points.last?.seconds ?? 0 }
    var hasHeartRate: Bool { points.contains { $0.heartRate != nil } }
    var isEmpty: Bool { points.isEmpty }

    // MARK: - Leitura do app Saúde

    static func load(_ workout: HKWorkout, store: HKHealthStore, maxHeartRate: Double) async -> WorkoutAnalysis {
        var analysis = WorkoutAnalysis()
        analysis.maxHeartRate = maxHeartRate

        let bpm = HKUnit.count().unitDivided(by: .minute())
        // Distância só do aparelho que gravou o treino: com relógio e iPhone gravando juntos, o app Saúde entrega a do
        // relógio para o horário inteiro, e as parciais do treino do iPhone saíam iguais às do relógio (17/11).
        var distance = await series(.distanceWalkingRunning, options: .cumulativeSum, unit: .meter(), workout, store,
                                    sameSource: true)
        if distance.isEmpty {
            distance = await series(.distanceWalkingRunning, options: .cumulativeSum, unit: .meter(), workout, store)
        }
        let heart = await series(.heartRate, options: .discreteAverage, unit: bpm, workout, store)
        guard !distance.isEmpty || !heart.isEmpty else { return analysis }

        let pauses = pauseIntervals(of: workout)
        var points: [Point] = []
        var meters = 0.0, seconds = 0.0
        var start = workout.startDate
        var index = 0
        while start < workout.endDate {
            let end = min(start.addingTimeInterval(bucket), workout.endDate)
            let middle = start.addingTimeInterval(end.timeIntervalSince(start) / 2)
            if !pauses.contains(where: { $0.contains(middle) }) {
                meters += distance[start] ?? 0
                seconds += end.timeIntervalSince(start)
                points.append(Point(id: index, date: end, seconds: seconds, meters: meters,
                                    heartRate: heart[start], pace: smoothedPace(points, meters: meters, seconds: seconds)))
                index += 1
            }
            start = end
        }
        analysis.points = points
        analysis.splitMeters = UnitSystem.metersPerUnit
        analysis.splits = splits(from: points, every: analysis.splitMeters)
        analysis.zones = zones(from: points, maxHeartRate: maxHeartRate)

        var candidates: [[DateInterval]] = []
        candidates.append(workout.workoutActivities.map {
            DateInterval(start: $0.startDate, end: max($0.endDate ?? workout.endDate, $0.startDate))
        })
        let events = workout.workoutEvents ?? []
        candidates.append(events.filter { $0.type == .segment }.map(\.dateInterval))
        candidates.append(events.filter { $0.type == .lap }.map(\.dateInterval))
        analysis.recordedIntervals = candidates
            .filter { $0.count > 1 }
            .map { list in
                list.sorted { $0.start < $1.start }.map { interval in
                    let a = analysis.seconds(at: interval.start), b = analysis.seconds(at: interval.end)
                    return a...max(a, b)
                }
            }
        return analysis
    }

    /// Valor por trecho de 10 s (soma ou média), com a chave no início do trecho.
    private static func series(_ id: HKQuantityTypeIdentifier, options: HKStatisticsOptions, unit: HKUnit,
                               _ workout: HKWorkout, _ store: HKHealthStore, sameSource: Bool = false) async -> [Date: Double] {
        var period = HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate)
        if sameSource {
            period = NSCompoundPredicate(andPredicateWithSubpredicates: [
                period, HKQuery.predicateForObjects(from: [workout.sourceRevision.source]),
            ])
        }
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: period),
            options: options,
            anchorDate: workout.startDate,
            intervalComponents: DateComponents(second: Int(bucket))
        )
        guard let collection = try? await descriptor.result(for: store) else { return [:] }
        var values: [Date: Double] = [:]
        for stats in collection.statistics() {
            let quantity = options.contains(.cumulativeSum) ? stats.sumQuantity() : stats.averageQuantity()
            if let quantity { values[stats.startDate] = quantity.doubleValue(for: unit) }
        }
        return values
    }

    private static func pauseIntervals(of workout: HKWorkout) -> [DateInterval] {
        var result: [DateInterval] = []
        var pausedAt: Date?
        for event in (workout.workoutEvents ?? []).sorted(by: { $0.dateInterval.start < $1.dateInterval.start }) {
            switch event.type {
            case .pause, .motionPaused:
                if pausedAt == nil { pausedAt = event.dateInterval.start }
            case .resume, .motionResumed:
                if let from = pausedAt, event.dateInterval.start > from {
                    result.append(DateInterval(start: from, end: event.dateInterval.start))
                }
                pausedAt = nil
            default:
                break
            }
        }
        if let from = pausedAt, workout.endDate > from {
            result.append(DateInterval(start: from, end: workout.endDate))
        }
        return result
    }

    /// Ritmo dos últimos 30 s; fica vazio quando a pessoa está parada ou quase.
    private static func smoothedPace(_ previous: [Point], meters: Double, seconds: Double) -> Double? {
        let back = previous.count >= 3 ? previous[previous.count - 3] : nil
        let deltaMeters = meters - (back?.meters ?? 0)
        let deltaSeconds = seconds - (back?.seconds ?? 0)
        guard deltaSeconds > 0, deltaMeters > 0 else { return nil }
        let pace = deltaSeconds / (deltaMeters / 1000)
        return pace <= 900 ? pace : nil
    }

    /// Parciais completas por km, em segundos (formato fixo para o servidor, qualquer que seja a unidade na tela).
    func kmSplitSeconds() -> [Int] {
        Self.splits(from: points, every: 1000).filter { !$0.isPartial }.map { Int($0.seconds.rounded()) }
    }

    private static func splits(from points: [Point], every length: Double) -> [Split] {
        var result: [Split] = []
        var startSeconds = 0.0
        var heartRates: [Double] = []
        var previous: (meters: Double, seconds: Double) = (0, 0)
        var nextMark = length
        for p in points {
            while p.meters >= nextMark {
                let span = p.meters - previous.meters
                let fraction = span > 0 ? (nextMark - previous.meters) / span : 1
                let crossing = previous.seconds + (p.seconds - previous.seconds) * fraction
                if let hr = p.heartRate, heartRates.isEmpty { heartRates.append(hr) }
                result.append(Split(id: result.count + 1, meters: length, seconds: crossing - startSeconds,
                                    heartRate: average(heartRates)))
                startSeconds = crossing
                heartRates = []
                nextMark += length
            }
            if let hr = p.heartRate { heartRates.append(hr) }
            previous = (p.meters, p.seconds)
        }
        let rest = previous.meters - (nextMark - length)
        if rest > 50 {
            result.append(Split(id: result.count + 1, meters: rest, seconds: previous.seconds - startSeconds,
                                heartRate: average(heartRates), isPartial: true))
        }
        return result
    }

    private static func zones(from points: [Point], maxHeartRate: Double) -> [Zone] {
        let limits = [0.0, 0.6, 0.7, 0.8, 0.9].map { Int(($0 * maxHeartRate).rounded()) }
        var seconds = [Double](repeating: 0, count: 5)
        var last = 0.0
        for p in points {
            let length = p.seconds - last
            last = p.seconds
            guard let hr = p.heartRate else { continue }
            let zone = limits.lastIndex(where: { Int(hr.rounded()) >= $0 }) ?? 0
            seconds[zone] += length
        }
        guard seconds.contains(where: { $0 > 0 }) else { return [] }
        return (0..<5).map { i in
            Zone(id: i + 1, lower: limits[i], upper: i < 4 ? limits[i + 1] - 1 : nil, seconds: seconds[i])
        }
    }

    private static func average(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    // MARK: - Consultas na linha do tempo

    /// Tempo em movimento até um instante do relógio.
    private func seconds(at date: Date) -> Double {
        guard let first = points.first else { return 0 }
        if date <= first.date { return max(0, first.seconds - first.date.timeIntervalSince(date)) }
        for p in points where p.date >= date {
            return max(0, p.seconds - p.date.timeIntervalSince(date))
        }
        return totalSeconds
    }

    private func meters(atSeconds target: Double) -> Double {
        var previous: (meters: Double, seconds: Double) = (0, 0)
        for p in points {
            if p.seconds >= target {
                let span = p.seconds - previous.seconds
                let fraction = span > 0 ? (target - previous.seconds) / span : 1
                return previous.meters + (p.meters - previous.meters) * fraction
            }
            previous = (p.meters, p.seconds)
        }
        return totalMeters
    }

    private func seconds(atMeters target: Double) -> Double {
        var previous: (meters: Double, seconds: Double) = (0, 0)
        for p in points {
            if p.meters >= target {
                let span = p.meters - previous.meters
                let fraction = span > 0 ? (target - previous.meters) / span : 1
                return previous.seconds + (p.seconds - previous.seconds) * fraction
            }
            previous = (p.meters, p.seconds)
        }
        return totalSeconds
    }

    private func heartRate(from start: Double, to end: Double) -> Double? {
        Self.average(points.filter { $0.seconds > start && $0.seconds <= end + Self.bucket }.compactMap(\.heartRate))
    }

    // MARK: - Planejado × feito

    /// Compara cada etapa do plano (como foi para o relógio) com o trecho correspondente do treino.
    func stepResults(for spec: WorkoutSpec) -> (results: [StepResult], source: StepSource)? {
        let steps = WorkoutBuilder.flatSteps(for: spec)
        guard !steps.isEmpty, totalMeters > 0 else { return nil }

        func result(_ index: Int, _ step: StepSpec, _ start: Double, _ end: Double) -> StepResult {
            StepResult(id: index, step: step,
                       meters: meters(atSeconds: end) - meters(atSeconds: start),
                       seconds: end - start,
                       heartRate: heartRate(from: start, to: end))
        }

        if let recorded = recordedIntervals.first(where: { $0.count == steps.count }) {
            let results = zip(steps, recorded).enumerated().map { index, pair in
                result(index, pair.0, pair.1.lowerBound, pair.1.upperBound)
            }
            return (results, .watch)
        }

        var results: [StepResult] = []
        var cursor = 0.0
        for (index, step) in steps.enumerated() {
            let end: Double
            switch step.goal {
            case .distance(let goal):
                let target = meters(atSeconds: cursor) + goal
                // Tolera faltar um pouco na última etapa; além disso, o treino acabou antes.
                guard target <= totalMeters + max(50, goal * 0.1) else { return finish(results) }
                end = seconds(atMeters: min(target, totalMeters))
            case .time(let goal):
                guard cursor + goal <= totalSeconds + max(10, goal * 0.1) else { return finish(results) }
                end = min(cursor + goal, totalSeconds)
            case .open:
                // Etapa livre: só dá para saber onde acabou se for a última.
                guard index == steps.count - 1 else { return finish(results) }
                end = totalSeconds
            }
            guard end > cursor else { return finish(results) }
            results.append(result(index, step, cursor, end))
            cursor = end
        }
        return finish(results)
    }

    private func finish(_ results: [StepResult]) -> (results: [StepResult], source: StepSource)? {
        results.isEmpty ? nil : (results, .estimated)
    }
}
