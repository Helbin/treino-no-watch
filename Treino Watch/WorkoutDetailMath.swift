import Foundation

// Detalhe de um treino feito: cada etapa comparada com o planejado (ritmo, FC, potência, subida, tempo na faixa),
// parciais por km, sinais de atenção e a série reduzida. É o que a ferramenta `view_workout` do conector entrega.
//
// Este arquivo só faz contas (só Foundation) para ser testado no Mac (`scripts/testar-app.sh`). Quem lê o app Saúde
// é `WorkoutDetailLoader`; quem manda ao servidor é `PlanStore`. As coordenadas do percurso nunca chegam aqui: só a
// altitude e a velocidade de cada ponto.

// MARK: - Formato do servidor

/// O detalhe como vai para o SportOS (`PUT /me/training/activities/{id}/detail`). Campos sem dado ficam de fora.
struct ActivityDetailWire: Codable, Equatable {
    struct Plan: Codable, Equatable {
        /// OPEN | DISTANCE | TIME
        var goal: String
        var meters: Double?
        var seconds: Double?
        var paceFastS: Int?
        var paceSlowS: Int?
    }

    struct Step: Codable, Equatable {
        /// WARMUP | WORK | RECOVERY | COOLDOWN
        var kind: String?
        var rep: Int?
        var reps: Int?
        var planned: Plan?
        var meters: Double?
        var movingS: Int?
        var totalS: Int?
        var paceS: Int?
        var avgHr: Int?
        var maxHr: Int?
        var powerW: Int?
        var cadenceSpm: Int?
        var ascentM: Int?
        var descentM: Int?
        var gradePct: Double?
        /// IN | FAST | SLOW
        var verdict: String?
        var deltaS: Int?
        var inRangePct: Int?
        var hrStart: Int?
        var hrEnd: Int?
        var hrDrop60: Int?
        var driftPct: Double?
        /// ADVANCED_EARLY | INTERRUPTED | EXTRA | NOT_DONE
        var flags: [String]?
    }

    struct Split: Codable, Equatable {
        var meters: Double
        var s: Int
        var avgHr: Int?
        var powerW: Int?
        var ascentM: Int?
    }

    struct Summary: Codable, Equatable {
        var km: Double?
        var movingS: Int?
        var totalS: Int?
        var paceS: Int?
        var avgHr: Int?
        var maxHr: Int?
        var powerW: Int?
        var cadenceSpm: Int?
        var ascentM: Int?
        var descentM: Int?
        var kcal: Int?
        var tempC: Double?
        var humidityPct: Int?
        var pauses = 0
        var pauseS = 0
        var indoor: Bool?
    }

    struct Adherence: Codable, Equatable {
        var withRange: Int
        var inside: Int
        var inRangePct: Int?
    }

    struct Signal: Codable, Equatable {
        var code: String
        /// Número da etapa (a primeira é 1).
        var step: Int?
        var value: Double?
        var goal: Double?
        var count: Int?
    }

    /// Série reduzida, uma coluna por medida; todas com o tamanho de `t`.
    struct Series: Codable, Equatable {
        var intervalS: Int
        var t: [Int] = []
        var dist: [Int] = []
        var pace: [Int?] = []
        var hr: [Int?] = []
        var power: [Int?] = []
        var alt: [Double?] = []
        var step: [Int?] = []
    }

    var date: String
    /// Hora local do início, "2026-11-12T06:55".
    var startedAt: String?
    /// RUN | STRENGTH | WALK
    var activity: String
    var calcVersion: Int
    /// De que o detalhe foi calculado (versão da conta + plano + treino): o servidor guarda e devolve na lista.
    var signature: String?
    var workoutId: String?
    /// WATCH | ESTIMATED
    var stepsSource: String?
    var summary = Summary()
    var zones: [Int]?
    var splits: [Split]?
    var driftPct: Double?
    /// SPEED | POWER
    var driftBasis: String?
    var adherence: Adherence?
    var steps: [Step]?
    var signals: [Signal]?
    var series: Series?
}

// MARK: - Contas

enum WorkoutDetailMath {
    /// Versão da conta. Mudou a lógica: aumente, e o app recalcula e reenvia os treinos dos últimos 60 dias.
    static let version = 1

    /// Uma amostra do app Saúde, em segundos desde o início do treino.
    struct Sample {
        var start: Double
        var end: Double
        var value: Double
    }

    /// Um ponto do percurso, sem coordenadas. `speed` negativa = sem leitura.
    struct RoutePoint {
        var t: Double
        var altitude: Double
        var speed: Double
    }

    enum Goal: Equatable {
        case open
        case distance(Double)
        case time(Double)
    }

    struct PlanStep {
        /// WARMUP | WORK | RECOVERY | COOLDOWN
        var kind: String
        var goal: Goal
        var paceFast: Double?
        var paceSlow: Double?
        var rep: Int?
        var reps: Int?
        /// Em quantos trechos a etapa foi para o relógio (trechos de 1 km quando o alerta é pelo ritmo médio).
        var pieceMeters: [Double] = []
    }

    struct Input {
        /// Do início ao fim do treino, com as pausas.
        var elapsed: Double
        var isRun = true
        var indoor = false
        /// Pausas gravadas pelo relógio (manuais e automáticas).
        var pauses: [ClosedRange<Double>] = []
        /// Distância (m) de cada amostra.
        var distance: [Sample] = []
        var heart: [Sample] = []
        var power: [Sample] = []
        /// Passos de cada amostra.
        var steps: [Sample] = []
        var route: [RoutePoint] = []
        /// Divisões que o relógio gravou (as etapas do treino personalizado): cada lista é uma candidata.
        var markers: [[ClosedRange<Double>]] = []
        /// Subida (m) que o relógio mediu em cada divisão da primeira lista de `markers`, pelo barômetro.
        var markerAscent: [Double?] = []
        /// Velocidades (m/s) acima do possível numa corrida, achadas no percurso: picos de GPS.
        var gpsSpikes: [Double] = []
        var plan: [PlanStep] = []
        var maxHeartRate: Double = 190
        // Totais que o próprio treino traz (valem mais que a soma das amostras).
        var totalMeters: Double?
        var averageHeartRate: Double?
        var topHeartRate: Double?
        var ascentMeta: Double?
        var kcal: Double?
        var temperature: Double?
        var humidity: Double?

        /// Soma da subida medida pelo relógio em todas as divisões (as etapas cobrem o treino, menos os segundos finais).
        var totalMeasuredAscent: Double? {
            guard let first = markers.first, first.count == markerAscent.count, !first.isEmpty,
                  markerAscent.allSatisfy({ $0 != nil }) else { return nil }
            return markerAscent.compactMap { $0 }.reduce(0, +)
        }

        /// Subida medida pelo relógio no trecho, quando ele é feito de divisões inteiras e todas trazem a medida.
        func measuredAscent(_ a: Double, _ b: Double) -> Double? {
            guard let first = markers.first, first.count == markerAscent.count, !first.isEmpty else { return nil }
            var total = 0.0, found = false
            for (index, marker) in first.enumerated() where marker.lowerBound >= a - 0.5 && marker.upperBound <= b + 0.5 {
                guard let value = markerAscent[index] else { return nil }
                total += value
                found = true
            }
            // Só vale se as divisões cobrem o trecho inteiro.
            let covered = first.filter { $0.lowerBound >= a - 0.5 && $0.upperBound <= b + 0.5 }
            guard found, let start = covered.first?.lowerBound, let end = covered.last?.upperBound,
                  start <= a + 1.5, end >= b - 1.5 else { return nil }
            return total
        }
    }

    struct Output {
        var summary = ActivityDetailWire.Summary()
        var zones: [Int]?
        var splits: [ActivityDetailWire.Split]?
        var driftPct: Double?
        var driftBasis: String?
        var adherence: ActivityDetailWire.Adherence?
        var steps: [ActivityDetailWire.Step]?
        var stepsSource: String?
        var signals: [ActivityDetailWire.Signal] = []
        var series: ActivityDetailWire.Series?
    }

    // Limites das regras (ver a especificação em docs/specs do SportOS, seção ver_treino).
    static let advancedShare = 0.8          // etapa com menos de 80% da meta foi avançada antes da hora
    static let paceTolerance = 2.0          // s/km de folga no veredito
    static let rangeTolerance = 3.0         // s/km de folga no tempo na faixa
    static let smoothWindow = 15.0          // s do ritmo suavizado
    static let driftMinimum = 1200.0        // s de esforço contínuo para medir a deriva
    static let driftAlert = 5.0             // %
    static let spikeSpeed = 8.0             // m/s: acima disso, numa corrida, é pico de GPS
    static let climbThreshold = 2.0         // m de histerese ao somar subida
    static let stopSpeed = 0.35             // m/s: abaixo disso por 10 s ou mais, a pessoa está parada
    static let seriesMaxPoints = 1000

    static func compute(_ input: Input) -> Output {
        var out = Output()
        let line = Timeline(input)

        // Resumo
        let meters = line.totalMeters
        let moving = line.movingSeconds(0, line.end)
        out.summary.km = meters > 0 ? (meters / 10).rounded() / 100 : nil
        out.summary.movingS = Int(moving.rounded())
        out.summary.totalS = Int(input.elapsed.rounded())
        if meters > 100, moving > 0 { out.summary.paceS = Int((moving / (meters / 1000)).rounded()) }
        out.summary.avgHr = (input.averageHeartRate ?? line.mean(line.hr, 0, line.end)).map { Int($0.rounded()) }
        out.summary.maxHr = (input.topHeartRate ?? line.maximum(line.hr, 0, line.end)).map { Int($0.rounded()) }
        out.summary.kcal = input.kcal.flatMap { $0 > 0 ? Int($0.rounded()) : nil }
        out.summary.tempC = input.temperature.map { ($0 * 10).rounded() / 10 }
        out.summary.humidityPct = input.humidity.map { Int($0.rounded()) }
        out.summary.indoor = input.indoor ? true : nil
        guard input.isRun else { return out }

        out.summary.powerW = line.mean(line.pw, 0, line.end, movingOnly: true).map { Int($0.rounded()) }
        out.summary.cadenceSpm = line.cadence(0, line.end)
        let climb = line.climb(0, line.end)
        // Subida: a soma do que o relógio mediu em cada etapa (barômetro), completando pela altitude do percurso a
        // etapa que vier sem a medida. Num treino com etapas o total gravado no treino vem incompleto, então ele só
        // vale para treino sem etapas; por último, a conta pela altitude do percurso.
        if let first = input.markers.first, first.count > 1, first.count == input.markerAscent.count,
           input.markerAscent.contains(where: { $0 != nil }) {
            let total = zip(first, input.markerAscent).reduce(0.0) { sum, pair in
                sum + (pair.1 ?? line.climb(pair.0.lowerBound, pair.0.upperBound)?.up ?? 0)
            }
            out.summary.ascentM = Int(total.rounded())
        } else if let measured = input.totalMeasuredAscent {
            out.summary.ascentM = Int(measured.rounded())
        } else if let meta = input.ascentMeta, meta >= 0 {
            out.summary.ascentM = Int(meta.rounded())
        } else if let climb {
            out.summary.ascentM = Int(climb.up.rounded())
        }
        out.summary.descentM = climb.map { Int($0.down.rounded()) }
        let stops = line.stops()
        out.summary.pauses = stops.count
        out.summary.pauseS = Int(stops.reduce(0) { $0 + $1 }.rounded())

        out.zones = line.zones(maxHeartRate: input.maxHeartRate)
        out.splits = line.splits()

        // Etapas
        var driftSteps: [(index: Int, pct: Double, basis: String)] = []
        var stepRanges: [ClosedRange<Double>?] = []
        if !input.plan.isEmpty, meters > 0, let aligned = align(input, line) {
            stepRanges = aligned.slots.map(\.range)
            out.stepsSource = aligned.fromWatch ? "WATCH" : "ESTIMATED"
            var steps: [ActivityDetailWire.Step] = []
            var withRange = 0, inside = 0, rangeSeconds = 0.0, rangeInside = 0.0
            for (index, slot) in aligned.slots.enumerated() {
                var step = ActivityDetailWire.Step()
                step.kind = slot.kind
                if let plan = slot.plan {
                    step.rep = plan.rep
                    step.reps = plan.reps
                    step.planned = wirePlan(plan)
                }
                var flags = slot.flags
                guard let range = slot.range else {
                    flags.append("NOT_DONE")
                    step.flags = flags
                    steps.append(step)
                    continue
                }
                let recovery = slot.kind == "RECOVERY"
                line.fill(&step, range.lowerBound, range.upperBound, recovery: recovery)
                if let measured = input.measuredAscent(range.lowerBound, range.upperBound) { step.ascentM = Int(measured.rounded()) }
                if let plan = slot.plan, !recovery, let pace = line.pace(range.lowerBound, range.upperBound),
                   plan.paceFast != nil || plan.paceSlow != nil {
                    withRange += 1
                    if let fast = plan.paceFast, pace < fast - paceTolerance {
                        step.verdict = "FAST"
                        step.deltaS = Int((fast - pace).rounded())
                    } else if let slow = plan.paceSlow, pace > slow + paceTolerance {
                        step.verdict = "SLOW"
                        step.deltaS = Int((pace - slow).rounded())
                    } else {
                        step.verdict = "IN"
                        inside += 1
                    }
                    if let share = line.inRange(range.lowerBound, range.upperBound, fast: plan.paceFast, slow: plan.paceSlow) {
                        step.inRangePct = Int((share.inside / share.total * 100).rounded())
                        rangeSeconds += share.total
                        rangeInside += share.inside
                    }
                }
                if !recovery, let drift = line.drift(range.lowerBound, range.upperBound) {
                    step.driftPct = drift.pct
                    driftSteps.append((index + 1, drift.pct, drift.basis))
                }
                if slot.flags.contains("ADVANCED_EARLY") || slot.flags.contains("INTERRUPTED"), let plan = slot.plan {
                    let code = slot.flags.contains("INTERRUPTED") ? "INTERRUPTED" : "ADVANCED_EARLY"
                    let done = achieved(plan.goal, range, line)
                    out.signals.append(.init(code: code, step: index + 1, value: done.map { $0.rounded() }, goal: goalValue(plan.goal)))
                }
                step.flags = flags.isEmpty ? nil : flags
                steps.append(step)
            }
            out.steps = steps
            if withRange > 0 {
                out.adherence = .init(withRange: withRange, inside: inside,
                                      inRangePct: rangeSeconds > 0 ? Int((rangeInside / rangeSeconds * 100).rounded()) : nil)
            }
            let extra = aligned.slots.filter { $0.flags.contains("EXTRA") }.count
            let missing = aligned.slots.filter { $0.range == nil }.count
            if extra > 0 { out.signals.append(.init(code: "STEPS_EXTRA", count: extra)) }
            if missing > 0, !aligned.slots.contains(where: { $0.flags.contains("INTERRUPTED") }) {
                out.signals.append(.init(code: "STEPS_MISSING", count: missing))
            }
            if !aligned.fromWatch { out.signals.append(.init(code: "STEPS_ESTIMATED")) }
        }

        // Deriva cardíaca: nas etapas longas; sem etapa que sirva, no treino inteiro quando ele é um esforço só.
        if let top = driftSteps.max(by: { $0.pct < $1.pct }) {
            out.driftPct = top.pct
            out.driftBasis = top.basis
            if top.pct > driftAlert { out.signals.append(.init(code: "DRIFT", step: top.index, value: top.pct)) }
        } else if input.plan.filter({ $0.kind == "WORK" }).count <= 1, let drift = line.drift(0, line.end) {
            out.driftPct = drift.pct
            out.driftBasis = drift.basis
            if drift.pct > driftAlert { out.signals.append(.init(code: "DRIFT", value: drift.pct)) }
        }

        // Qualidade dos dados: sinaliza, não corrige.
        if !input.indoor {
            let spikes = input.route.map(\.speed).filter { $0 > spikeSpeed } + input.gpsSpikes.filter { $0 > spikeSpeed }
            if let top = spikes.max() {
                out.signals.append(.init(code: "GPS_SPIKE", value: (top * 3.6).rounded(), count: spikes.count))
            }
        }
        let jumps = heartJumps(input.heart)
        if jumps > 0 { out.signals.append(.init(code: "HR_JUMP", count: jumps)) }

        out.series = line.series(steps: stepRanges)
        return out
    }

    /// Saltos de mais de 30 bpm em menos de 5 s: leitura improvável do sensor.
    static func heartJumps(_ samples: [Sample]) -> Int {
        let sorted = samples.sorted { $0.start < $1.start }
        return zip(sorted, sorted.dropFirst()).filter { a, b in
            b.start - a.start < 5 && b.start > a.start && abs(b.value - a.value) > 30
        }.count
    }

    private static func wirePlan(_ plan: PlanStep) -> ActivityDetailWire.Plan {
        var wire = ActivityDetailWire.Plan(goal: "OPEN")
        switch plan.goal {
        case .open: break
        case .distance(let meters):
            wire.goal = "DISTANCE"
            wire.meters = meters
        case .time(let seconds):
            wire.goal = "TIME"
            wire.seconds = seconds
        }
        wire.paceFastS = plan.paceFast.map { Int($0.rounded()) }
        wire.paceSlowS = plan.paceSlow.map { Int($0.rounded()) }
        return wire
    }

    private static func goalValue(_ goal: Goal) -> Double? {
        switch goal {
        case .open: return nil
        case .distance(let meters): return meters
        case .time(let seconds): return seconds
        }
    }

    /// Quanto da meta foi cumprido no trecho: metros numa meta de distância, segundos (sem as pausas do relógio) numa
    /// meta de tempo.
    private static func achieved(_ goal: Goal, _ range: ClosedRange<Double>, _ line: Timeline) -> Double? {
        switch goal {
        case .open: return nil
        case .distance: return line.meters(range.lowerBound, range.upperBound)
        case .time: return line.activeSeconds(range.lowerBound, range.upperBound)
        }
    }

    // MARK: - Casar o plano com o que o relógio gravou

    struct Slot {
        var kind: String?
        var plan: PlanStep?
        var range: ClosedRange<Double>?
        var flags: [String] = []
    }

    struct Alignment {
        var slots: [Slot]
        var fromWatch: Bool
    }

    private struct Unit {
        var parent: Int
        var goal: Goal
    }

    /// Casa cada etapa do plano com o trecho correspondente. Usa as divisões gravadas pelo relógio quando existem;
    /// senão, reconstrói pelas metas (e aí as etapas abertas no meio do treino não têm como ser achadas).
    static func align(_ input: Input, _ line: Timeline) -> Alignment? {
        let plan = input.plan
        guard !plan.isEmpty else { return nil }
        let whole = plan.indices.map { Unit(parent: $0, goal: plan[$0].goal) }
        let pieces: [Unit] = plan.indices.flatMap { index -> [Unit] in
            let parts = plan[index].pieceMeters
            return parts.count > 1 ? parts.map { Unit(parent: index, goal: .distance($0)) } : [Unit(parent: index, goal: plan[index].goal)]
        }
        let candidates = input.markers.filter { $0.count > 1 || (plan.count == 1 && $0.count == 1) }
            .map { $0.sorted { $0.lowerBound < $1.lowerBound } }
        guard !candidates.isEmpty else { return estimate(plan, line) }

        // A candidata e o desdobramento (etapas inteiras ou trechos de 1 km) que mais se parecem em quantidade.
        var best: (ranges: [ClosedRange<Double>], units: [Unit], gap: Int)?
        for units in pieces.count == whole.count ? [whole] : [whole, pieces] {
            for ranges in candidates {
                let gap = abs(ranges.count - units.count)
                if best == nil || gap < best!.gap { best = (ranges, units, gap) }
            }
        }
        guard let best else { return estimate(plan, line) }
        // Longe demais do plano: as divisões não são as etapas (voltas automáticas por km, por exemplo).
        if best.gap > max(2, best.units.count / 3) { return estimate(plan, line) }

        struct Placed {
            var range: ClosedRange<Double>?
            var flags: [String] = []
        }
        var placed = [Placed](repeating: Placed(), count: best.units.count)
        var extras: [(after: Int, range: ClosedRange<Double>, kind: String?)] = []
        let ranges = best.ranges, units = best.units
        var i = 0, j = 0
        while i < units.count, j < ranges.count {
            let range = ranges[j]
            var short = false
            if let goal = goalValue(units[i].goal), let done = achieved(units[i].goal, range, line) {
                short = done < goal * advancedShare
            }
            if short, j == ranges.count - 1 {
                placed[i] = Placed(range: range, flags: ["INTERRUPTED"])
                i += 1
                j += 1
                break
            }
            if short, ranges.count - j > units.count - i {
                // Sobram divisões: a seguinte é o resto desta etapa, que foi avançada sem querer.
                placed[i] = Placed(range: range, flags: ["ADVANCED_EARLY"])
                extras.append((i, ranges[j + 1], plan[units[i].parent].kind))
                i += 1
                j += 2
                continue
            }
            placed[i] = Placed(range: range, flags: short ? ["ADVANCED_EARLY"] : [])
            i += 1
            j += 1
        }
        while j < ranges.count {
            extras.append((units.count - 1, ranges[j], nil))
            j += 1
        }

        // Junta os trechos de 1 km de volta na etapa do plano.
        var slots: [Slot] = []
        for index in plan.indices {
            let mine = units.indices.filter { units[$0].parent == index }
            let done = mine.compactMap { placed[$0].range }
            var slot = Slot(kind: plan[index].kind, plan: plan[index])
            if let first = done.first, let last = done.last {
                slot.range = first.lowerBound...max(first.lowerBound, last.upperBound)
                var flags = Set(mine.flatMap { placed[$0].flags })
                // Trechos de 1 km que ficaram sem fazer: a etapa foi interrompida.
                if done.count < mine.count { flags.insert("INTERRUPTED") }
                if flags.contains("INTERRUPTED") { flags.remove("ADVANCED_EARLY") }
                slot.flags = flags.sorted()
            }
            slots.append(slot)
            for extra in extras where units[extra.after].parent == index && mine.last == extra.after {
                slots.append(Slot(kind: extra.kind, plan: nil, range: extra.range, flags: ["EXTRA"]))
            }
        }
        return Alignment(slots: slots, fromWatch: true)
    }

    /// Sem divisões gravadas: percorre as metas na ordem, em distância e tempo acumulados.
    private static func estimate(_ plan: [PlanStep], _ line: Timeline) -> Alignment? {
        var slots: [Slot] = []
        var cursor = 0.0
        var stopped = false
        for (index, step) in plan.enumerated() {
            var slot = Slot(kind: step.kind, plan: step)
            defer { slots.append(slot) }
            guard !stopped, cursor < line.end - 1 else { continue }
            var end: Double
            switch step.goal {
            case .distance(let goal):
                let target = line.meters(0, cursor) + goal
                if target > line.totalMeters + max(50, goal * 0.1) {
                    end = line.end
                    if line.meters(cursor, end) < goal * advancedShare { slot.flags = ["INTERRUPTED"] }
                    stopped = true
                } else {
                    end = line.time(atMeters: min(target, line.totalMeters))
                }
            case .time(let goal):
                end = line.time(afterActive: goal, from: cursor)
                if end >= line.end, line.activeSeconds(cursor, line.end) < goal * advancedShare {
                    slot.flags = ["INTERRUPTED"]
                    stopped = true
                }
            case .open:
                // Etapa livre: só dá para saber onde acabou se for a última.
                guard index == plan.count - 1 else {
                    stopped = true
                    continue
                }
                end = line.end
            }
            end = min(end, line.end)
            guard end > cursor else {
                stopped = true
                continue
            }
            slot.range = cursor...end
            cursor = end
        }
        return slots.contains(where: { $0.range != nil }) ? Alignment(slots: slots, fromWatch: false) : nil
    }

    // MARK: - Linha do tempo (um valor por segundo)

    struct Timeline {
        /// Segundos de relógio do treino (inteiro, para cima).
        let count: Int
        let end: Double
        /// Distância acumulada no começo de cada segundo (count + 1 valores).
        private(set) var cum: [Double]
        private(set) var stepCum: [Double]
        private(set) var hr: [Double?]
        private(set) var pw: [Double?]
        private(set) var alt: [Double?]
        /// Pausado pelo relógio.
        private(set) var paused: [Bool]
        /// Pausado ou parado (sem sair do lugar por 10 s ou mais).
        private(set) var still: [Bool]
        private var activeCum: [Double]
        private var movingCum: [Double]

        var totalMeters: Double { cum[count] }

        init(_ input: Input) {
            let count = max(1, Int(input.elapsed.rounded(.up)))
            self.count = count
            end = Double(count)

            cum = Self.accumulate(input.distance, count)
            stepCum = Self.accumulate(input.steps, count)
            // O total do próprio treino vale mais que a soma das amostras (que pode incluir outra fonte).
            if let total = input.totalMeters, total > 0, cum[count] > 0 {
                let factor = total / cum[count]
                if factor > 0.9, factor < 1.1 { cum = cum.map { $0 * factor } }
            }
            hr = Self.spread(input.heart, count, maxGap: 30)
            pw = Self.spread(input.power, count, maxGap: 15)
            alt = Self.altitudes(input.route, count)

            var paused = [Bool](repeating: false, count: count)
            for pause in input.pauses {
                let from = max(0, Int(pause.lowerBound.rounded())), to = min(count, Int(pause.upperBound.rounded()))
                if to > from { for t in from..<to { paused[t] = true } }
            }
            self.paused = paused

            // Parado: menos de 3,5 m em 10 s, por 10 s ou mais. Só em corridas com distância medida.
            var still = paused
            if input.isRun, cum[count] > 0 {
                var slow = [Bool](repeating: false, count: count)
                for t in 0..<count {
                    let a = max(0, t - 5), b = min(count, t + 5)
                    slow[t] = !paused[t] && b > a && (cum[b] - cum[a]) / Double(b - a) < WorkoutDetailMath.stopSpeed
                }
                var t = 0
                while t < count {
                    guard slow[t] else {
                        t += 1
                        continue
                    }
                    var e = t
                    while e < count, slow[e] { e += 1 }
                    if e - t >= 10 { for k in t..<e { still[k] = true } }
                    t = e
                }
            }
            self.still = still

            var active = [Double](repeating: 0, count: count + 1), moving = active
            for t in 0..<count {
                active[t + 1] = active[t] + (paused[t] ? 0 : 1)
                moving[t + 1] = moving[t] + (still[t] ? 0 : 1)
            }
            activeCum = active
            movingCum = moving
        }

        /// Soma acumulada por segundo, repartindo cada amostra pelo tempo que ela cobre.
        private static func accumulate(_ samples: [Sample], _ count: Int) -> [Double] {
            var perSecond = [Double](repeating: 0, count: count)
            for s in samples where s.value > 0 {
                let a = min(max(s.start, 0), Double(count)), b = min(max(s.end, a), Double(count))
                if b - a < 0.5 {
                    perSecond[min(count - 1, Int(a))] += s.value
                    continue
                }
                var t = Int(a)
                while Double(t) < b, t < count {
                    let overlap = min(b, Double(t + 1)) - max(a, Double(t))
                    if overlap > 0 { perSecond[t] += s.value * overlap / (b - a) }
                    t += 1
                }
            }
            var cum = [Double](repeating: 0, count: count + 1)
            for t in 0..<count { cum[t + 1] = cum[t] + perSecond[t] }
            return cum
        }

        /// Um valor por segundo a partir de leituras soltas: liga leituras vizinhas até `maxGap` segundos.
        private static func spread(_ samples: [Sample], _ count: Int, maxGap: Double) -> [Double?] {
            var values = [Double?](repeating: nil, count: count)
            let points = samples.map { (t: ($0.start + $0.end) / 2, v: $0.value) }
                .filter { $0.t >= -1 && $0.t <= Double(count) + 1 }.sorted { $0.t < $1.t }
            for (index, p) in points.enumerated() {
                let at = min(count - 1, max(0, Int(p.t)))
                values[at] = p.v
                guard index + 1 < points.count else { continue }
                let next = points[index + 1]
                guard next.t - p.t <= maxGap, next.t > p.t else { continue }
                var t = at + 1
                while Double(t) < next.t, t < count {
                    values[t] = p.v + (next.v - p.v) * (Double(t) - p.t) / (next.t - p.t)
                    t += 1
                }
            }
            return values
        }

        /// Altitude por segundo, suavizada (média de 9 pontos: o GPS treme alguns metros).
        private static func altitudes(_ route: [RoutePoint], _ count: Int) -> [Double?] {
            let points = route.sorted { $0.t < $1.t }
            guard points.count > 10 else { return [Double?](repeating: nil, count: count) }
            let smooth: [Sample] = points.indices.map { i in
                let window = points[max(0, i - 4)...min(points.count - 1, i + 4)]
                let mean = window.reduce(0) { $0 + $1.altitude } / Double(window.count)
                return Sample(start: points[i].t, end: points[i].t, value: mean)
            }
            return spread(smooth, count, maxGap: 30)
        }

        // Consultas

        private func at(_ array: [Double], _ x: Double) -> Double {
            let clamped = min(max(x, 0), end)
            let i = min(count - 1, Int(clamped))
            return array[i] + (array[i + 1] - array[i]) * (clamped - Double(i))
        }

        func meters(_ a: Double, _ b: Double) -> Double { max(0, at(cum, b) - at(cum, a)) }
        func activeSeconds(_ a: Double, _ b: Double) -> Double { max(0, at(activeCum, b) - at(activeCum, a)) }
        func movingSeconds(_ a: Double, _ b: Double) -> Double { max(0, at(movingCum, b) - at(movingCum, a)) }

        /// Instante em que a distância acumulada chega a `target`.
        func time(atMeters target: Double) -> Double {
            guard target > 0 else { return 0 }
            guard target < cum[count] else { return end }
            var lo = 0, hi = count
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if cum[mid] < target { lo = mid } else { hi = mid }
            }
            let span = cum[hi] - cum[lo]
            return Double(lo) + (span > 0 ? (target - cum[lo]) / span : 0)
        }

        /// Instante em que se completam `seconds` de treino correndo (sem as pausas do relógio) a partir de `from`.
        func time(afterActive seconds: Double, from: Double) -> Double {
            let target = at(activeCum, from) + seconds
            guard target < activeCum[count] else { return end }
            var lo = 0, hi = count
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if activeCum[mid] < target { lo = mid } else { hi = mid }
            }
            let span = activeCum[hi] - activeCum[lo]
            return Double(lo) + (span > 0 ? (target - activeCum[lo]) / span : 0)
        }

        private func seconds(_ a: Double, _ b: Double) -> Range<Int> {
            let from = min(count, max(0, Int(a.rounded()))), to = min(count, max(0, Int(b.rounded())))
            return from..<max(from, to)
        }

        func mean(_ array: [Double?], _ a: Double, _ b: Double, movingOnly: Bool = false) -> Double? {
            var sum = 0.0, n = 0
            for t in seconds(a, b) where !(movingOnly && still[t]) {
                if let v = array[t] {
                    sum += v
                    n += 1
                }
            }
            return n > 0 ? sum / Double(n) : nil
        }

        func maximum(_ array: [Double?], _ a: Double, _ b: Double) -> Double? {
            seconds(a, b).compactMap { array[$0] }.max()
        }

        /// Valor perto de um instante (média de até 3 s para a frente ou para trás).
        func near(_ array: [Double?], _ x: Double, forward: Bool) -> Double? {
            let t = Int(x.rounded())
            let range = forward ? t..<(t + 3) : (t - 3)..<t
            let values = range.filter { $0 >= 0 && $0 < count }.compactMap { array[$0] }
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }

        /// Ritmo (s/km) em tempo de movimento.
        func pace(_ a: Double, _ b: Double) -> Double? {
            let distance = meters(a, b), time = movingSeconds(a, b)
            guard distance >= 20, time > 0 else { return nil }
            return time / (distance / 1000)
        }

        func cadence(_ a: Double, _ b: Double) -> Int? {
            let steps = at(stepCum, b) - at(stepCum, a), time = movingSeconds(a, b)
            guard steps > 0, time >= 10 else { return nil }
            return Int((steps / (time / 60)).rounded())
        }

        /// Subida e descida somadas com histerese, para o ruído da altitude não inflar o total.
        func climb(_ a: Double, _ b: Double) -> (up: Double, down: Double)? {
            var reference: Double?
            var up = 0.0, down = 0.0
            for t in seconds(a, b) {
                guard let value = alt[t] else { continue }
                guard let ref = reference else {
                    reference = value
                    continue
                }
                if value - ref >= WorkoutDetailMath.climbThreshold {
                    up += value - ref
                    reference = value
                } else if ref - value >= WorkoutDetailMath.climbThreshold {
                    down += ref - value
                    reference = value
                }
            }
            return reference == nil ? nil : (up, down)
        }

        /// Trechos parados de 10 s ou mais (pausas do relógio e paradas), em segundos cada.
        func stops() -> [Double] {
            var result: [Double] = []
            var t = 0
            while t < count {
                guard still[t] else {
                    t += 1
                    continue
                }
                var e = t
                while e < count, still[e] { e += 1 }
                if e - t >= 10 { result.append(Double(e - t)) }
                t = e
            }
            return result
        }

        func zones(maxHeartRate: Double) -> [Int]? {
            let limits = [0.0, 0.6, 0.7, 0.8, 0.9].map { Int(($0 * maxHeartRate).rounded()) }
            var seconds = [Int](repeating: 0, count: 5)
            for t in 0..<count where !paused[t] {
                guard let value = hr[t] else { continue }
                seconds[limits.lastIndex(where: { Int(value.rounded()) >= $0 }) ?? 0] += 1
            }
            return seconds.contains(where: { $0 > 0 }) ? seconds : nil
        }

        func splits() -> [ActivityDetailWire.Split]? {
            guard totalMeters >= 50 else { return nil }
            var result: [ActivityDetailWire.Split] = []
            var from = 0.0, mark = 1000.0
            func add(_ to: Double, _ meters: Double) {
                let time = movingSeconds(from, to)
                guard time > 0 else { return }
                result.append(.init(meters: meters.rounded(), s: Int(time.rounded()),
                                    avgHr: mean(hr, from, to).map { Int($0.rounded()) },
                                    powerW: mean(pw, from, to, movingOnly: true).map { Int($0.rounded()) },
                                    ascentM: climb(from, to).map { Int($0.up.rounded()) }))
            }
            while mark <= totalMeters {
                let to = time(atMeters: mark)
                add(to, 1000)
                from = to
                mark += 1000
            }
            let rest = totalMeters - (mark - 1000)
            if rest > 50 { add(end, rest) }
            return result.isEmpty ? nil : result
        }

        /// Ritmo suavizado (média móvel de 15 s) em torno de um segundo, sem sair do trecho [a, b].
        private func smoothedPace(_ t: Int, _ a: Double, _ b: Double) -> Double? {
            let half = WorkoutDetailMath.smoothWindow / 2
            let from = max(a, Double(t) + 0.5 - half), to = min(b, Double(t) + 0.5 + half)
            let distance = meters(from, to), time = activeSeconds(from, to)
            guard time > 0, distance > 0 else { return nil }
            return time / (distance / 1000)
        }

        /// Segundos em movimento do trecho e quantos deles ficaram dentro da faixa de ritmo.
        func inRange(_ a: Double, _ b: Double, fast: Double?, slow: Double?) -> (inside: Double, total: Double)? {
            guard fast != nil || slow != nil else { return nil }
            var inside = 0.0, total = 0.0
            for t in seconds(a, b) where !still[t] {
                guard let pace = smoothedPace(t, a, b) else { continue }
                total += 1
                let tolerance = WorkoutDetailMath.rangeTolerance
                if pace >= (fast ?? 0) - tolerance, pace <= (slow ?? .infinity) + tolerance { inside += 1 }
            }
            return total >= 15 ? (inside, total) : nil
        }

        /// Deriva cardíaca num esforço contínuo de 20 min ou mais: quanto a relação velocidade ÷ FC (ou potência ÷ FC,
        /// quando há potência) caiu da primeira para a segunda metade, em %.
        func drift(_ a: Double, _ b: Double) -> (pct: Double, basis: String)? {
            let moving = seconds(a, b).filter { !still[$0] && hr[$0] != nil }
            guard Double(moving.count) >= WorkoutDetailMath.driftMinimum else { return nil }
            let halves = [Array(moving[..<(moving.count / 2)]), Array(moving[(moving.count / 2)...])]
            func ratio(_ list: [Int], power: Bool) -> Double? {
                let heart = list.compactMap { hr[$0] }.reduce(0, +) / Double(list.count)
                guard heart > 0 else { return nil }
                if power {
                    let watts = list.compactMap { pw[$0] }
                    guard Double(watts.count) >= Double(list.count) * 0.8 else { return nil }
                    return watts.reduce(0, +) / Double(watts.count) / heart
                }
                let distance = list.reduce(0.0) { $0 + (cum[$1 + 1] - cum[$1]) }
                return distance > 0 ? distance / Double(list.count) / heart : nil
            }
            for power in [true, false] {
                if let first = ratio(halves[0], power: power), let second = ratio(halves[1], power: power), second > 0 {
                    return (((first / second - 1) * 1000).rounded() / 10, power ? "POWER" : "SPEED")
                }
            }
            return nil
        }

        /// Preenche o realizado de uma etapa.
        func fill(_ step: inout ActivityDetailWire.Step, _ a: Double, _ b: Double, recovery: Bool) {
            let distance = meters(a, b)
            // Na recuperação a pessoa pode ficar parada: vale o tempo de relógio da etapa, sem as pausas manuais.
            let time = recovery ? activeSeconds(a, b) : movingSeconds(a, b)
            step.meters = distance.rounded()
            step.movingS = Int(time.rounded())
            step.totalS = Int((b - a).rounded())
            if !recovery, let pace = pace(a, b) { step.paceS = Int(pace.rounded()) }
            step.avgHr = mean(hr, a, b).map { Int($0.rounded()) }
            step.maxHr = maximum(hr, a, b).map { Int($0.rounded()) }
            step.powerW = mean(pw, a, b, movingOnly: true).map { Int($0.rounded()) }
            step.cadenceSpm = cadence(a, b)
            if let climb = climb(a, b) {
                step.ascentM = Int(climb.up.rounded())
                step.descentM = Int(climb.down.rounded())
            }
            if distance >= 50, let first = near(alt, a, forward: true), let last = near(alt, b, forward: false) {
                step.gradePct = ((last - first) / distance * 1000).rounded() / 10
            }
            if recovery, let first = near(hr, a, forward: true), let last = near(hr, b, forward: false) {
                step.hrStart = Int(first.rounded())
                step.hrEnd = Int(last.rounded())
                if b - a >= 60, let later = near(hr, a + 60, forward: false) {
                    step.hrDrop60 = Int((first - later).rounded())
                }
            }
        }

        /// Série reduzida: um ponto a cada 10 s (ou mais, para caber em 1.000 pontos).
        func series(steps: [ClosedRange<Double>?]) -> ActivityDetailWire.Series? {
            guard count >= 20 else { return nil }
            var interval = 10
            while count / interval > WorkoutDetailMath.seriesMaxPoints { interval += 10 }
            var series = ActivityDetailWire.Series(intervalS: interval)
            var t = interval
            while t <= count {
                let from = Double(t - interval), to = Double(t)
                series.t.append(t)
                series.dist.append(Int(cum[t].rounded()))
                var pace: Int?
                if !still[t - 1], let value = smoothedPace(t - 1, 0, end), value < 1200 { pace = Int(value.rounded()) }
                series.pace.append(pace)
                series.hr.append(mean(hr, from, to).map { Int($0.rounded()) })
                series.power.append(mean(pw, from, to).map { Int($0.rounded()) })
                series.alt.append(alt[t - 1].map { ($0 * 10).rounded() / 10 })
                series.step.append(steps.firstIndex { $0.map { $0.lowerBound < to && to <= $0.upperBound + 0.5 } ?? false }.map { $0 + 1 })
                t += interval
            }
            return series.t.isEmpty ? nil : series
        }
    }
}
