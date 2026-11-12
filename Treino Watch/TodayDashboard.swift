import SwiftUI

/// Topo da aba Hoje: saudação, sequência de semanas, meta da semana e a sugestão que vira ação.
struct TodayDashboard: View {
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health
    @Environment(AccountStore.self) private var account
    @Environment(SleepStore.self) private var sleep
    @AppStorage("sugestaoDispensada") private var dismissedSuggestion = ""

    var body: some View {
        let goal = Journey.weekGoal(health: health, plan: store.workouts)
        let streak = Journey.streakWeeks(health.entries)
        VStack(spacing: 14) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Fmt.format(Date(), "EEEE, d MMMM").capitalized(with: Fmt.locale))
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text(greeting)
                        .font(.title.weight(.black))
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                }
                Spacer()
                if streak > 0 {
                    Label(streak == 1 ? String(localized: "1 semana") : String(localized: "\(streak) semanas"),
                          systemImage: "flame.fill")
                        .font(.subheadline.weight(.heavy))
                        .foregroundStyle(Brand.peachText)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Brand.peach, in: Capsule())
                        .accessibilityLabel(String(localized: "\(streak) semanas seguidas com treino"))
                }
            }

            goalCard(goal)

            if let night = sleep.lastNight {
                sleepCard(night)
            }

            if let suggestion = suggestion {
                suggestionCard(suggestion)
            }
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let name = account.user?.nome.split(separator: " ").first.map(String.init)
        let base = hour < 12 ? String(localized: "Bom dia") : hour < 18 ? String(localized: "Boa tarde") : String(localized: "Boa noite")
        if let name, !name.isEmpty { return "\(base), \(name)" }
        return base
    }

    // MARK: - Meta da semana

    private func goalCard(_ goal: Journey.WeekGoal) -> some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Brand.navyTrack, lineWidth: 10)
                Circle()
                    .trim(from: 0, to: goal.fraction)
                    .stroke(Brand.lime, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 0) {
                    Text(verbatim: "\(goal.done)/\(goal.planned)")
                        .font(.title2.weight(.black))
                    Text("treinos")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Brand.navyMuted)
                }
            }
            .frame(width: 88, height: 88)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(String(localized: "Meta da semana: \(goal.done) de \(goal.planned) treinos"))

            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Meta da semana")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Brand.navyMuted)
                    Text(goal.metersPlanned > 0
                         ? String(localized: "\(Fmt.km(goal.metersDone)) de \(Fmt.km(goal.metersPlanned))")
                         : Fmt.km(goal.metersDone))
                        .font(.title3.weight(.black))
                }
                HStack(spacing: 5) {
                    ForEach(goal.days, id: \.date) { day in
                        Text(Fmt.format(day.date, "EEEEE").uppercased())
                            .font(.caption2.weight(.heavy))
                            .frame(width: 26, height: 26)
                            .foregroundStyle(day.state == .done ? Brand.navy : .white)
                            .background(Circle().fill(day.state == .done ? Brand.lime : day.state == .planned ? Color.clear : Brand.navyTrack))
                            .overlay(Circle().strokeBorder(day.state == .planned ? Brand.lime : Color.clear, lineWidth: 2))
                    }
                }
                .accessibilityHidden(true)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .brandCard(Brand.navy, padding: 18)
    }

    // MARK: - Sono

    /// Noite passada contra o normal da pessoa. Só informa; as sugestões de ajuste vêm em outra fase.
    private func sleepCard(_ night: SleepNight) -> some View {
        let recent = Array(sleep.nights.suffix(7))
        let longest = max(recent.map(\.asleep).max() ?? 1, sleep.baseline ?? 0, 1)
        return HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Label("Sono", systemImage: "bed.double.fill")
                    .font(.footnote.weight(.heavy))
                    .foregroundStyle(.secondary)
                Text("Dormiu \(SleepMath.hoursMinutes(night.asleep))")
                    .font(.title3.weight(.black))
                Text(sleepComparison(night))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(recent) { item in
                    Capsule()
                        .fill(item.day == night.day ? Color.accentColor : Color.secondary.opacity(0.35))
                        .frame(width: 7, height: max(6, 44 * item.asleep / longest))
                }
            }
            .frame(height: 44, alignment: .bottom)
            .accessibilityHidden(true)
        }
        .brandCard()
        .accessibilityElement(children: .combine)
    }

    private func sleepComparison(_ night: SleepNight) -> String {
        guard let normal = sleep.baseline else {
            let left = sleep.nightsUntilBaseline
            return left > 0 ? String(localized: "Faltam \(left) noites para o app conhecer o seu normal.")
                            : String(localized: "O app ainda está conhecendo o seu normal.")
        }
        let difference = night.asleep - normal
        let text = SleepMath.hoursMinutes(normal)
        if abs(difference) < 20 * 60 { return String(localized: "Perto do seu normal de \(text).") }
        let gap = SleepMath.hoursMinutes(abs(difference))
        return difference < 0 ? String(localized: "\(gap) abaixo do seu normal de \(text).")
                              : String(localized: "\(gap) acima do seu normal de \(text).")
    }

    // MARK: - Sugestão

    private var weekKey: String { Fmt.fixed(Week.start(of: Date()), "yyyy-MM-dd") }

    /// A primeira observação que pede atenção nesta semana (com ação, quando existe uma).
    private var suggestion: Insight? {
        let all = Insights.make(health: health, plan: store.workouts, store: store).filter { $0.tone == .warning }
        guard let pick = all.first(where: { $0.action != nil }) ?? all.first else { return nil }
        return dismissedSuggestion == "\(weekKey)|\(pick.id)" ? nil : pick
    }

    private func suggestionCard(_ insight: Insight) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: insight.icon)
                    .font(.title3.weight(.bold))
                VStack(alignment: .leading, spacing: 2) {
                    Text(insight.title)
                        .font(.headline.weight(.heavy))
                    Text(insight.detail)
                        .font(.subheadline)
                        .opacity(0.85)
                }
            }
            HStack(spacing: 8) {
                if let action = insight.action {
                    Button(action.label) {
                        action.perform()
                        dismissedSuggestion = "\(weekKey)|\(insight.id)"
                    }
                    .buttonStyle(NavyButtonStyle())
                }
                Button("Agora não") {
                    withAnimation { dismissedSuggestion = "\(weekKey)|\(insight.id)" }
                }
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Brand.amberText)
                .padding(.horizontal, 14)
                .frame(minHeight: 46)
                .background(Color.orange.opacity(0.25), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .foregroundStyle(Brand.amberText)
        .brandCard(Brand.amber)
    }
}
