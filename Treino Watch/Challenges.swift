import Foundation

/// Um treino já feito, do jeito que os desafios do mês precisam ver (sem depender do HealthKit).
struct ChallengeSession {
    enum Kind { case run, walk, other }
    let start: Date
    let meters: Double
    let kind: Kind
}

/// Um dos três desafios do mês.
struct MonthChallenge: Identifiable {
    enum Kind: String {
        /// Quilômetros no mês (corrida; caminhada para quem não corre).
        case volume
        /// Dias com treino.
        case days
        /// Uma corrida pelo menos deste tamanho.
        case longRun
        /// Treinos começados antes das 8h.
        case early
        /// Caminhadas de pelo menos 1 km.
        case walks
        /// Semanas com 3 treinos ou mais.
        case strongWeeks
    }

    let kind: Kind
    /// Metros para `volume` e `longRun`; contagem para os demais.
    let target: Double
    let progress: Double

    var id: String { kind.rawValue }
    var isDone: Bool { progress >= target }
    var fraction: Double { target > 0 ? min(1, progress / target) : 0 }
    var remaining: Double { max(0, target - progress) }
}

/// Os três desafios de um mês, gerados a partir dos três meses anteriores.
/// Regras (combinadas no protótipo de 14/11):
/// - volume e longão nunca passam de 10% acima do que a pessoa já faz (o desafio puxa, mas não machuca);
/// - dias com treino: a média de antes mais um;
/// - o terceiro desafio muda todo mês (longão, manhã cedo, caminhada, semanas fortes);
/// - 1 desafio = bronze, 2 = prata, 3 = ouro. Mês fraco antes deixa o mês seguinte menor.
struct MonthChallenges {
    enum Medal: Int, Comparable {
        case none, bronze, silver, gold
        static func < (a: Medal, b: Medal) -> Bool { a.rawValue < b.rawValue }
    }

    /// Primeiro dia do mês.
    let month: Date
    let items: [MonthChallenge]

    var completed: Int { items.filter(\.isDone).count }
    var medal: Medal { Medal(rawValue: min(3, completed)) ?? .none }

    // MARK: - Geração

    /// Tema do terceiro desafio, pelo número do mês.
    static func theme(for month: Date, calendar: Calendar) -> MonthChallenge.Kind {
        switch calendar.component(.month, from: month) % 4 {
        case 0: return .longRun
        case 1: return .early
        case 2: return .walks
        default: return .strongWeeks
        }
    }

    static func make(month date: Date, sessions: [ChallengeSession], calendar: Calendar = .current) -> MonthChallenges {
        let month = calendar.dateInterval(of: .month, for: date)?.start ?? date
        let end = calendar.date(byAdding: .month, value: 1, to: month) ?? month
        let baseStart = calendar.date(byAdding: .month, value: -3, to: month) ?? month
        let base = sessions.filter { $0.start >= baseStart && $0.start < month }
        let current = sessions.filter { $0.start >= month && $0.start < end }

        // Meses de base com algum treino (quem começou há pouco não é comparado com meses vazios).
        let baseMonths = max(1, Set(base.map { calendar.dateInterval(of: .month, for: $0.start)?.start ?? $0.start }).count)
        let baseRunMeters = base.filter { $0.kind == .run }.reduce(0) { $0 + $1.meters }
        let volumeKinds: Set<ChallengeSession.Kind> = baseRunMeters > 0 || current.contains { $0.kind == .run } ? [.run] : [.run, .walk]

        // Volume: média dos meses de base + 10%, arredondada para baixo em 5 km; no mínimo 10 km.
        let baseVolume = base.filter { volumeKinds.contains($0.kind) }.reduce(0) { $0 + $1.meters } / Double(baseMonths)
        let volumeTarget = max(10_000, (baseVolume * 1.1 / 5_000).rounded(.down) * 5_000)
        var items = [MonthChallenge(kind: .volume, target: volumeTarget,
                                    progress: current.filter { volumeKinds.contains($0.kind) }.reduce(0) { $0 + $1.meters })]

        // Dias com treino: média de antes + 1, entre 4 e o mês menos 8 dias de descanso.
        let daysInMonth = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        let baseDays = Double(activeDays(base, calendar: calendar)) / Double(baseMonths)
        let daysTarget = min(Double(daysInMonth - 8), max(4, (baseDays + 1).rounded(.down)))
        items.append(MonthChallenge(kind: .days, target: daysTarget, progress: Double(activeDays(current, calendar: calendar))))

        var theme = Self.theme(for: month, calendar: calendar)
        let baseLongest = base.filter { $0.kind == .run }.map(\.meters).max() ?? 0
        if theme == .longRun, baseLongest < 3_000 { theme = .walks }
        let target: Double
        switch theme {
        case .longRun:
            // Até 5% acima da maior corrida recente, arredondada em 0,5 km.
            target = max(5_000, (baseLongest * 1.05 / 500).rounded(.down) * 500)
        case .early:
            let average = Double(base.filter { isEarly($0, calendar: calendar) }.count) / Double(baseMonths)
            target = min(8, max(2, (average + 1).rounded(.down)))
        case .walks:
            let average = Double(base.filter { $0.kind == .walk && $0.meters >= 1_000 }.count) / Double(baseMonths)
            target = min(8, max(3, (average + 1).rounded(.down)))
        default:
            let perWeek = Double(base.count) / Double(baseMonths) / 4.3
            target = perWeek >= 4 ? 3 : 2
        }
        items.append(MonthChallenge(kind: theme, target: target, progress: themeProgress(theme, current, calendar: calendar)))
        return MonthChallenges(month: month, items: items)
    }

    /// Meses anteriores ao atual (mais recente primeiro) em que houve algum treino, com a medalha de cada um.
    static func history(before date: Date, months: Int = 12, sessions: [ChallengeSession],
                        calendar: Calendar = .current) -> [MonthChallenges] {
        guard let current = calendar.dateInterval(of: .month, for: date)?.start else { return [] }
        return (1...months).compactMap { back in
            guard let month = calendar.date(byAdding: .month, value: -back, to: current),
                  let end = calendar.date(byAdding: .month, value: 1, to: month),
                  sessions.contains(where: { $0.start >= month && $0.start < end }) else { return nil }
            return make(month: month, sessions: sessions, calendar: calendar)
        }
    }

    // MARK: - Contagem

    private static func activeDays(_ list: [ChallengeSession], calendar: Calendar) -> Int {
        Set(list.map { calendar.startOfDay(for: $0.start) }).count
    }

    private static func isEarly(_ session: ChallengeSession, calendar: Calendar) -> Bool {
        calendar.component(.hour, from: session.start) < 8
    }

    private static func themeProgress(_ kind: MonthChallenge.Kind, _ list: [ChallengeSession], calendar: Calendar) -> Double {
        switch kind {
        case .longRun:
            return list.filter { $0.kind == .run }.map(\.meters).max() ?? 0
        case .early:
            return Double(list.filter { isEarly($0, calendar: calendar) }.count)
        case .walks:
            return Double(list.filter { $0.kind == .walk && $0.meters >= 1_000 }.count)
        case .strongWeeks:
            let weeks = Dictionary(grouping: list) { calendar.dateInterval(of: .weekOfYear, for: $0.start)?.start ?? $0.start }
            return Double(weeks.values.filter { $0.count >= 3 }.count)
        case .volume, .days:
            return 0
        }
    }
}

extension MonthChallenges {
    /// Os desafios do mês como ficariam com um treino a mais: usado para "o treino de hoje leva o desafio a…".
    static func projected(month: Date, sessions: [ChallengeSession], adding session: ChallengeSession,
                          calendar: Calendar = .current) -> MonthChallenges {
        let now = make(month: month, sessions: sessions, calendar: calendar)
        let after = make(month: month, sessions: sessions + [session], calendar: calendar)
        // As metas ficam as de agora (o treino novo é do mês corrente, não muda a base).
        return MonthChallenges(month: now.month, items: zip(now.items, after.items).map {
            MonthChallenge(kind: $0.kind, target: $0.target, progress: $1.progress)
        })
    }
}
