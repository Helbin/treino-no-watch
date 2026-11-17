import Foundation
import SwiftUI

/// Uma observação sobre o treino recente, com sugestão de ajuste quando cabe.
struct Insight: Identifiable {
    enum Tone {
        case good, warning, info

        var color: Color {
            switch self {
            case .good: return Brand.successText
            case .warning: return Brand.warningText
            case .info: return .accentColor
            }
        }
    }

    let id: String
    let icon: String
    let title: String
    let detail: String
    let tone: Tone
    /// O que o app pode fazer pela pessoa a partir desta observação.
    var action: InsightAction? = nil
}

/// Ação oferecida junto de uma observação (ex.: encurtar um treino da semana).
struct InsightAction {
    let label: String
    /// Como voltar atrás (nil = a ação não tem desfazer). Fica antes de `perform`, que vai como bloco no fim.
    var undo: (() -> Void)? = nil
    let perform: () -> Void
}

/// Tendências das últimas semanas, calculadas no iPhone com o que já foi lido do app Saúde.
/// São regras práticas de treino (10% por semana, 80/20, longão até ~30%), não diagnóstico.
enum Insights {
    static func make(health: HealthStore, plan: [WorkoutSpec], store: PlanStore? = nil) -> [Insight] {
        var list: [Insight] = []
        let weeks = health.weeklySummaries(weeks: 5)
        let runs = health.entries.filter { $0.activity == .running }
        let now = Date()
        let day: TimeInterval = 86_400

        func percent(_ value: Double) -> String { "\(Int((abs(value) * 100).rounded()))%" }

        // 1. Volume: última semana completa contra a média das três anteriores.
        if weeks.count >= 5 {
            let last = weeks[1].runKm
            let earlier = weeks[2...4].map(\.runKm).filter { $0 > 0 }
            if last > 0, !earlier.isEmpty {
                let average = earlier.reduce(0, +) / Double(earlier.count)
                let change = (last - average) / average
                let lastText = Fmt.km(last * 1000), averageText = Fmt.km(average * 1000)
                if change > 0.15 {
                    list.append(Insight(id: "volume", icon: "chart.line.uptrend.xyaxis",
                                        title: String(localized: "Volume subiu \(percent(change))"),
                                        detail: String(localized: "Semana passada: \(lastText), contra \(averageText) de média nas três anteriores. Subir mais de ~10% por semana aumenta o risco de lesão: segure o volume nesta semana."),
                                        tone: .warning))
                } else if change < -0.25 {
                    list.append(Insight(id: "volume", icon: "chart.line.downtrend.xyaxis",
                                        title: String(localized: "Volume caiu \(percent(change))"),
                                        detail: String(localized: "Semana passada: \(lastText), contra \(averageText) de média nas três anteriores. Se não foi uma semana leve planejada, retome aos poucos."),
                                        tone: .info))
                } else {
                    list.append(Insight(id: "volume", icon: "checkmark.circle.fill",
                                        title: String(localized: "Volume estável"),
                                        detail: String(localized: "Semana passada: \(lastText), perto da média de \(averageText) das três anteriores."),
                                        tone: .good))
                }

                // 2. O que está planejado para esta semana contra o que foi feito na passada.
                let calendar = Calendar.mondayFirst
                if let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now) {
                    let plannedSpecs = plan.filter { spec in
                        guard spec.activity == .running, let date = spec.fullDate else { return false }
                        return thisWeek.contains(date)
                    }
                    let planned = plannedSpecs.reduce(0.0) { $0 + $1.totalMeters }
                    if planned > last * 1000 * 1.12 {
                        let increase = (planned / 1000 - last) / last
                        list.append(Insight(id: "planejado", icon: "calendar.badge.exclamationmark",
                                            title: String(localized: "Semana planejada \(percent(increase)) acima da passada"),
                                            detail: String(localized: "Estão planejados \(Fmt.km(planned)) nesta semana; na passada você correu \(lastText). Avalie encurtar um treino leve."),
                                            tone: .warning,
                                            action: shortenAction(plannedSpecs, store: store, health: health)))
                    }
                }
            }

            // 3. Peso do longão na semana.
            let lastWeek = weeks[1]
            if lastWeek.runs >= 3, lastWeek.runKm > 0, lastWeek.longestKm / lastWeek.runKm > 0.35 {
                list.append(Insight(id: "longao", icon: "road.lanes",
                                    title: String(localized: "Longão pesou \(percent(lastWeek.longestKm / lastWeek.runKm)) da semana"),
                                    detail: String(localized: "A referência é o treino mais longo ficar perto de 30% do volume semanal. Distribuir mais nos outros dias alivia a carga de um treino só."),
                                    tone: .info))
            }
        }

        // 4. Aderência ao plano nas últimas 4 semanas.
        let past = plan.filter { spec in
            guard let date = spec.fullDate else { return false }
            return date < Calendar.current.startOfDay(for: now) && date >= now.addingTimeInterval(-28 * day)
        }
        if past.count >= 3 {
            let done = past.filter { health.match(for: $0) != nil }.count
            let share = Double(done) / Double(past.count)
            list.append(Insight(id: "aderencia", icon: share >= 0.85 ? "checkmark.seal.fill" : "calendar",
                                title: String(localized: "\(done) de \(past.count) treinos planejados feitos"),
                                detail: share >= 0.85
                                    ? String(localized: "Nas últimas 4 semanas você cumpriu quase tudo. Consistência é o que mais conta.")
                                    : String(localized: "Nas últimas 4 semanas. Se os mesmos dias ficam para trás, vale mover esses treinos ou reduzir o plano para o que cabe na rotina."),
                                tone: share >= 0.85 ? .good : share >= 0.6 ? .info : .warning))
        }

        // 5. Eficiência: velocidade por batimento, último mês contra o anterior.
        func efficiency(_ list: [HealthStore.Entry]) -> Double? {
            let values = list.compactMap { run -> Double? in
                guard let meters = run.meters, meters > 3000, let hr = run.averageHeartRate, hr > 0, run.duration > 0 else { return nil }
                return (meters / run.duration) / hr
            }
            return values.count >= 3 ? values.reduce(0, +) / Double(values.count) : nil
        }
        let recent = runs.filter { $0.start >= now.addingTimeInterval(-28 * day) }
        let before = runs.filter { $0.start < now.addingTimeInterval(-28 * day) && $0.start >= now.addingTimeInterval(-56 * day) }
        if let a = efficiency(recent), let b = efficiency(before), b > 0 {
            let change = (a - b) / b
            if change >= 0.02 {
                list.append(Insight(id: "eficiencia", icon: "bolt.heart.fill",
                                    title: String(localized: "\(percent(change)) mais rápido na mesma frequência cardíaca"),
                                    detail: String(localized: "Comparando as corridas das últimas 4 semanas com as 4 anteriores. É sinal de evolução do condicionamento."),
                                    tone: .good))
            } else if change <= -0.03 {
                list.append(Insight(id: "eficiencia", icon: "bolt.heart",
                                    title: String(localized: "\(percent(change)) mais lento na mesma frequência cardíaca"),
                                    detail: String(localized: "Comparando as últimas 4 semanas com as 4 anteriores. Pode ser cansaço acumulado, calor ou pouco descanso: considere uma semana mais leve."),
                                    tone: .warning))
            }
        }

        // 6. Distribuição de intensidade (aproximação pela FC média de cada corrida).
        if let maxHeartRate = health.observedMaxHeartRate {
            let withHeartRate = recent.filter { $0.averageHeartRate != nil }
            let total = withHeartRate.reduce(0.0) { $0 + $1.duration }
            if withHeartRate.count >= 4, total > 0 {
                let hard = withHeartRate.filter { ($0.averageHeartRate ?? 0) >= maxHeartRate * 0.8 }.reduce(0.0) { $0 + $1.duration }
                let share = hard / total
                if share > 0.3 {
                    list.append(Insight(id: "intensidade", icon: "flame.fill",
                                        title: String(localized: "\(percent(share)) do tempo em corridas intensas"),
                                        detail: String(localized: "Corridas com FC média acima de 80% da sua máxima, nas últimas 4 semanas. A referência é perto de 20%: mais treinos realmente leves ajudam a absorver a carga."),
                                        tone: .warning))
                } else if share < 0.08 {
                    list.append(Insight(id: "intensidade", icon: "tortoise.fill",
                                        title: String(localized: "Quase tudo em ritmo leve"),
                                        detail: String(localized: "Só \(percent(share)) do tempo das últimas 4 semanas foi em corridas intensas. Se o objetivo é melhorar o ritmo, cabe um treino de qualidade por semana."),
                                        tone: .info))
                } else {
                    list.append(Insight(id: "intensidade", icon: "scalemass.fill",
                                        title: String(localized: "Intensidade equilibrada"),
                                        detail: String(localized: "\(percent(share)) do tempo das últimas 4 semanas em corridas intensas, perto da referência de 20%."),
                                        tone: .good))
                }
            }
        }

        // 7. VO2 máx estimado pelo relógio.
        if let vo2 = health.vo2Max {
            let current = String(format: "%.1f", locale: Fmt.locale, vo2.current)
            if let previous = vo2.previous, abs(vo2.current - previous) >= 0.3 {
                let delta = String(format: "%+.1f", locale: Fmt.locale, vo2.current - previous)
                list.append(Insight(id: "vo2", icon: "lungs.fill",
                                    title: String(localized: "VO2 máx \(current) (\(delta) em 4 semanas)"),
                                    detail: String(localized: "Estimativa do Apple Watch nas corridas ao ar livre. A tendência importa mais que o número."),
                                    tone: vo2.current > previous ? .good : .info))
            } else {
                list.append(Insight(id: "vo2", icon: "lungs.fill",
                                    title: String(localized: "VO2 máx \(current)"),
                                    detail: String(localized: "Estimativa do Apple Watch nas corridas ao ar livre, estável nas últimas semanas."),
                                    tone: .info))
            }
        }
        return list
    }
}

extension Insights {
    /// Alivia a semana: encurta em cerca de 20% a corrida contínua mais longa que ainda não aconteceu.
    static func shortenAction(_ specs: [WorkoutSpec], store: PlanStore?, health: HealthStore) -> InsightAction? {
        guard let store else { return nil }
        let candidates = specs.filter { spec in
            guard let date = spec.fullDate, date > Date(), health.match(for: spec) == nil, spec.totalMeters >= 4000 else { return false }
            return spec.blocks.allSatisfy { block in block.steps.allSatisfy { $0.kind != .recovery } }
        }
        guard let target = candidates.max(by: { $0.totalMeters < $1.totalMeters }) else { return nil }
        var shorter = target
        for b in shorter.blocks.indices {
            if shorter.blocks[b].iterations > 1 {
                shorter.blocks[b].iterations = max(1, Int((Double(shorter.blocks[b].iterations) * 0.8).rounded()))
                continue
            }
            for s in shorter.blocks[b].steps.indices {
                if case .distance(let meters) = shorter.blocks[b].steps[s].goal {
                    shorter.blocks[b].steps[s].goal = .distance(meters: max(1000, (meters * 0.8 / 500).rounded() * 500))
                }
            }
        }
        guard shorter.totalMeters < target.totalMeters else { return nil }
        return InsightAction(label: String(localized: "Encurtar “\(target.name)” para \(Fmt.km(shorter.totalMeters))"),
                             undo: { store.upsert(target) }) {
            store.upsert(shorter)
        }
    }
}

/// Lista de observações, para a aba Você → Evolução.
struct InsightsSection: View {
    let insights: [Insight]

    var body: some View {
        Section {
            ForEach(insights) { insight in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: insight.icon)
                        .foregroundStyle(insight.tone.color)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(insight.title)
                            .font(.subheadline.weight(.semibold))
                        Text(insight.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text("Oportunidades de ajuste")
        } footer: {
            Text("Regras práticas de treino aplicadas ao seu histórico; não substituem a avaliação de um profissional.")
        }
    }
}
