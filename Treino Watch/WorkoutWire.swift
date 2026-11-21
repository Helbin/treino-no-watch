import Foundation

/// Treino no formato da API do SportOS (`contracts/api.md`, seção 3): campos em inglês, valores fixos em maiúsculas
/// e a meta da etapa como estrutura (metros ou segundos).
///
/// Este arquivo é o único lugar que conhece os dois vocabulários: o do aparelho (`ActivityKind`, `StepKind`,
/// `SyncStatus.code`, a planilha — em português, gravados no iPhone) e o do servidor.
struct WireWorkout: Codable, Equatable {
    struct Goal: Codable, Equatable {
        var type: String      // DISTANCE (metros) | TIME (segundos)
        var value: Double
    }

    struct Step: Codable, Equatable {
        var kind: String      // WARMUP | WORK | RECOVERY | COOLDOWN
        var goal: Goal?       // ausente = etapa aberta
        var paceFast: String? // "5:35" por km
        var paceSlow: String?
        var block: String?
        var repeats: Int?
    }

    var name: String
    var date: String?         // "2026-11-10"
    var time: String?         // "06:55"
    var activity: String?     // RUN | STRENGTH | REST
    var location: String?     // TREADMILL (ausente = rua)
    var notes: String?
    var steps: [Step]?
}

/// Tradução entre os valores gravados no aparelho e os do servidor.
enum WireCodes {
    static func activity(_ kind: ActivityKind) -> String {
        switch kind {
        case .running: return "RUN"
        case .strength: return "STRENGTH"
        case .rest: return "REST"
        }
    }

    /// Atividade no texto da planilha, a partir do valor do servidor.
    static func sheetActivity(_ wire: String?) -> String {
        switch (wire ?? "RUN").uppercased() {
        case "STRENGTH": return "musculacao"
        case "REST": return "descanso"
        default: return "corrida"
        }
    }

    static func stepKind(_ kind: StepKind) -> String {
        switch kind {
        case .warmup: return "WARMUP"
        case .work: return "WORK"
        case .recovery: return "RECOVERY"
        case .cooldown: return "COOLDOWN"
        }
    }

    /// Tipo de etapa no texto da planilha, a partir do valor do servidor.
    static func sheetStep(_ wire: String) -> String {
        switch wire.uppercased() {
        case "WARMUP": return "aquecimento"
        case "RECOVERY": return "recuperacao"
        case "COOLDOWN": return "desaquecimento"
        default: return "esforco"
        }
    }

    static func wireStep(sheet: String) -> String {
        switch TextNorm.key(sheet) {
        case "aquecimento": return "WARMUP"
        case "recuperacao": return "RECOVERY"
        case "desaquecimento": return "COOLDOWN"
        default: return "WORK"
        }
    }

    private static let laterPrefix = "Vai para o relógio em "

    /// Situação gravada no aparelho (`SyncStatus.code`) → valor do servidor. A data de "Vai para o relógio em d/M"
    /// não sobe: quem lê calcula.
    static func status(local code: String) -> String? {
        switch code {
        case "Feito": return "DONE"
        case "Não registrado": return "NOT_RECORDED"
        case "No relógio": return "ON_WATCH"
        case "Enviando…": return "SENDING"
        case "Fora do relógio": return "NOT_SYNCED"
        case "Sem data": return "NO_DATE"
        case "Pulado", "Não vou fazer": return "SKIPPED"   // o segundo é o nome antigo
        default: return code.hasPrefix(laterPrefix) ? "SCHEDULED" : nil
        }
    }

    /// Valor do servidor → situação no vocabulário do aparelho. `SCHEDULED` volta sem a data.
    static func localStatus(wire: String) -> String? {
        switch wire {
        case "DONE": return "Feito"
        case "NOT_RECORDED": return "Não registrado"
        case "ON_WATCH": return "No relógio"
        case "SENDING": return "Enviando…"
        case "NOT_SYNCED": return "Fora do relógio"
        case "NO_DATE": return "Sem data"
        case "SKIPPED": return "Pulado"
        case "SCHEDULED": return "Agendado para o relógio"
        default: return nil
        }
    }

    /// Situações que vêm do app Saúde (dado de saúde: só sobem com consentimento).
    static func isHealthStatus(_ wire: String) -> Bool { wire == "DONE" || wire == "NOT_RECORDED" }
}

extension WireWorkout {
    /// Converte um treino do app para o formato do servidor, direto das metas (sem passar pelo texto da planilha).
    init(spec: WorkoutSpec) {
        name = spec.name
        if let c = spec.date, let y = c.year, let m = c.month, let d = c.day {
            date = String(format: "%04d-%02d-%02d", y, m, d)
            time = c.hour.map { String(format: "%02d:%02d", $0, c.minute ?? 0) }
        } else {
            date = nil
            time = nil
        }
        activity = WireCodes.activity(spec.activity)
        location = spec.isIndoor ? "TREADMILL" : nil
        notes = spec.notes

        func step(_ s: StepSpec, block: String?, repeats: Int?) -> Step {
            let goal: Goal?
            switch s.goal {
            case .open: goal = nil
            case .distance(let meters): goal = Goal(type: "DISTANCE", value: meters)
            case .time(let seconds): goal = Goal(type: "TIME", value: seconds)
            }
            return Step(kind: WireCodes.stepKind(s.kind), goal: goal,
                        paceFast: s.pace?.fastSecondsPerKm.map { Fmt.pace($0) },
                        paceSlow: s.pace?.slowSecondsPerKm.map { Fmt.pace($0) },
                        block: block, repeats: repeats)
        }

        var list: [Step] = []
        if let w = spec.warmup { list.append(step(w, block: nil, repeats: nil)) }
        for (i, block) in spec.blocks.enumerated() {
            for (j, s) in block.steps.enumerated() {
                list.append(step(s, block: "\(i + 1)", repeats: j == 0 ? block.iterations : nil))
            }
        }
        if let c = spec.cooldown { list.append(step(c, block: nil, repeats: nil)) }
        steps = list
    }

    /// O mesmo treino no formato da planilha, que é por onde passam as validações do app.
    var sheet: TreinoDTO {
        var out = TreinoDTO(nome: name, data: date, hora: time,
                            atividade: WireCodes.sheetActivity(activity),
                            notas: notes,
                            local: (location ?? "").uppercased() == "TREADMILL" ? "esteira" : nil,
                            etapas: nil)
        out.etapas = (steps ?? []).map { s in
            let meta: String
            switch (s.goal?.type.uppercased(), s.goal?.value) {
            case ("DISTANCE", let v?): meta = TreinoDTO.metaText(.distance(meters: v))
            case ("TIME", let v?): meta = TreinoDTO.metaText(.time(seconds: v))
            default: meta = TreinoDTO.metaText(.open)
            }
            return TreinoDTO.Etapa(tipo: WireCodes.sheetStep(s.kind), meta: meta, ritmoRapido: s.paceFast,
                                   ritmoLento: s.paceSlow, bloco: s.block, repeticoes: s.repeats)
        }
        return out
    }

    /// Vindo da planilha (ou de um link antigo), para mandar ao servidor.
    init(sheet t: TreinoDTO) {
        if let spec = TreinoDTO.workouts(from: [t]).workouts.first {
            self.init(spec: spec)
        } else {
            self.init(name: t.nome, date: t.data, time: t.hora, activity: nil, location: nil, notes: t.notas, steps: nil)
        }
    }

    /// Converte para o app mantendo o id (para sincronizar sem duplicar), com as validações da planilha.
    func spec(id: UUID) -> WorkoutSpec? {
        sheet.spec(id: id)
    }

    /// Vários treinos do servidor de uma vez (caixa de entrada, link público), com os avisos de validação.
    static func workouts(from list: [WireWorkout]) -> ParseResult {
        TreinoDTO.workouts(from: list.map(\.sheet))
    }
}
