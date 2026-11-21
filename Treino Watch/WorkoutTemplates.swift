import Foundation

/// Modelos para começar um treino novo rápido. Ritmos-padrão = zonas do plano do usuário
/// (leve 6:15–6:50, longão 6:05+, limiar 5:05–5:15, intervalado 4:50–5:00).
enum WorkoutTemplate: String, CaseIterable, Identifiable {
    case easy = "Corrida leve"
    case intervals = "Intervalado"
    case threshold = "Limiar"
    case progressive = "Progressivo"
    case longRun = "Longão"
    case strength = "Musculação"
    case rest = "Descanso"
    case blank = "Em branco"

    static let easyPaceKey = "ritmoLevePadrao"

    /// Limite rápido do ritmo leve para etapas novas (s/km): o da pessoa, quando o app Saúde já deu para calcular
    /// (`AutoProfile`), ou 6:15/km.
    static var defaultEasyPace: Double {
        let saved = UserDefaults.standard.double(forKey: easyPaceKey)
        return saved >= 180 && saved <= 720 ? saved : 375
    }

    var id: String { rawValue }

    var label: String {
        switch self {
        case .easy: return String(localized: "Corrida leve")
        case .intervals: return String(localized: "Intervalado")
        case .threshold: return String(localized: "Limiar")
        case .progressive: return String(localized: "Progressivo")
        case .longRun: return String(localized: "Longão")
        case .strength: return String(localized: "Musculação")
        case .rest: return String(localized: "Descanso")
        case .blank: return String(localized: "Em branco")
        }
    }

    var icon: String {
        switch self {
        case .easy: return "figure.run"
        case .intervals: return "bolt.fill"
        case .threshold: return "speedometer"
        case .progressive: return "chart.line.uptrend.xyaxis"
        case .longRun: return "road.lanes"
        case .strength: return "dumbbell.fill"
        case .rest: return "bed.double.fill"
        case .blank: return "square.dashed"
        }
    }

    /// Cria o treino do modelo no dia indicado (sem hora).
    func make(on day: Date?) -> WorkoutSpec {
        var spec: WorkoutSpec
        switch self {
        case .easy:
            spec = WorkoutSpec(name: String(localized: "Leve 8 km"))
            spec.blocks = [Self.block([Self.work(.distance(meters: 8000), fast: Self.defaultEasyPace)])]
        case .intervals:
            spec = WorkoutSpec(name: "6 × 400 m")
            spec.warmup = Self.step(.warmup, .distance(meters: 1500), fast: Self.defaultEasyPace)
            spec.blocks = [Self.block([
                Self.work(.distance(meters: 400), fast: 290, slow: 300),
                Self.step(.recovery, .time(seconds: 90)),
            ], times: 6)]
            spec.cooldown = Self.step(.cooldown, .distance(meters: 1000), fast: Self.defaultEasyPace)
        case .threshold:
            spec = WorkoutSpec(name: String(localized: "Limiar 3 × 2 km"))
            spec.warmup = Self.step(.warmup, .distance(meters: 2000), fast: Self.defaultEasyPace)
            spec.blocks = [Self.block([
                Self.work(.distance(meters: 2000), fast: 305, slow: 315),
                Self.step(.recovery, .time(seconds: 120)),
            ], times: 3)]
            spec.cooldown = Self.step(.cooldown, .distance(meters: 1000), fast: Self.defaultEasyPace)
        case .progressive:
            spec = WorkoutSpec(name: String(localized: "Progressivo 12 km"))
            spec.blocks = [
                Self.block([Self.work(.distance(meters: 4000), fast: Self.defaultEasyPace)]),
                Self.block([Self.work(.distance(meters: 4000), fast: 355)]),
                Self.block([Self.work(.distance(meters: 4000), fast: 340)]),
            ]
        case .longRun:
            spec = WorkoutSpec(name: String(localized: "Longão 16 km"))
            spec.blocks = [Self.block([Self.work(.distance(meters: 16000), fast: 365)])]
        case .strength:
            spec = WorkoutSpec(name: String(localized: "Musculação"))
            spec.activity = .strength
            spec.blocks = [Self.block([Self.work(.open)])]
        case .rest:
            spec = WorkoutSpec(name: String(localized: "Descanso"))
            spec.activity = .rest
        case .blank:
            spec = WorkoutSpec(name: "")
            spec.blocks = [Self.block([Self.work(.distance(meters: 5000))])]
        }
        if let day {
            spec.date = Calendar.current.dateComponents([.year, .month, .day], from: day)
        }
        return spec
    }

    static func step(_ kind: StepKind, _ goal: GoalSpec, fast: Double? = nil, slow: Double? = nil) -> StepSpec {
        let pace: PaceRange? = (fast == nil && slow == nil) ? nil : PaceRange(fastSecondsPerKm: fast, slowSecondsPerKm: slow)
        return StepSpec(kind: kind, goal: goal, pace: pace, blockKey: nil, repetitions: 1, sourceRow: 0)
    }

    static func work(_ goal: GoalSpec, fast: Double? = nil, slow: Double? = nil) -> StepSpec {
        step(.work, goal, fast: fast, slow: slow)
    }

    static func block(_ steps: [StepSpec], times: Int = 1) -> BlockSpec {
        BlockSpec(key: nil, steps: steps, iterations: times)
    }
}
