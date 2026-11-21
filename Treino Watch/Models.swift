import Foundation

/// Tipo de etapa, na mesma linguagem do app Exercício.
/// O valor em português é o que fica gravado (calendário, nuvem, planilha): não muda com o idioma. Na tela, use `label`.
enum StepKind: String, Codable {
    case warmup = "Aquecimento"
    case work = "Esforço"
    case recovery = "Recuperação"
    case cooldown = "Desaquecimento"
}

/// Modalidade do treino.
enum ActivityKind: String, Codable {
    case running = "Corrida"
    case strength = "Musculação"
    /// Descanso programado: o dia de folga é parte do plano (não vai ao relógio nem conta como treino).
    /// Dia sem nada continua sendo só "sem treino programado".
    case rest = "Descanso"
}

extension StepKind {
    var label: String {
        switch self {
        case .warmup: return String(localized: "Aquecimento")
        case .work: return String(localized: "Esforço")
        case .recovery: return String(localized: "Recuperação")
        case .cooldown: return String(localized: "Desaquecimento")
        }
    }
}

extension ActivityKind {
    var label: String {
        switch self {
        case .running: return String(localized: "Corrida")
        case .strength: return String(localized: "Musculação")
        case .rest: return String(localized: "Descanso")
        }
    }
}

/// Meta de uma etapa: distância, tempo ou livre.
enum GoalSpec: Equatable, Codable {
    case open
    case distance(meters: Double)
    case time(seconds: Double)
}

/// Faixa de ritmo em segundos por km. Um dos lados pode ficar vazio.
struct PaceRange: Equatable, Codable {
    var fastSecondsPerKm: Double?
    var slowSecondsPerKm: Double?
}

struct StepSpec: Identifiable, Codable {
    var id = UUID()
    var kind: StepKind
    var goal: GoalSpec
    var pace: PaceRange?
    var blockKey: String?
    var repetitions: Int
    var sourceRow: Int
}

struct BlockSpec: Identifiable, Codable {
    var id = UUID()
    var key: String?
    var steps: [StepSpec]
    var iterations: Int
}

struct WorkoutSpec: Identifiable, Codable {
    var id = UUID()
    var name: String
    var date: DateComponents?
    var activity: ActivityKind = .running
    var notes: String? = nil
    /// Corrida na esteira. Vazio = ao ar livre (assim treinos antigos continuam valendo).
    var indoor: Bool? = nil
    var warmup: StepSpec?
    var blocks: [BlockSpec] = []
    var cooldown: StepSpec?

    var isIndoor: Bool { activity == .running && indoor == true }
    /// Dia de descanso programado (sem etapas; não vai ao relógio).
    var isRest: Bool { activity == .rest }

    /// Data completa (6:00 quando a planilha não tem hora), se houver data.
    var fullDate: Date? {
        guard var c = date, c.year != nil, c.month != nil, c.day != nil else { return nil }
        if c.hour == nil {
            c.hour = 6
            c.minute = 0
        }
        return Calendar.current.date(from: c)
    }

    /// Distância total somando as metas de distância (repetições incluídas).
    var totalMeters: Double {
        func meters(_ s: StepSpec?) -> Double {
            if case .distance(let m)? = s?.goal { return m }
            return 0
        }
        let blocksTotal = blocks.reduce(0.0) { sum, block in
            sum + block.steps.reduce(0.0) { $0 + meters($1) } * Double(block.iterations)
        }
        return meters(warmup) + blocksTotal + meters(cooldown)
    }

    var stepCount: Int {
        (warmup == nil ? 0 : 1) + (cooldown == nil ? 0 : 1)
            + blocks.reduce(0) { $0 + $1.steps.count * $1.iterations }
    }

    /// Tempo estimado pelas etapas com distância e ritmo (média entre os limites, ou o limite + 15 s).
    var estimatedDuration: TimeInterval? {
        func seconds(_ s: StepSpec?) -> TimeInterval {
            guard let s, case .distance(let m) = s.goal else {
                if let s, case .time(let t) = s.goal { return t }
                return 0
            }
            let pace: Double
            switch (s.pace?.fastSecondsPerKm, s.pace?.slowSecondsPerKm) {
            case let (f?, sl?): pace = (f + sl) / 2
            case let (f?, nil): pace = f + 15
            case let (nil, sl?): pace = sl - 15
            default: pace = 390
            }
            return m / 1000 * pace
        }
        let blocksTotal = blocks.reduce(0.0) { sum, b in
            sum + b.steps.reduce(0.0) { $0 + seconds($1) } * Double(b.iterations)
        }
        let total = seconds(warmup) + blocksTotal + seconds(cooldown)
        return total > 0 ? total : nil
    }

    /// Duração do evento no Calendário: a estimativa arredondada para 5 min (30 min a 5 h); sem estimativa, 1 h.
    var calendarDuration: TimeInterval {
        guard activity == .running, let estimate = estimatedDuration else { return 3600 }
        let rounded = (estimate / 300).rounded(.up) * 300
        return min(max(rounded, 1800), 5 * 3600)
    }
}

struct ParseIssue: Identifiable {
    let id = UUID()
    let row: Int?
    let message: String
}

struct ParseResult {
    var workouts: [WorkoutSpec]
    var issues: [ParseIssue]
}
