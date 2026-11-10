import Foundation

/// Padrão de medida do app. "Automático" segue a região configurada no iPhone.
/// Por dentro tudo continua em metros e segundos por km (calendário, nuvem, planilha, relógio);
/// só o que aparece na tela e o que a pessoa digita no editor muda.
enum UnitSystem: String, CaseIterable, Identifiable {
    case automatic = "auto"
    case metric = "metrico"
    case imperial = "imperial"

    static let key = "unidades"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .automatic: return String(localized: "Automático (iPhone)")
        case .metric: return String(localized: "Quilômetros")
        case .imperial: return String(localized: "Milhas")
        }
    }

    static var setting: UnitSystem {
        UnitSystem(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .automatic
    }

    /// Milhas em uso (escolha da pessoa ou, no automático, região que não usa o sistema métrico).
    static var isImperial: Bool {
        switch setting {
        case .metric: return false
        case .imperial: return true
        case .automatic: return Locale.current.measurementSystem != .metric
        }
    }

    /// Metros em uma unidade de distância (km ou milha).
    static var metersPerUnit: Double { isImperial ? 1609.344 : 1000 }

    static var distanceSymbol: String { isImperial ? "mi" : "km" }

    /// Fator para passar de segundos por km para segundos por unidade.
    static var paceFactor: Double { metersPerUnit / 1000 }

    static var usesFahrenheit: Bool {
        switch setting {
        case .metric: return false
        case .imperial: return true
        case .automatic: return Locale.current.measurementSystem == .us
        }
    }
}
