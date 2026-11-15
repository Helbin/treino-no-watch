import Foundation

/// Corrida ou sessão feita (vinda do app Saúde), no mínimo que o resumo precisa. Mantém este arquivo sem HealthKit,
/// para os testes rodarem no Mac (`scripts/testar-app.sh`).
struct DoneSession {
    let start: Date
    let activity: ActivityKind?
    let meters: Double?
}

/// Resumo do plano para o atleta (aba Você → Evolução): a semana atual planejado × feito e as últimas semanas.
/// Complementa as "Oportunidades de ajuste" (`Insights`), que comentam tendências; aqui são os números da semana.
struct PlanProgress {
    struct Week: Identifiable {
        var id: Date { start }
        let start: Date
        let plannedMeters: Double
        let doneMeters: Double
    }

    let weekStart: Date
    /// Corrida planejada nesta semana (metas de distância).
    let plannedMeters: Double
    /// Corrida feita nesta semana, segundo o app Saúde (inclui o que não estava no plano).
    let doneMeters: Double
    /// Treinos planejados na semana (todas as modalidades), os que já deveriam ter acontecido e os cumpridos.
    let plannedSessions: Int
    let dueSessions: Int
    let doneSessions: Int
    /// Próximo treino a partir de agora.
    let next: WorkoutSpec?
    /// Semanas da mais antiga para a atual.
    let weeks: [Week]

    init(plan: [WorkoutSpec], done: [DoneSession], isDone: (WorkoutSpec) -> Bool,
         now: Date = Date(), calendar: Calendar, weekCount: Int = 12) {
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        func interval(_ start: Date) -> DateInterval {
            DateInterval(start: start, end: calendar.date(byAdding: .day, value: 7, to: start) ?? start)
        }
        func plannedMeters(in week: DateInterval) -> Double {
            plan.filter { spec in
                guard spec.activity == .running, let d = spec.fullDate else { return false }
                return d >= week.start && d < week.end
            }.reduce(0) { $0 + $1.totalMeters }
        }
        func doneMeters(in week: DateInterval) -> Double {
            done.filter { $0.activity == .running && $0.start >= week.start && $0.start < week.end }
                .reduce(0) { $0 + ($1.meters ?? 0) }
        }

        let current = interval(thisWeek)
        let inWeek = plan.filter { spec in
            guard let d = spec.fullDate else { return false }
            return d >= current.start && d < current.end
        }
        // "Até agora": o que já passou da hora marcada, mais o que já foi feito antes da hora.
        let due = inWeek.filter { isDone($0) || ($0.fullDate ?? .distantFuture) <= now }

        weekStart = thisWeek
        self.plannedMeters = plannedMeters(in: current)
        self.doneMeters = doneMeters(in: current)
        plannedSessions = inWeek.count
        dueSessions = due.count
        doneSessions = due.filter(isDone).count
        next = plan.filter { ($0.fullDate ?? .distantPast) > now && !isDone($0) }
            .min { ($0.fullDate ?? .distantFuture) < ($1.fullDate ?? .distantFuture) }
        weeks = (0..<weekCount).reversed().compactMap { offset in
            guard let start = calendar.date(byAdding: .weekOfYear, value: -offset, to: thisWeek) else { return nil }
            let w = interval(start)
            return Week(start: start, plannedMeters: plannedMeters(in: w), doneMeters: doneMeters(in: w))
        }
    }
}

/// Contagem regressiva para a prova do perfil de atleta e se o plano já chega até ela.
struct RaceCountdown {
    let name: String
    let date: Date
    let distanceKm: Double?
    let daysLeft: Int
    /// Último treino planejado de hoje em diante (nil = nada planejado).
    let planEnd: Date?
    /// Semanas entre o fim do plano e a semana da prova (0 = o plano já cobre).
    let weeksWithoutPlan: Int

    /// `isoDate` no formato do perfil (AAAA-MM-DD). Prova sem data, inválida ou já passada → nil.
    init?(name: String?, isoDate: String?, distanceKm: Double?, plan: [WorkoutSpec], now: Date = Date(), calendar: Calendar) {
        guard let isoDate else { return nil }
        let parts = isoDate.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let race = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        let today = calendar.startOfDay(for: now)
        guard let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: race)).day, days >= 0 else { return nil }
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.name = trimmed.isEmpty ? String(localized: "Sua prova") : trimmed
        date = race
        self.distanceKm = distanceKm
        daysLeft = days
        planEnd = plan.compactMap(\.fullDate).filter { $0 >= today }.max()

        func weekStart(_ d: Date) -> Date { calendar.dateInterval(of: .weekOfYear, for: d)?.start ?? calendar.startOfDay(for: d) }
        let raceWeek = weekStart(race)
        // Sem plano nenhum, conta desde a semana atual (inclusive); com plano, a partir da semana seguinte ao fim dele.
        let covered = planEnd.map(weekStart) ?? calendar.date(byAdding: .weekOfYear, value: -1, to: weekStart(today)) ?? today
        let gapDays = calendar.dateComponents([.day], from: covered, to: raceWeek).day ?? 0
        weeksWithoutPlan = max(0, gapDays / 7)
    }
}
