import SwiftUI

/// Topo da aba Hoje: saudação, sequência de semanas, meta da semana e a sugestão que vira ação.
struct TodayDashboard: View {
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health
    @Environment(AccountStore.self) private var account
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
