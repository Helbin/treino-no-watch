import CoreLocation
import Foundation
import HealthKit

/// Lê do app Saúde o que `WorkoutDetailMath` precisa para montar o detalhe de um treino feito.
///
/// Como o relógio grava um treino personalizado (conferido em 19/11/2026 em 17 treinos de um Apple Watch, com
/// `HealthStore.exportWorkoutStructure`; a Apple não documenta):
/// - cada etapa executada vira uma atividade do treino (`HKWorkout.workoutActivities`), na ordem, com o caminho da
///   etapa no plano em `WOIntervalStepKeyPath` ("bloco.repetição.etapa"; o aquecimento é o bloco 0) e a subida
///   medida pelo barômetro em `HKMetadataKeyElevationAscended`;
/// - os eventos de segmento (`.segment`) são as parciais automáticas por km e por milha, não as etapas;
/// - não há evento de volta (`.lap`); pausas vêm como `.pause`/`.resume`;
/// - o total de subida gravado no treino (`HKMetadataKeyElevationAscended` do treino) vem incompleto quando há mais
///   de uma etapa: vale a soma das atividades.
/// Treino livre, gravado pelo iPhone ou por outro app traz uma atividade só: aí as etapas são reconstruídas pelas
/// metas.
enum WorkoutDetailLoader {
    static func input(for workout: HKWorkout, spec: WorkoutSpec?, store: HKHealthStore, maxHeartRate: Double) async -> WorkoutDetailMath.Input {
        var input = WorkoutDetailMath.Input(elapsed: workout.endDate.timeIntervalSince(workout.startDate))
        input.isRun = workout.workoutActivityType == .running
        input.indoor = (workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool) ?? false
        input.maxHeartRate = maxHeartRate

        let bpm = HKUnit.count().unitDivided(by: .minute())
        let heartStats = workout.statistics(for: HKQuantityType(.heartRate))
        input.averageHeartRate = heartStats?.averageQuantity()?.doubleValue(for: bpm)
        input.topHeartRate = heartStats?.maximumQuantity()?.doubleValue(for: bpm)
        input.kcal = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        let meta = workout.metadata ?? [:]
        input.temperature = (meta[HKMetadataKeyWeatherTemperature] as? HKQuantity)?.doubleValue(for: .degreeCelsius())
        if let humidity = (meta[HKMetadataKeyWeatherHumidity] as? HKQuantity)?.doubleValue(for: .percent()) {
            // O relógio grava ora como fração (0,65), ora como número inteiro (65).
            input.humidity = humidity <= 1 ? humidity * 100 : humidity
        }
        input.heart = await samples(.heartRate, unit: bpm, workout, store)
        guard input.isRun else { return input }

        input.totalMeters = workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter())
        input.ascentMeta = (meta[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter())
        input.distance = await samples(.distanceWalkingRunning, unit: .meter(), workout, store)
        input.power = await samples(.runningPower, unit: .watt(), workout, store)
        input.steps = await samples(.stepCount, unit: .count(), workout, store)
        input.pauses = WorkoutAnalysis.pauseIntervals(of: workout).map { offsets($0, workout) }

        if !input.indoor {
            // Do percurso só saem daqui a altitude e a velocidade de cada ponto: as coordenadas ficam no iPhone.
            let all = await RouteLoader.load(workout, store: store, maxAccuracy: .infinity)
            input.route = all.filter { $0.verticalAccuracy >= 0 && $0.horizontalAccuracy <= 50 }.map {
                WorkoutDetailMath.RoutePoint(t: $0.timestamp.timeIntervalSince(workout.startDate), altitude: $0.altitude, speed: $0.speed)
            }
            input.gpsSpikes = spikes(all)
        }

        let activities = workout.workoutActivities.sorted { $0.startDate < $1.startDate }
        input.markers = [activities.map {
            offsets(DateInterval(start: $0.startDate, end: max($0.endDate ?? workout.endDate, $0.startDate)), workout)
        }]
        input.markerAscent = activities.map { ($0.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter()) }

        if let spec { input.plan = plan(for: spec) }
        return input
    }

    /// As etapas do plano na ordem em que o relógio executa, com as repetições desdobradas.
    static func plan(for spec: WorkoutSpec) -> [WorkoutDetailMath.PlanStep] {
        func step(_ s: StepSpec, rep: Int? = nil, reps: Int? = nil) -> WorkoutDetailMath.PlanStep {
            let goal: WorkoutDetailMath.Goal
            switch s.goal {
            case .open: goal = .open
            case .distance(let meters): goal = .distance(meters)
            case .time(let seconds): goal = .time(seconds)
            }
            return .init(kind: WireCodes.stepKind(s.kind), goal: goal, paceFast: s.pace?.fastSecondsPerKm,
                         paceSlow: s.pace?.slowSecondsPerKm, rep: rep, reps: reps, pieceMeters: WorkoutBuilder.kmPieces(s))
        }
        var result: [WorkoutDetailMath.PlanStep] = []
        if let warmup = spec.warmup { result.append(step(warmup)) }
        for block in spec.blocks {
            let total = max(1, block.iterations)
            for rep in 1...total {
                for s in block.steps { result.append(step(s, rep: total > 1 ? rep : nil, reps: total > 1 ? total : nil)) }
            }
        }
        if let cooldown = spec.cooldown { result.append(step(cooldown)) }
        return result
    }

    /// Texto curto e estável do plano: se ele mudar, o detalhe é recalculado e reenviado.
    static func planSignature(_ spec: WorkoutSpec?) -> String {
        guard let spec else { return "-" }
        let text = plan(for: spec).map { "\($0.kind)|\($0.goal)|\($0.paceFast ?? 0)|\($0.paceSlow ?? 0)" }.joined(separator: ";")
        // FNV-1a de 64 bits: o `hashValue` do Swift muda a cada abertura do app.
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(hash, radix: 16)
    }

    /// Saltos do GPS: deslocamento em linha reta, numa janela de 2 a 6 s, que daria mais de 8 m/s (29 km/h). Olha
    /// todos os pontos, inclusive os de precisão ruim, que é onde os saltos acontecem (dentro de um prédio, por exemplo).
    private static func spikes(_ locations: [CLLocation]) -> [Double] {
        var found: [Double] = []
        var lastSpike = -Double.infinity
        guard locations.count > 3 else { return [] }
        for i in 3..<locations.count {
            let a = locations[i - 3], b = locations[i]
            let seconds = b.timestamp.timeIntervalSince(a.timestamp)
            guard seconds >= 2, seconds <= 6 else { continue }
            let speed = b.distance(from: a) / seconds
            // Um salto aparece em várias janelas seguidas: conta uma vez a cada 10 s.
            if speed > WorkoutDetailMath.spikeSpeed, b.timestamp.timeIntervalSinceReferenceDate - lastSpike > 10 {
                found.append(speed)
                lastSpike = b.timestamp.timeIntervalSinceReferenceDate
            }
        }
        return found
    }

    private static func offsets(_ interval: DateInterval, _ workout: HKWorkout) -> ClosedRange<Double> {
        let a = interval.start.timeIntervalSince(workout.startDate), b = interval.end.timeIntervalSince(workout.startDate)
        return a...max(a, b)
    }

    /// Amostras do treino. Primeiro as que o relógio associou ao próprio treino (não mistura outras fontes); se o
    /// treino não traz associação (gravado por outro app), as do aparelho que gravou, no horário do treino.
    private static func samples(_ id: HKQuantityTypeIdentifier, unit: HKUnit, _ workout: HKWorkout,
                                _ store: HKHealthStore) async -> [WorkoutDetailMath.Sample] {
        let type = HKQuantityType(id)
        let period = HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate)
        let predicates: [NSPredicate] = [
            HKQuery.predicateForObjects(from: workout),
            NSCompoundPredicate(andPredicateWithSubpredicates: [period, HKQuery.predicateForObjects(from: [workout.sourceRevision.source])]),
        ] + (id == .heartRate ? [period] : [])
        for predicate in predicates {
            let descriptor = HKSampleQueryDescriptor(predicates: [.quantitySample(type: type, predicate: predicate)],
                                                     sortDescriptors: [SortDescriptor(\.startDate)])
            guard let found = try? await descriptor.result(for: store), !found.isEmpty else { continue }
            return found.map {
                WorkoutDetailMath.Sample(start: $0.startDate.timeIntervalSince(workout.startDate),
                                         end: $0.endDate.timeIntervalSince(workout.startDate),
                                         value: $0.quantity.doubleValue(for: unit))
            }
        }
        return []
    }
}
