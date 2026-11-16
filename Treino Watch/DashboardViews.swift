import SwiftUI
import Charts

// MARK: - Atleta (aba Você → Evolução)

/// "Esta semana": corrida planejada × feita, treinos cumpridos até agora e o próximo treino.
struct ThisWeekSection: View {
    let progress: PlanProgress
    /// Sem o app Saúde, não há "feito" para comparar.
    let healthOn: Bool
    var onOpen: ((WorkoutSpec) -> Void)? = nil

    var body: some View {
        Section {
            if progress.plannedSessions == 0 && progress.doneMeters == 0 {
                Text("Nada planejado nesta semana.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    if healthOn {
                        HStack(alignment: .firstTextBaseline) {
                            Text(Fmt.km(progress.doneMeters))
                                .font(.title2.weight(.bold).monospacedDigit())
                            if progress.plannedMeters > 0 {
                                Text("de \(Fmt.km(progress.plannedMeters)) planejados")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if progress.plannedMeters > 0 {
                            ProgressView(value: min(progress.doneMeters, progress.plannedMeters), total: progress.plannedMeters)
                                .tint(progress.doneMeters >= progress.plannedMeters ? .green : .accentColor)
                        }
                        Text("\(progress.doneSessions) de \(progress.dueSessions) treino(s) cumpridos até agora · \(progress.plannedSessions) na semana")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(Fmt.km(progress.plannedMeters)) planejados · \(progress.plannedSessions) treino(s) na semana")
                            .font(.subheadline.weight(.semibold))
                        Text("Ligue o app Saúde (Você → Ajustes → Conta e privacidade → App Saúde) para comparar com o que você fez.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
            if let next = progress.next, let date = next.fullDate {
                let row = HStack {
                        Image(systemName: next.activity == .strength ? "dumbbell.fill" : "figure.run")
                            .foregroundStyle(.tint)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Próximo: \(next.name)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(Fmt.format(date, "EEEE, d/M · HH:mm"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if onOpen != nil {
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                        }
                    }
                // Sem ação, a linha é só informação (um botão desabilitado ficaria apagado).
                if let onOpen {
                    Button { onOpen(next) } label: { row }
                } else {
                    row
                }
            }
        } header: {
            Text("Esta semana")
        }
    }
}

/// Contagem regressiva para a prova do perfil e se o plano já chega até lá.
struct RaceSection: View {
    let race: RaceCountdown

    var body: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 0) {
                    Text("\(race.daysLeft)")
                        .font(.title.weight(.bold).monospacedDigit())
                    Text(race.daysLeft == 1 ? "dia" : "dias")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(minWidth: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(race.name)
                        .font(.headline)
                    Text(raceLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Label(coverageText, systemImage: race.weeksWithoutPlan == 0 ? "checkmark.circle.fill" : "calendar.badge.exclamationmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(race.weeksWithoutPlan == 0 ? Brand.successText : Brand.warningText)
                }
            }
            .padding(.vertical, 4)
        } header: {
            Text("Rumo à prova")
        }
    }

    private var raceLine: String {
        let day = Fmt.format(race.date, "d 'de' MMMM")
        if let km = race.distanceKm, km > 0 {
            return String(localized: "\(day) · \(Fmt.km(km * 1000))")
        }
        return day
    }

    private var coverageText: String {
        if race.weeksWithoutPlan == 0 { return String(localized: "O plano já chega até a prova.") }
        return String(localized: "\(race.weeksWithoutPlan) semana(s) sem treino planejado antes da prova.")
    }
}

/// Barras de planejado × feito por semana (corrida), na unidade escolhida (km ou milhas).
struct PlannedVsDoneChart: View {
    let weeks: [PlanProgress.Week]
    let healthOn: Bool

    var body: some View {
        let planned = String(localized: "Planejado")
        let done = String(localized: "Feito")
        Chart {
            ForEach(weeks) { week in
                BarMark(x: .value("Semana", week.start, unit: .weekOfYear),
                        y: .value("Distância", week.plannedMeters / UnitSystem.metersPerUnit))
                    .foregroundStyle(by: .value("Tipo", planned))
                    .position(by: .value("Tipo", planned))
                if healthOn {
                    BarMark(x: .value("Semana", week.start, unit: .weekOfYear),
                            y: .value("Distância", week.doneMeters / UnitSystem.metersPerUnit))
                        .foregroundStyle(by: .value("Tipo", done))
                        .position(by: .value("Tipo", done))
                }
            }
        }
        .chartForegroundStyleScale(domain: healthOn ? [planned, done] : [planned],
                                   range: healthOn ? [Color.secondary.opacity(0.35), Color.accentColor] : [Color.secondary.opacity(0.35)])
        .chartYAxisLabel("\(UnitSystem.distanceSymbol) de corrida")
        .chartLegend(position: .top, alignment: .leading)
        .frame(height: 190)
        .padding(.vertical, 6)
    }
}

// MARK: - Professor (aba Turma)

/// Linha de resumo de um aluno: a semana, a próxima semana e os alertas.
struct StudentWeekSummary: View {
    let overview: StudentOverview

    var body: some View {
        let s = overview.semana
        VStack(alignment: .leading, spacing: 3) {
            Text(weekLine(s))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Próxima semana: \(overview.proximaSemana) treino(s)")
                .font(.caption)
                .foregroundStyle(.secondary)
            if !overview.atencao.isEmpty {
                FlowChips(texts: overview.atencao.map(Self.text))
            }
        }
    }

    private func weekLine(_ s: StudentOverview.Week) -> String {
        let planned = String(localized: "Semana: \(s.planejados) treino(s) · \(Fmt.km(s.kmPlanejado * 1000)) planejados")
        guard overview.saudeCompartilhada, let feitos = s.feitos else {
            return planned + " · " + String(localized: "sem dados do Saúde")
        }
        return planned + " · " + String(localized: "\(feitos) de \(s.ateHoje) feitos · \(Fmt.km((s.kmFeito ?? 0) * 1000)) corridos")
    }

    static func text(_ a: StudentOverview.Attention) -> String {
        switch a.codigo {
        case "sem_treinos_semana": return String(localized: "Sem treinos nesta semana")
        case "sem_plano_proxima_semana": return String(localized: "Sem plano para a próxima semana")
        case "nao_registrados": return String(localized: "\(a.n ?? 0) não registrado(s)")
        case "salto_volume": return String(localized: "+\(a.pct ?? 0)% de volume planejado")
        default: return a.codigo
        }
    }
}

/// Etiquetas de alerta, quebrando linha quando não cabem.
private struct FlowChips: View {
    let texts: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) { chips }
            VStack(alignment: .leading, spacing: 4) { chips }
        }
    }

    @ViewBuilder private var chips: some View {
        ForEach(texts, id: \.self) { t in
            Text(t)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Brand.warningSoft, in: Capsule())
                .foregroundStyle(Brand.onWarningSoft)
        }
    }
}
