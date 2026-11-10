import Foundation
import HealthKit
import WorkoutKit

/// Preferências dos alertas de ritmo, guardadas no iPhone.
enum AlertSettings {
    static let onlyFastKey = "alertaSoRapidoDemais"

    /// Quando ligado (padrão), o relógio só avisa se você estiver rápido demais.
    static var onlyFast: Bool {
        UserDefaults.standard.object(forKey: onlyFastKey) as? Bool ?? true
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
        case .strength:
            return WorkoutPlan(strengthWorkout(for: spec), id: spec.id)
        }
    }

    private static func runningWorkout(for spec: WorkoutSpec) -> CustomWorkout {
        let onlyFast = AlertSettings.onlyFast
        let indoor = spec.isIndoor
        return CustomWorkout(
            activity: .running,
            location: indoor ? .indoor : .outdoor,
            displayName: spec.name,
            warmup: spec.warmup.map { step($0, onlyFast: onlyFast, indoor: indoor) },
            blocks: expandedBlocks(spec.blocks, onlyFast: onlyFast, indoor: indoor),
            cooldown: spec.cooldown.map { step($0, onlyFast: onlyFast, indoor: indoor) }
        )
    }

    /// O alerta por ritmo médio só reage rápido em trechos curtos. Por isso, etapas acima de
    /// 1,5 km com alerta de ritmo viram repetições de 1 km no relógio (a média recomeça a cada km).
    /// Ex.: "10 km, não mais rápido que 6:15" → 10 × 1 km. Blocos com repetição são desdobrados.
    static func expandedBlocks(_ blocks: [BlockSpec], onlyFast: Bool, indoor: Bool = false) -> [IntervalBlock] {
        var result: [IntervalBlock] = []
        for b in blocks {
            guard b.steps.contains(where: { kmSplit($0) != nil }) else {
                result.append(block(b, onlyFast: onlyFast, withAlerts: true, indoor: indoor))
                continue
            }
            for _ in 0..<max(1, b.iterations) {
                for s in b.steps {
                    if let split = kmSplit(s) {
                        var oneKm = s
                        oneKm.goal = .distance(meters: 1000)
                        result.append(IntervalBlock(steps: [intervalStep(oneKm, onlyFast: onlyFast, indoor: indoor)], iterations: split.wholeKm))
                        if split.restMeters > 0 {
                            var tail = s
                            tail.goal = .distance(meters: split.restMeters)
                            result.append(IntervalBlock(steps: [intervalStep(tail, onlyFast: onlyFast, indoor: indoor)], iterations: 1))
                        }
                    } else {
                        result.append(IntervalBlock(steps: [intervalStep(s, onlyFast: onlyFast, indoor: indoor)], iterations: 1))
                    }
                }
            }
        }
        return result
    }

    /// Etapas na ordem em que o relógio executa (repetições desdobradas e trechos de 1 km),
    /// para comparar o planejado com o feito.
    static func flatSteps(for spec: WorkoutSpec) -> [StepSpec] {
        var result: [StepSpec] = []
        if let warmup = spec.warmup { result.append(warmup) }
        for block in spec.blocks {
            for _ in 0..<max(1, block.iterations) {
                for step in block.steps {
                    guard let split = kmSplit(step) else {
                        result.append(step)
                        continue
                    }
                    var oneKm = step
                    oneKm.goal = .distance(meters: 1000)
                    result.append(contentsOf: Array(repeating: oneKm, count: split.wholeKm))
                    if split.restMeters > 0 {
                        var tail = step
                        tail.goal = .distance(meters: split.restMeters)
                        result.append(tail)
                    }
                }
            }
        }
        if let cooldown = spec.cooldown { result.append(cooldown) }
        return result
    }

    private struct KmSplit {
        let wholeKm: Int
        let restMeters: Double
    }

    private static func kmSplit(_ s: StepSpec) -> KmSplit? {
        guard s.pace?.fastSecondsPerKm != nil || s.pace?.slowSecondsPerKm != nil,
              case .distance(let meters) = s.goal, meters > 1500 else { return nil }
        let whole = Int(meters / 1000)
        let rest = meters - Double(whole) * 1000
        return KmSplit(wholeKm: whole, restMeters: rest < 1 ? 0 : rest)
    }

    private static func intervalStep(_ s: StepSpec, onlyFast: Bool, indoor: Bool) -> IntervalStep {
        IntervalStep(s.kind == .recovery ? .recovery : .work,
                     goal: goal(s.goal),
                     alert: alert(s.pace, onlyFast: onlyFast, indoor: indoor))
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
                blocks: spec.blocks.map { block($0, onlyFast: true, withAlerts: false) },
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

    private static func step(_ s: StepSpec, onlyFast: Bool, indoor: Bool) -> WorkoutStep {
        WorkoutStep(goal: goal(s.goal), alert: alert(s.pace, onlyFast: onlyFast, indoor: indoor))
    }

    private static func block(_ b: BlockSpec, onlyFast: Bool, withAlerts: Bool, indoor: Bool = false) -> IntervalBlock {
        let steps = b.steps.map { s in
            IntervalStep(s.kind == .recovery ? .recovery : .work,
                         goal: goal(s.goal),
                         alert: withAlerts ? alert(s.pace, onlyFast: onlyFast, indoor: indoor) : nil)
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

    /// Alerta de ritmo pelo RITMO MÉDIO DA ETAPA (não oscila como o ritmo atual).
    ///
    /// O WorkoutKit trabalha com velocidade: o ritmo mais lento vira o limite inferior
    /// e o mais rápido, o superior. Com "só rápido demais" ligado, o limite lento vira
    /// 30:00/km, ou seja, na prática o relógio só avisa quando você passa do ritmo rápido.
    private static func alert(_ pace: PaceRange?, onlyFast: Bool, indoor: Bool) -> (any WorkoutAlert)? {
        guard let pace else { return nil }
        if onlyFast && pace.fastSecondsPerKm == nil { return nil }

        let fastest = pace.fastSecondsPerKm ?? 120
        let slowest = onlyFast ? 1800 : (pace.slowSecondsPerKm ?? 1800)
        let low = Measurement(value: 1000 / slowest, unit: UnitSpeed.metersPerSecond)
        let high = Measurement(value: 1000 / fastest, unit: UnitSpeed.metersPerSecond)
        guard low < high else { return nil }

        let average = SpeedRangeAlert(target: low...high, metric: .average)
        if CustomWorkout.supportsAlert(average, activity: .running, location: indoor ? .indoor : .outdoor) {
            return average
        }
        // Se esta versão do watchOS não aceitar ritmo médio, usa o ritmo atual.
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
