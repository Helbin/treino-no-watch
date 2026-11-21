import Foundation

/// Formato JSON trocado com o servidor (conector do Claude e links de compartilhamento).
/// Usa os mesmos textos da planilha ("4 km", "5:35"), e a conversão para treinos passa
/// pelo PlanParser, então as regras de validação são as mesmas da planilha.
struct TreinoDTO: Codable {
    struct Etapa: Codable {
        var tipo: String             // aquecimento | esforco | recuperacao | desaquecimento
        var meta: String?            // "4 km", "400 m", "90 s", "10 min", "aberto"
        var ritmoRapido: String?     // "5:35"
        var ritmoLento: String?
        var bloco: String?
        var repeticoes: Int?

        enum CodingKeys: String, CodingKey {
            case tipo, meta, bloco, repeticoes
            case ritmoRapido = "ritmo_rapido"
            case ritmoLento = "ritmo_lento"
        }

        init(tipo: String, meta: String?, ritmoRapido: String?, ritmoLento: String?, bloco: String?, repeticoes: Int?) {
            self.tipo = tipo
            self.meta = meta
            self.ritmoRapido = ritmoRapido
            self.ritmoLento = ritmoLento
            self.bloco = bloco
            self.repeticoes = repeticoes
        }

        /// Tolerante: aceita bloco e repetições como número ou texto.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tipo = (try? c.decode(String.self, forKey: .tipo)) ?? "esforco"
            meta = try? c.decodeIfPresent(String.self, forKey: .meta)
            ritmoRapido = try? c.decodeIfPresent(String.self, forKey: .ritmoRapido)
            ritmoLento = try? c.decodeIfPresent(String.self, forKey: .ritmoLento)
            if let text = try? c.decode(String.self, forKey: .bloco) {
                bloco = text
            } else if let number = try? c.decode(Int.self, forKey: .bloco) {
                bloco = String(number)
            } else {
                bloco = nil
            }
            if let number = try? c.decode(Int.self, forKey: .repeticoes) {
                repeticoes = number
            } else if let text = try? c.decode(String.self, forKey: .repeticoes) {
                repeticoes = Int(text)
            } else {
                repeticoes = nil
            }
        }
    }

    var nome: String
    var data: String?        // "2026-11-10"
    var hora: String?        // "06:55"
    var atividade: String?   // corrida | musculacao | descanso
    var notas: String?
    var local: String?       // rua | esteira (vazio = rua)
    var etapas: [Etapa]?

    static let header = ["Treino", "Data", "Hora", "Atividade", "Etapa", "Meta",
                         "Ritmo rápido (min/km)", "Ritmo lento (min/km)", "Bloco", "Repetições", "Observações"]

    /// Linhas no formato da planilha (com cabeçalho), prontas para o PlanParser ou para virar .csv.
    static func rows(_ treinos: [TreinoDTO], brazilianDates: Bool = false) -> [[String]] {
        // A coluna Local só entra quando algum treino é na esteira (não muda o CSV dos demais).
        let hasLocal = treinos.contains { $0.local == "esteira" }
        var rows = [hasLocal ? header + ["Local"] : header]
        for t in treinos {
            let local = hasLocal ? [t.local == "esteira" ? "Esteira" : ""] : []
            var data = t.data ?? ""
            if brazilianDates {
                let parts = data.split(separator: "-")
                if parts.count == 3 { data = "\(parts[2])/\(parts[1])/\(parts[0])" }
            }
            let first = [t.nome, data, t.hora ?? "", t.atividade ?? ""]
            let next = ["", "", "", ""]
            let etapas = t.etapas ?? []
            let notas = t.notas ?? ""
            if etapas.isEmpty {
                rows.append(first + ["", "", "", "", "", "", notas] + local)
                continue
            }
            for (i, e) in etapas.enumerated() {
                rows.append((i == 0 ? first : next) + [
                    e.tipo, e.meta ?? "", e.ritmoRapido ?? "", e.ritmoLento ?? "",
                    e.bloco ?? "", e.repeticoes.map { String($0) } ?? "", i == 0 ? notas : "",
                ] + (i == 0 ? local : local.map { _ in "" }))
            }
        }
        return rows
    }

    /// Converte para treinos do app, com as mesmas validações da planilha.
    static func workouts(from treinos: [TreinoDTO]) -> ParseResult {
        PlanParser.parse(rows: rows(treinos))
    }
}

extension TreinoDTO {
    /// Converte um treino do app para o formato de troca.
    init(spec: WorkoutSpec) {
        nome = spec.name
        if let c = spec.date, let y = c.year, let m = c.month, let d = c.day {
            data = String(format: "%04d-%02d-%02d", y, m, d)
            hora = c.hour.map { String(format: "%02d:%02d", $0, c.minute ?? 0) }
        } else {
            data = nil
            hora = nil
        }
        switch spec.activity {
        case .running: atividade = "corrida"
        case .strength: atividade = "musculacao"
        case .rest: atividade = "descanso"
        }
        notas = spec.notes
        local = spec.isIndoor ? "esteira" : nil

        func etapa(_ s: StepSpec, bloco: String?, reps: Int?) -> Etapa {
            let tipo: String
            switch s.kind {
            case .warmup: tipo = "aquecimento"
            case .work: tipo = "esforco"
            case .recovery: tipo = "recuperacao"
            case .cooldown: tipo = "desaquecimento"
            }
            return Etapa(tipo: tipo,
                         meta: TreinoDTO.metaText(s.goal),
                         ritmoRapido: s.pace?.fastSecondsPerKm.map { Fmt.pace($0) },
                         ritmoLento: s.pace?.slowSecondsPerKm.map { Fmt.pace($0) },
                         bloco: bloco,
                         repeticoes: reps)
        }

        var list: [Etapa] = []
        if let w = spec.warmup { list.append(etapa(w, bloco: nil, reps: nil)) }
        for (i, block) in spec.blocks.enumerated() {
            for (j, s) in block.steps.enumerated() {
                list.append(etapa(s, bloco: "\(i + 1)", reps: j == 0 ? block.iterations : nil))
            }
        }
        if let c = spec.cooldown { list.append(etapa(c, bloco: nil, reps: nil)) }
        etapas = list
    }

    /// Meta no texto da planilha: "4 km", "2,4 km", "400 m", "90 s", "10 min", "aberto".
    static func metaText(_ goal: GoalSpec) -> String {
        switch goal {
        case .open:
            return "aberto"
        case .distance(let meters):
            if meters < 1000 { return "\(Int(meters.rounded())) m" }
            if meters.truncatingRemainder(dividingBy: 1000) == 0 { return "\(Int(meters / 1000)) km" }
            var km = String(format: "%.2f", meters / 1000)
            while km.hasSuffix("0") { km.removeLast() }
            return km.replacingOccurrences(of: ".", with: ",") + " km"
        case .time(let seconds):
            let total = Int(seconds.rounded())
            if total % 60 == 0 && total >= 120 { return "\(total / 60) min" }
            return "\(total) s"
        }
    }
}

extension TreinoDTO {
    /// Converte um treino do servidor para o app, mantendo o id (para sincronizar sem duplicar).
    func spec(id: UUID) -> WorkoutSpec? {
        guard var spec = TreinoDTO.workouts(from: [self]).workouts.first else { return nil }
        spec.id = id
        return spec
    }
}
