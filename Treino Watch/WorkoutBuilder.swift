import Foundation
import HealthKit
import WorkoutKit

/// Preferências dos alertas de ritmo, guardadas no iPhone (Você → Ajustes → Treino → Alertas de ritmo).
///
/// Padrão (desde 10/11, depois de um treino de ritmo em que a faixa ficou solta demais):
/// - compara com o RITMO ATUAL;
/// - etapas de esforço levam a faixa inteira do plano (rápido e lento), com uma folga para cada lado;
/// - "só rápido demais" vale apenas para aquecimento, desaquecimento e recuperação.
enum AlertSettings {
    /// Aquecimento, desaquecimento e recuperação: só avisar se estiver rápido demais (padrão: sim).
    static let onlyFastKey = "alertaSoRapidoDemais"
    /// "atual" (padrão) ou "media" (ritmo médio da etapa).
    static let metricKey = "alertaMetrica"
    /// Folga em segundos por km somada a cada lado da faixa (padrão 10).
    static let marginKey = "alertaFolgaSegundos"

    static let marginOptions = [0, 5, 10, 15, 20, 30]

    static var onlyFast: Bool {
        UserDefaults.standard.object(forKey: onlyFastKey) as? Bool ?? true
    }

    static var useAverage: Bool {
        UserDefaults.standard.string(forKey: metricKey) == "media"
    }

    static var margin: Double {
        Double(UserDefaults.standard.object(forKey: marginKey) as? Int ?? 10)
    }

    /// Muda quando qualquer preferência muda (o relógio reenvia os treinos).
    static var signature: String { "\(onlyFast)|\(useAverage)|\(Int(margin))" }

    /// Etapa leve: o "só rápido demais" pode valer nela.
    static func isEasy(_ kind: StepKind) -> Bool { kind != .work }

    /// Faixa que vai para o relógio (s/km), já com a folga. nil = sem alerta.
    static func limits(for step: StepSpec) -> PaceRange? {
        guard let pace = step.pace, pace.fastSecondsPerKm != nil || pace.slowSecondsPerKm != nil else { return nil }
        let oneSided = onlyFast && isEasy(step.kind)
        if oneSided && pace.fastSecondsPerKm == nil { return nil }
        let fast = pace.fastSecondsPerKm.map { max(120, $0 - margin) }
        let slow = oneSided ? nil : pace.slowSecondsPerKm.map { $0 + margin }
        return PaceRange(fastSecondsPerKm: fast, slowSecondsPerKm: slow)
    }
}

/// Transforma um WorkoutSpec (lido da planilha) em um WorkoutPlan do WorkoutKit.
/// O id do plano é o mesmo do treino no calendário: é assim que a sincronização
/// sabe qual treino agendado no relógio corresponde a qual treino do app.
enum WorkoutBuilder {
    static func plan(for spec: WorkoutSpec) -> WorkoutPlan {
        switch spec.activity {
        case .running:
            return WorkoutPlan(.custom(runningWorkout(for: spec)), id: spec.id)
        case .strength, .rest:
            // Descanso nunca é agendado (`PlanStore.syncWatch`); o plano só existe porque a prévia o pede.
            return WorkoutPlan(strengthWorkout(for: spec), id: spec.id)
        }
    }

    private static func runningWorkout(for spec: WorkoutSpec) -> CustomWorkout {
        CustomWorkout(
            activity: .running,
            // Esteira: o relógio abre a corrida em ambiente fechado (sem GPS).
            location: spec.isIndoor ? .indoor : .outdoor,
            displayName: spec.name,
            warmup: spec.warmup.map { step($0) },
            blocks: expandedBlocks(spec.blocks),
            cooldown: spec.cooldown.map { step($0) }
        )
    }

    /// Com alerta pelo ritmo MÉDIO, a média só reage rápido em trechos curtos: etapas acima de 1,5 km com
    /// alerta viram repetições de 1 km (a média recomeça a cada km). Com o ritmo ATUAL (padrão), as etapas
    /// vão como estão no plano. Blocos com repetição são desdobrados só quando há divisão.
    static func expandedBlocks(_ blocks: [BlockSpec]) -> [IntervalBlock] {
        let split = AlertSettings.useAverage && WorkoutBuilder.supportsAveragePace
        var result: [IntervalBlock] = []
        for b in blocks {
            guard split, b.steps.contains(where: { kmSplit($0) != nil }) else {
                result.append(block(b, withAlerts: true))
                continue
            }
            for _ in 0..<max(1, b.iterations) {
                for s in b.steps {
                    if let parts = kmSplit(s) {
                        var oneKm = s
                        oneKm.goal = .distance(meters: 1000)
                        result.append(IntervalBlock(steps: [intervalStep(oneKm)], iterations: parts.wholeKm))
                        if parts.restMeters > 0 {
                            var tail = s
                            tail.goal = .distance(meters: parts.restMeters)
                            result.append(IntervalBlock(steps: [intervalStep(tail)], iterations: 1))
                        }
                    } else {
                        result.append(IntervalBlock(steps: [intervalStep(s)], iterations: 1))
                    }
                }
            }
        }
        return result
    }

    /// Etapas na ordem em que o relógio executa (repetições desdobradas; trechos de 1 km só quando
    /// o alerta é pelo ritmo médio), para comparar o planejado com o feito.
    static func flatSteps(for spec: WorkoutSpec) -> [StepSpec] {
        let split = AlertSettings.useAverage && supportsAveragePace
        var result: [StepSpec] = []
        if let warmup = spec.warmup { result.append(warmup) }
        for block in spec.blocks {
            for _ in 0..<max(1, block.iterations) {
                for step in block.steps {
                    guard split, let parts = kmSplit(step) else {
                        result.append(step)
                        continue
                    }
                    var oneKm = step
                    oneKm.goal = .distance(meters: 1000)
                    result.append(contentsOf: Array(repeating: oneKm, count: parts.wholeKm))
                    if parts.restMeters > 0 {
                        var tail = step
                        tail.goal = .distance(meters: parts.restMeters)
                        result.append(tail)
                    }
                }
            }
        }
        if let cooldown = spec.cooldown { result.append(cooldown) }
        return result
    }

    /// Em quantos trechos (metros de cada um) esta etapa vai ao relógio quando o alerta é pelo ritmo médio.
    /// Vazio quando ela vai inteira.
    static func kmPieces(_ s: StepSpec) -> [Double] {
        guard supportsAveragePace, let parts = kmSplit(s) else { return [] }
        return Array(repeating: 1000, count: parts.wholeKm) + (parts.restMeters > 0 ? [parts.restMeters] : [])
    }

    private struct KmSplit {
        let wholeKm: Int
        let restMeters: Double
    }

    private static func kmSplit(_ s: StepSpec) -> KmSplit? {
        guard AlertSettings.limits(for: s) != nil,
              case .distance(let meters) = s.goal, meters > 1500 else { return nil }
        let whole = Int(meters / 1000)
        let rest = meters - Double(whole) * 1000
        return KmSplit(wholeKm: whole, restMeters: rest < 1 ? 0 : rest)
    }

    private static func intervalStep(_ s: StepSpec) -> IntervalStep {
        IntervalStep(s.kind == .recovery ? .recovery : .work,
                     goal: goal(s.goal),
                     alert: alert(for: s))
    }

    /// Musculação: treino personalizado com o nome do dia (sem alertas de ritmo).
    /// Se o relógio não aceitar treino personalizado de força, usa um treino livre de força.
    private static func strengthWorkout(for spec: WorkoutSpec) -> WorkoutPlan.Workout {
        if CustomWorkout.supportsActivity(.traditionalStrengthTraining) {
            let custom = CustomWorkout(
                activity: .traditionalStrengthTraining,
                location: .indoor,
                displayName: spec.name,
                warmup: nil,
                blocks: spec.blocks.map { block($0, withAlerts: false) },
                cooldown: nil
            )
            return .custom(custom)
        }
        let single = SingleGoalWorkout(activity: .traditionalStrengthTraining,
                                       location: .indoor,
                                       swimmingLocation: .unknown,
                                       goal: .open)
        return .goal(single)
    }

    private static func step(_ s: StepSpec) -> WorkoutStep {
        WorkoutStep(goal: goal(s.goal), alert: alert(for: s))
    }

    private static func block(_ b: BlockSpec, withAlerts: Bool) -> IntervalBlock {
        let steps = b.steps.map { s in
            IntervalStep(s.kind == .recovery ? .recovery : .work,
                         goal: goal(s.goal),
                         alert: withAlerts ? alert(for: s) : nil)
        }
        return IntervalBlock(steps: steps, iterations: max(1, b.iterations))
    }

    private static func goal(_ g: GoalSpec) -> WorkoutGoal {
        switch g {
        case .open:
            return .open
        case .distance(let meters):
            return .distance(meters, .meters)
        case .time(let seconds):
            return .time(seconds, .seconds)
        }
    }

    /// Alerta de ritmo da etapa, pela faixa de `AlertSettings.limits` (plano + folga).
    ///
    /// O WorkoutKit trabalha com velocidade: o ritmo mais lento vira o limite inferior e o mais rápido, o
    /// superior. Lado sem limite (só rápido demais): 30:00/km, que na prática nunca dispara.
    private static func alert(for s: StepSpec) -> (any WorkoutAlert)? {
        guard let limits = AlertSettings.limits(for: s) else { return nil }
        let fastest = limits.fastSecondsPerKm ?? 120
        let slowest = limits.slowSecondsPerKm ?? 1800
        let low = Measurement(value: 1000 / slowest, unit: UnitSpeed.metersPerSecond)
        let high = Measurement(value: 1000 / fastest, unit: UnitSpeed.metersPerSecond)
        guard low < high else { return nil }

        if AlertSettings.useAverage {
            let average = SpeedRangeAlert(target: low...high, metric: .average)
            if CustomWorkout.supportsAlert(average, activity: .running, location: .outdoor) {
                return average
            }
        }
        return SpeedRangeAlert(target: low...high, metric: .current)
    }

    /// Diz se o relógio aceita alerta pelo ritmo médio (para mostrar na tela).
    static var supportsAveragePace: Bool {
        let test = SpeedRangeAlert(
            target: Measurement(value: 2, unit: UnitSpeed.metersPerSecond)...Measurement(value: 4, unit: UnitSpeed.metersPerSecond),
            metric: .average)
        return CustomWorkout.supportsAlert(test, activity: .running, location: .outdoor)
    }
}
