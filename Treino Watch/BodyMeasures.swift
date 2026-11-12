import Foundation

/// Medidas do corpo lidas do app Saúde (só leitura). Tudo é opcional: cada pessoa registra o que quer.
struct BodyMeasures: Equatable {
    var age: Int?
    /// "masculino" ou "feminino", como está no app Saúde; nil quando não informado.
    var sex: String?
    var heightMeters: Double?
    var weightKg: Double?
    var weightDate: Date?
    /// 0–100.
    var fatPercent: Double?
    var leanKg: Double?

    var isEmpty: Bool {
        age == nil && sex == nil && heightMeters == nil && weightKg == nil && fatPercent == nil && leanKg == nil
    }

    var bmi: Double? {
        guard let weightKg, let heightMeters, heightMeters > 0.5 else { return nil }
        return weightKg / (heightMeters * heightMeters)
    }

    /// Massa magra como parte do peso (0–100). Sem a medida direta, sai do percentual de gordura.
    var leanPercent: Double? {
        if let leanKg, let weightKg, weightKg > 0 { return min(100, leanKg / weightKg * 100) }
        if let fatPercent { return 100 - fatPercent }
        return nil
    }

    /// Texto que vai para o servidor (campo `corpo_saude`). É dado, não tela: sempre em português, kg e metros.
    var summary: String? {
        guard !isEmpty else { return nil }
        func number(_ value: Double, _ digits: Int = 1) -> String {
            String(format: "%.\(digits)f", value).replacingOccurrences(of: ".", with: ",")
        }
        var parts: [String] = []
        if let age { parts.append("Idade: \(age) anos") }
        if let sex { parts.append("Sexo: \(sex)") }
        if let heightMeters { parts.append("Altura: \(number(heightMeters, 2)) m") }
        if let weightKg {
            let when = weightDate.map { " (medido em \(Fmt.fixed($0, "MM/yyyy")))" } ?? ""
            parts.append("Peso: \(number(weightKg)) kg" + when)
        }
        if let bmi { parts.append("IMC: \(number(bmi))") }
        if let fatPercent { parts.append("Gordura corporal: \(number(fatPercent))%") }
        if let leanKg {
            let share = leanPercent.map { " (\(Int($0.rounded()))% do peso)" } ?? ""
            parts.append("Massa magra: \(number(leanKg)) kg" + share)
        } else if let leanPercent, fatPercent != nil {
            parts.append("Massa magra estimada: \(Int(leanPercent.rounded()))% do peso")
        }
        return parts.joined(separator: ". ") + "."
    }
}
