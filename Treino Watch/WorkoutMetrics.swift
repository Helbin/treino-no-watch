import Foundation
import HealthKit

/// Métricas completas de um treino feito, lidas do app Saúde sob demanda (ao abrir o treino).
/// Cada campo é opcional: só aparece o que o relógio registrou e a pessoa liberou.
struct WorkoutMetrics {
    var activeKcal: Double?
    var maxHeartRate: Double?
    var minHeartRate: Double?
    /// Passos por minuto.
    var cadence: Double?
    /// Watts.
    var power: Double?
    /// Metros.
    var strideLength: Double?
    /// Centímetros.
    var verticalOscillation: Double?
    /// Milissegundos.
    var groundContactTime: Double?
    /// Metros.
    var elevationGain: Double?
    /// Graus Celsius.
    var temperature: Double?
    /// 0 a 100.
    var humidity: Double?
    var isIndoor: Bool?

    /// Pares (rótulo, valor) prontos para a tela, só com o que existe.
    var items: [(label: String, value: String)] {
        var list: [(String, String)] = []
        func int(_ v: Double) -> String { String(Int(v.rounded())) }
        if let v = activeKcal, v > 0 { list.append((String(localized: "Calorias"), "\(int(v)) kcal")) }
        if let v = maxHeartRate { list.append((String(localized: "FC máxima"), "\(int(v)) bpm")) }
        if let v = minHeartRate { list.append((String(localized: "FC mínima"), "\(int(v)) bpm")) }
        if let v = cadence, v > 0 { list.append((String(localized: "Cadência"), String(localized: "\(int(v)) ppm"))) }
        if let v = power, v > 0 { list.append((String(localized: "Potência"), "\(int(v)) W")) }
        if let v = strideLength, v > 0 {
            list.append((String(localized: "Passada"), String(format: "%.2f m", locale: Fmt.locale, v)))
        }
        if let v = verticalOscillation, v > 0 {
            list.append((String(localized: "Oscilação vertical"), String(format: "%.1f cm", locale: Fmt.locale, v)))
        }
        if let v = groundContactTime, v > 0 { list.append((String(localized: "Contato com o solo"), "\(int(v)) ms")) }
        if let v = elevationGain {
            list.append((String(localized: "Ganho de elevação"), UnitSystem.isImperial ? "\(int(v * 3.28084)) ft" : "\(int(v)) m"))
        }
        if let v = temperature {
            list.append((String(localized: "Temperatura"), UnitSystem.usesFahrenheit ? "\(int(v * 9 / 5 + 32)) °F" : "\(int(v)) °C"))
        }
        if let v = humidity { list.append((String(localized: "Umidade"), "\(int(v))%")) }
        if isIndoor == true { list.append((String(localized: "Local"), String(localized: "Indoor"))) }
        return list
    }

    static func load(_ workout: HKWorkout, store: HKHealthStore) async -> WorkoutMetrics {
        var m = WorkoutMetrics()
        let bpm = HKUnit.count().unitDivided(by: .minute())

        m.activeKcal = await sum(.activeEnergyBurned, unit: .kilocalorie(), workout, store)

        let heart = workout.statistics(for: HKQuantityType(.heartRate))
        m.maxHeartRate = heart?.maximumQuantity()?.doubleValue(for: bpm)
        m.minHeartRate = heart?.minimumQuantity()?.doubleValue(for: bpm)
        if heart == nil, let period = await periodHeartRate(workout, store: store) {
            m.maxHeartRate = period.max
            m.minHeartRate = period.min
        }

        if workout.workoutActivityType == .running || workout.workoutActivityType == .walking
            || workout.workoutActivityType == .hiking {
            if let steps = await sum(.stepCount, unit: .count(), workout, store), workout.duration > 60 {
                m.cadence = steps / (workout.duration / 60)
            }
        }
        if workout.workoutActivityType == .running {
            m.power = await average(.runningPower, unit: .watt(), workout, store)
            m.strideLength = await average(.runningStrideLength, unit: .meter(), workout, store)
            m.verticalOscillation = await average(.runningVerticalOscillation,
                                                  unit: .meterUnit(with: .centi), workout, store)
            m.groundContactTime = await average(.runningGroundContactTime,
                                                unit: .secondUnit(with: .milli), workout, store)
        }

        let meta = workout.metadata ?? [:]
        if let q = meta[HKMetadataKeyElevationAscended] as? HKQuantity {
            m.elevationGain = q.doubleValue(for: .meter())
        }
        if let q = meta[HKMetadataKeyWeatherTemperature] as? HKQuantity {
            m.temperature = q.doubleValue(for: .degreeCelsius())
        }
        if let q = meta[HKMetadataKeyWeatherHumidity] as? HKQuantity {
            // O relógio grava ora como fração (0,65), ora como número inteiro (65).
            let v = q.doubleValue(for: .percent())
            m.humidity = v <= 1 ? v * 100 : v
        }
        m.isIndoor = meta[HKMetadataKeyIndoorWorkout] as? Bool
        return m
    }

    // MARK: - Consultas

    /// FC do período do treino, de qualquer fonte, para treinos sem FC própria (gravados pelo iPhone com o Apple Watch
    /// ou um fone medindo junto). Só vale com leituras frequentes (uma a cada 30 s em média): as leituras soltas que o
    /// relógio faz ao longo do dia não descrevem o treino.
    static func periodHeartRate(_ workout: HKWorkout, store: HKHealthStore) async -> (average: Double, max: Double, min: Double)? {
        let period = HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.heartRate), predicate: period)],
            sortDescriptors: []
        )
        guard let samples = try? await descriptor.result(for: store),
              samples.count >= max(3, Int(workout.duration / 30)) else { return nil }
        let bpm = HKUnit.count().unitDivided(by: .minute())
        let values = samples.map { $0.quantity.doubleValue(for: bpm) }
        return (values.reduce(0, +) / Double(values.count), values.max() ?? 0, values.min() ?? 0)
    }

    /// Total no treino: usa o que já vem no treino; senão consulta as amostras do período.
    private static func sum(_ id: HKQuantityTypeIdentifier, unit: HKUnit,
                            _ workout: HKWorkout, _ store: HKHealthStore) async -> Double? {
        let type = HKQuantityType(id)
        if let q = workout.statistics(for: type)?.sumQuantity() { return q.doubleValue(for: unit) }
        return await query(type, options: .cumulativeSum, workout, store)?.sumQuantity()?.doubleValue(for: unit)
    }

    /// Média no treino: usa o que já vem no treino; senão consulta as amostras do período.
    private static func average(_ id: HKQuantityTypeIdentifier, unit: HKUnit,
                                _ workout: HKWorkout, _ store: HKHealthStore) async -> Double? {
        let type = HKQuantityType(id)
        if let q = workout.statistics(for: type)?.averageQuantity() { return q.doubleValue(for: unit) }
        return await query(type, options: .discreteAverage, workout, store)?.averageQuantity()?.doubleValue(for: unit)
    }

    private static func query(_ type: HKQuantityType, options: HKStatisticsOptions,
                              _ workout: HKWorkout, _ store: HKHealthStore) async -> HKStatistics? {
        let period = HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate,
                                                 options: .strictStartDate)
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: type, predicate: period),
            options: options
        )
        // Sem permissão ou sem amostras: o campo simplesmente não aparece.
        return try? await descriptor.result(for: store)
    }
}
