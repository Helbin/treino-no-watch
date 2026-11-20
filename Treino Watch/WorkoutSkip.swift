import Foundation

/// Motivo de "não vou fazer este treino". O valor é o código que vai ao servidor (`skip.reasonCode`).
enum SkipReason: String, Codable, CaseIterable, Identifiable {
    case tired = "TIRED"
    case pain = "PAIN_OR_INJURY"
    case sick = "SICK"
    case noTime = "NO_TIME"
    case weather = "WEATHER"
    case travel = "TRAVEL"
    case other = "OTHER"

    var id: String { rawValue }

    /// Código desconhecido (servidor mais novo) vira "outro motivo".
    init(wire: String) { self = SkipReason(rawValue: wire.uppercased()) ?? .other }

    var label: String {
        switch self {
        case .tired: return String(localized: "Cansaço")
        case .pain: return String(localized: "Dor ou lesão")
        case .sick: return String(localized: "Doença")
        case .noTime: return String(localized: "Falta de tempo")
        case .weather: return String(localized: "Clima")
        case .travel: return String(localized: "Viagem")
        case .other: return String(localized: "Outro motivo")
        }
    }

    var icon: String {
        switch self {
        case .tired: return "battery.25percent"
        case .pain: return "bandage"
        case .sick: return "thermometer.medium"
        case .noTime: return "clock"
        case .weather: return "cloud.rain"
        case .travel: return "airplane"
        case .other: return "ellipsis.circle"
        }
    }
}

/// A pessoa disse que não vai fazer um treino. Vale para o treino no dia em que foi marcado (`day`): se o treino
/// muda de dia (a pessoa move, o treinador remarca), ele volta a valer.
struct WorkoutSkip: Codable, Equatable {
    var reason: SkipReason
    var note: String
    /// Dia do treino quando foi pulado, "AAAA-MM-DD".
    var day: String
    var at: Date
    /// Já foi para o servidor.
    var synced = false
}

enum SkipRules {
    static let maxNote = 280

    /// "AAAA-MM-DD" da data do treino (nil para treino sem data).
    static func day(_ date: DateComponents?) -> String? {
        guard let y = date?.year, let m = date?.month, let d = date?.day else { return nil }
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    static func cleanNote(_ text: String) -> String {
        let joined = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(joined.prefix(maxNote))
    }

    /// O "não vou fazer" continua valendo: o treino ainda está no mesmo dia.
    static func isActive(_ skip: WorkoutSkip?, workoutDay: String?) -> Bool {
        guard let skip, let workoutDay else { return false }
        return skip.day == workoutDay
    }

    /// O que guardar quando chega do servidor um treino com (ou sem) `skip`.
    /// O aparelho manda: só adota o do servidor quando o treino acabou de chegar aqui (aparelho novo ou
    /// reinstalado) e não há nada marcado localmente.
    static func merged(local: WorkoutSkip?, serverReason: String?, serverNote: String?, workoutDay: String?,
                       isNewHere: Bool, now: Date) -> WorkoutSkip? {
        if let local { return local }
        guard isNewHere, let serverReason, let workoutDay else { return nil }
        return WorkoutSkip(reason: SkipReason(wire: serverReason), note: cleanNote(serverNote ?? ""), day: workoutDay,
                           at: now, synced: true)
    }
}
