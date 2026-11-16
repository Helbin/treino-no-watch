import SwiftUI

/// Medalhas e desafios do mês (protótipo aprovado em 14/11): ganha = medalha de cor cheia com aro;
/// falta = anel de progresso com quanto falta. As cores são vivas para aparecer também no modo escuro.

private let medalInk = Color(red: 0.063, green: 0.086, blue: 0.180)

/// Um marco permanente (ganho ou o próximo).
struct MedalBadge: View {
    let item: Journey.Achievement
    var size: CGFloat = 64

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                if item.unlocked {
                    Circle().fill(item.tint.mix(with: .black, by: 0.35))
                    Circle().fill(item.tint).padding(size * 0.09)
                    Image(systemName: item.icon)
                        .font(.system(size: size * 0.38, weight: .bold))
                        .foregroundStyle(medalInk)
                } else {
                    Circle().stroke(Color.secondary.opacity(0.25), lineWidth: size * 0.09)
                    Circle()
                        .trim(from: 0, to: max(0.02, min(1, item.progress)))
                        .stroke(item.tint, style: StrokeStyle(lineWidth: size * 0.09, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: item.icon)
                        .font(.system(size: size * 0.36, weight: .bold))
                        .foregroundStyle(item.tint)
                }
            }
            .frame(width: size, height: size)
            Text(item.title)
                .font(.caption.weight(.heavy))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            if let detail = item.detail {
                Text(detail)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.unlocked
                            ? String(localized: "Conquista: \(item.title)")
                            : String(localized: "Próxima conquista: \(item.title), \(item.detail ?? "")"))
    }
}

/// Anel de um desafio do mês.
struct ChallengeRing: View {
    let challenge: MonthChallenge
    var size: CGFloat = 56

    var body: some View {
        ZStack {
            if challenge.isDone {
                Circle().fill(challenge.tint.mix(with: .black, by: 0.35))
                Circle().fill(challenge.tint).padding(size * 0.1)
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.34, weight: .black))
                    .foregroundStyle(medalInk)
            } else {
                Circle().stroke(Color.secondary.opacity(0.25), lineWidth: size * 0.12)
                Circle()
                    .trim(from: 0, to: max(0.02, challenge.fraction))
                    .stroke(challenge.tint, style: StrokeStyle(lineWidth: size * 0.12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(verbatim: challenge.progressText)
                    .font(.system(size: size * 0.22, weight: .black, design: .rounded).monospacedDigit())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .padding(size * 0.14)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Medalha de um mês (bronze, prata, ouro) com o nome do mês.
struct MonthMedal: View {
    let medal: MonthChallenges.Medal
    let month: Date
    var current = false

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                if medal == .none {
                    Circle().strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 2, dash: current ? [] : [4, 4]))
                } else {
                    Circle().fill(medal.color.mix(with: .black, by: 0.35))
                    Circle().fill(medal.color).padding(5)
                    Image(systemName: "medal.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(medalInk)
                }
            }
            .frame(width: 46, height: 46)
            Text(Fmt.format(month, "MMM"))
                .font(.caption2.weight(current ? .black : .bold))
                .foregroundStyle(current ? Color.primary : Color.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(Fmt.format(month, "MMMM")): \(medal.label)")
    }
}

extension MonthChallenges {
    var monthName: String { Fmt.format(month, "MMMM") }

    /// "Bronze garantido · mais 1 para a prata".
    var medalStatus: String {
        switch medal {
        case .none: return String(localized: "Complete 1 desafio para ganhar o bronze.")
        case .bronze: return String(localized: "Bronze garantido · mais 1 para a prata")
        case .silver: return String(localized: "Prata garantida · mais 1 para o ouro")
        case .gold: return String(localized: "Ouro em \(monthName)!")
        }
    }

    var daysLeft: Int {
        let calendar = Calendar.current
        guard let end = calendar.date(byAdding: .month, value: 1, to: month) else { return 0 }
        return max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: end).day ?? 0)
    }
}

// MARK: - Aba Hoje

/// Faixa dos desafios do mês na aba Hoje, logo abaixo do treino do dia.
struct ChallengesCard: View {
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health
    @Environment(\.openYou) private var openYou

    var body: some View {
        let sessions = Journey.sessions(health.entries)
        let challenges = MonthChallenges.make(month: Date(), sessions: sessions)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Desafios de \(challenges.monthName)")
                    .font(.headline.weight(.black))
                Spacer()
                Button {
                    openYou(.medals)
                } label: {
                    Text("Ver")
                        .font(.subheadline.weight(.heavy))
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(String(localized: "Ver desafios e medalhas"))
            }

            if let line = todayLine(challenges, sessions: sessions) {
                Label(line, systemImage: "arrow.up.forward.circle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Brand.infoText)
            }

            HStack(alignment: .top) {
                ForEach(challenges.items) { item in
                    VStack(spacing: 6) {
                        ChallengeRing(challenge: item)
                        Text(item.title)
                            .font(.caption.weight(.heavy))
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(item.isDone
                                        ? String(localized: "\(item.title): concluído")
                                        : String(localized: "\(item.title): \(Int(item.fraction * 100))%"))
                }
            }

            Text(challenges.medal == .gold
                 ? challenges.medalStatus
                 : String(localized: "\(challenges.medalStatus) · faltam \(challenges.daysLeft) dias"))
                .font(.footnote.weight(.bold))
                .foregroundStyle(.secondary)

            if let next = Journey.achievements(health.entries).first(where: { !$0.unlocked && $0.id == "longa-proxima" }) {
                Divider()
                HStack(spacing: 12) {
                    MedalBadgeIcon(item: next)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Próxima medalha: \(next.title)")
                            .font(.subheadline.weight(.heavy))
                        if let detail = next.detail {
                            Text(detail)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .brandCard()
    }

    /// "O treino de hoje leva o desafio a 84 de 95 km", quando há corrida planejada para hoje ainda não feita.
    private func todayLine(_ challenges: MonthChallenges, sessions: [ChallengeSession]) -> String? {
        guard let volume = challenges.items.first(where: { $0.kind == .volume }), !volume.isDone,
              let spec = store.workouts.first(where: { spec in
                  spec.activity == .running && health.match(for: spec) == nil &&
                  (spec.fullDate.map { Calendar.current.isDateInToday($0) } ?? false)
              }), spec.totalMeters > 0 else { return nil }
        let after = volume.progress + spec.totalMeters
        if after >= volume.target {
            return String(localized: "O treino de hoje completa o desafio de \(Fmt.km(volume.target))")
        }
        return String(localized: "O treino de hoje leva o desafio a \(Fmt.km(after)) de \(Fmt.km(volume.target))")
    }
}

/// Só o círculo da medalha, sem textos (para linhas de lista).
struct MedalBadgeIcon: View {
    let item: Journey.Achievement
    var size: CGFloat = 46

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.25), lineWidth: size * 0.1)
            Circle()
                .trim(from: 0, to: item.unlocked ? 1 : max(0.02, min(1, item.progress)))
                .stroke(item.tint, style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Image(systemName: item.icon)
                .font(.system(size: size * 0.38, weight: .bold))
                .foregroundStyle(item.tint)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Aba Você → Medalhas

/// Desafios do mês em detalhe, medalhas dos meses anteriores e marcos permanentes.
struct MedalsSections: View {
    @Environment(HealthStore.self) private var health

    var body: some View {
        let sessions = Journey.sessions(health.entries)
        let current = MonthChallenges.make(month: Date(), sessions: sessions)
        let past = MonthChallenges.history(before: Date(), months: 11, sessions: sessions)

        Section {
            ForEach(current.items) { item in
                HStack(spacing: 14) {
                    ChallengeRing(challenge: item, size: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.headline.weight(.heavy))
                        Text(item.explanation)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Text(item.isDone ? String(localized: "Concluído") : remainingText(item))
                            .font(.footnote.weight(.heavy))
                            .foregroundStyle(item.isDone ? Brand.successText : Color.primary)
                    }
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
        } header: {
            Text("Desafios de \(current.monthName)")
        } footer: {
            Text("\(current.medalStatus) Um desafio = bronze, dois = prata, três = ouro. As metas saem dos seus últimos 3 meses e mudam todo mês.")
        }

        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    MonthMedal(medal: current.medal, month: current.month, current: true)
                    ForEach(past, id: \.month) { month in
                        MonthMedal(medal: month.medal, month: month.month)
                    }
                }
                .padding(.vertical, 6)
            }
        } header: {
            Text("Medalhas do mês")
        }

        Section {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 16) {
                ForEach(Journey.achievements(health.entries)) { item in
                    MedalBadge(item: item)
                }
            }
            .padding(.vertical, 8)
        } header: {
            Text("Marcos")
        } footer: {
            Text("Os marcos não acabam: depois de cada um, aparece o próximo.")
        }
    }

    private func remainingText(_ item: MonthChallenge) -> String {
        switch item.kind {
        case .volume, .longRun: return String(localized: "faltam \(Fmt.km(item.remaining))")
        default: return String(localized: "faltam \(Int(item.remaining.rounded(.up)))")
        }
    }
}

// MARK: - Abrir a aba Você numa parte

enum YouSection: String, CaseIterable, Identifiable {
    case evolution, medals, records
    var id: String { rawValue }

    var label: String {
        switch self {
        case .evolution: return String(localized: "Evolução")
        case .medals: return String(localized: "Medalhas")
        case .records: return String(localized: "Recordes")
        }
    }
}

extension EnvironmentValues {
    /// Abre a aba Você numa das partes (ex.: "Ver" nos desafios da aba Hoje).
    @Entry var openYou: (YouSection) -> Void = { _ in }
}
