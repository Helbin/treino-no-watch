import Foundation

/// Um par de tênis de corrida. Fica na conta (servidor) e, sem conta, só no iPhone.
struct Shoe: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var brand = ""
    /// Primeiro uso, "AAAA-MM-DD". Corridas antes dessa data não entram sozinhas neste par.
    var startedOn: String?
    /// Quilômetros que o par já tinha ao ser cadastrado.
    var initialKm: Double = 0
    /// Quando avisar que está na hora de trocar (nil = sem aviso).
    var limitKm: Double? = ShoeMath.defaultLimitKm
    /// As corridas novas entram neste par.
    var isDefault = false
    var retired = false
    /// Total que estava no servidor da última vez (para quando o app Saúde não tem mais as corridas antigas).
    var serverUsedKm: Double = 0
    /// Mudou no aparelho e ainda não subiu.
    var dirty = true
}

/// Uma corrida, só com o que o controle de tênis precisa.
struct ShoeRun: Equatable {
    let id: String
    /// "AAAA-MM-DD"
    let day: String
    let km: Double
}

enum ShoeMath {
    static let defaultLimitKm: Double = 700
    /// A partir desta fração do limite o app avisa que a troca está perto.
    static let nearFraction = 0.85

    enum Wear: Equatable { case fine, near, over }

    /// Quilômetros do par: o que ele já tinha mais as corridas ligadas a ele. `known` são os km de cada corrida
    /// (do app Saúde ou guardados no aparelho). Se faltar o km de alguma corrida ligada (aparelho novo, corrida
    /// antiga que o app Saúde não entrega mais), vale o maior entre a conta e o total que estava no servidor.
    static func usedKm(_ shoe: Shoe, assignments: [String: UUID], known: [String: Double]) -> Double {
        var total = shoe.initialKm
        var missing = false
        for (activity, shoeID) in assignments where shoeID == shoe.id {
            if let km = known[activity] { total += km } else { missing = true }
        }
        let rounded = (total * 100).rounded() / 100
        return missing ? max(rounded, shoe.serverUsedKm) : rounded
    }

    static func wear(usedKm: Double, limitKm: Double?) -> Wear {
        guard let limitKm, limitKm > 0 else { return .fine }
        if usedKm >= limitKm { return .over }
        return usedKm >= limitKm * nearFraction ? .near : .fine
    }

    /// Fração do limite já usada, de 0 a 1 (nil sem limite).
    static func fraction(usedKm: Double, limitKm: Double?) -> Double? {
        guard let limitKm, limitKm > 0 else { return nil }
        return min(1, max(0, usedKm / limitKm))
    }

    /// Corridas que entram sozinhas no par padrão: as que ainda não têm par, que a pessoa não marcou como
    /// "sem tênis" e que aconteceram a partir do primeiro uso do par (sem data de primeiro uso, só as de `today`
    /// em diante, para um par recém-cadastrado não engolir o histórico inteiro).
    static func autoAssign(runs: [ShoeRun], assignments: [String: UUID], none: Set<String>, defaultShoe: Shoe?,
                           today: String) -> [String: UUID] {
        guard let shoe = defaultShoe, !shoe.retired else { return [:] }
        let from = shoe.startedOn ?? today
        var out: [String: UUID] = [:]
        for run in runs where assignments[run.id] == nil && !none.contains(run.id) && run.day >= from {
            out[run.id] = shoe.id
        }
        return out
    }

    /// Só um par é o padrão, e par aposentado nunca é.
    static func normalized(_ shoes: [Shoe], preferring id: UUID? = nil) -> [Shoe] {
        var out = shoes
        for i in out.indices where out[i].retired && out[i].isDefault {
            out[i].isDefault = false
            out[i].dirty = true
        }
        let defaults = out.indices.filter { out[$0].isDefault }
        guard defaults.count > 1 else { return out }
        let keep = defaults.first { out[$0].id == id } ?? defaults[0]
        for i in defaults where i != keep {
            out[i].isDefault = false
            out[i].dirty = true
        }
        return out
    }
}

// MARK: - Servidor

struct RemoteShoe: Codable {
    let id: String
    let name: String
    var brand: String? = nil
    var startedOn: String? = nil
    let initialKm: Double
    var limitKm: Double? = nil
    let usedKm: Double
    let isDefault: Bool
    var retiredAt: String? = nil
}

struct RemoteShoeAssignment: Codable {
    let activityId: String
    let shoeId: String
}

struct RemoteShoes: Codable {
    let shoes: [RemoteShoe]
    let assignments: [RemoteShoeAssignment]
}
