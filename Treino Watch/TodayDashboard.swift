import SwiftUI

/// Aba Hoje, abaixo do treino do dia: sequência, meta da semana e sono em uma linha de chips (o detalhe fica em
/// Você → Evolução) e a sugestão da semana, só quando ela vira uma ação.
/// Antes era um painel grande no topo (saudação, anel da meta, cartão do sono) que empurrava o treino do dia para baixo.
struct TodayDashboard: View {
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health
    @Environment(SleepStore.self) private var sleep
    @Environment(\.openYou) private var openYou
    @AppStorage("sugestaoDispensada") private var dismissedSuggestion = ""
    /// Última ação de sugestão aplicada, enquanto ainda dá para desfazer.
    @State private var undoAction: (label: String, run: () -> Void)?

    var body: some View {
        let goal = Journey.weekGoal(health: health, plan: store.workouts)
        let streak = Journey.streakWeeks(health.entries)
        VStack(alignment: .leading, spacing: 12) {
            ChipFlow {
                if streak > 0 {
                    chip(streak == 1 ? String(localized: "1 semana com treino") : String(localized: "\(streak) semanas seguidas"),
                         icon: "flame.fill", foreground: Brand.onAccentSoft, background: Brand.accentSoft)
                        .accessibilityLabel(String(localized: "\(streak) semanas seguidas com treino"))
                }
                chip(goalText(goal), icon: "target", foreground: .primary, background: Color(.secondarySystemGroupedBackground))
                    .accessibilityLabel(String(localized: "Meta da semana: \(goal.done) de \(goal.planned) treinos"))
                if let night = sleep.lastNight {
                    chip(sleepText(night), icon: "bed.double.fill", foreground: .primary, background: Color(.secondarySystemGroupedBackground))
                }
            }

            if let undoAction {
                HStack {
                    Label(undoAction.label, systemImage: "checkmark.circle.fill")
                    Spacer()
                    Button("Desfazer") {
                        undoAction.run()
                        self.undoAction = nil
                    }
                    .font(.subheadline.weight(.heavy))
                    .frame(minHeight: 44)
                }
                .font(.subheadline.weight(.semibold))
                .brandCard(padding: 12)
                .task(id: undoAction.label) {
                    // Some sozinho depois de um tempo; o treino continua editável pelo cartão dele.
                    try? await Task.sleep(for: .seconds(8))
                    if !Task.isCancelled { self.undoAction = nil }
                }
            }

            if let suggestion {
                suggestionCard(suggestion)
            }
        }
    }

    private func goalText(_ goal: Journey.WeekGoal) -> String {
        let count = String(localized: "\(goal.done) de \(goal.planned) treinos")
        guard goal.metersPlanned > 0 else { return count }
        return count + " · " + String(localized: "\(Fmt.km(goal.metersDone)) de \(Fmt.km(goal.metersPlanned))")
    }

    private func sleepText(_ night: SleepNight) -> String {
        let slept = String(localized: "Dormiu \(SleepMath.hoursMinutes(night.asleep))")
        guard let normal = sleep.baseline else { return slept }
        let difference = night.asleep - normal
        if abs(difference) < 20 * 60 { return slept + ", " + String(localized: "no seu normal") }
        let gap = SleepMath.hoursMinutes(abs(difference))
        return slept + ", " + (difference < 0 ? String(localized: "\(gap) abaixo do normal") : String(localized: "\(gap) acima do normal"))
    }

    /// Chip que abre Você → Evolução (meta, sequência e sono em detalhe).
    private func chip(_ text: String, icon: String, foreground: Color, background: Color) -> some View {
        Button {
            openYou(.evolution)
        } label: {
            Label(text, systemImage: icon)
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(foreground)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(background, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint(String(localized: "Abre a sua evolução"))
    }

    // MARK: - Sugestão

    private var weekKey: String { Fmt.fixed(Week.start(of: Date()), "yyyy-MM-dd") }

    /// A primeira observação desta semana que vira ação (as que só informam ficam em Você → Evolução).
    private var suggestion: Insight? {
        let all = Insights.make(health: health, plan: store.workouts, store: store).filter { $0.tone == .warning }
        guard let pick = all.first(where: { $0.action != nil }) else { return nil }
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
                        if let undo = action.undo {
                            undoAction = (String(localized: "Treino encurtado."), undo)
                        }
                        dismissedSuggestion = "\(weekKey)|\(insight.id)"
                    }
                    .buttonStyle(NavyButtonStyle())
                }
                Button("Agora não") {
                    withAnimation { dismissedSuggestion = "\(weekKey)|\(insight.id)" }
                }
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Brand.onWarningSoft)
                .padding(.horizontal, 14)
                .frame(minHeight: 46)
                .background(Brand.onWarningSoft.opacity(0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .foregroundStyle(Brand.onWarningSoft)
        .brandCard(Brand.warningSoft)
    }
}

/// Saudação pequena no alto da aba Hoje.
struct TodayGreeting: View {
    @Environment(AccountStore.self) private var account

    var body: some View {
        let hour = Calendar.current.component(.hour, from: Date())
        let name = account.user?.nome.split(separator: " ").first.map(String.init)
        let base = hour < 12 ? String(localized: "Bom dia") : hour < 18 ? String(localized: "Boa tarde") : String(localized: "Boa noite")
        let greeting = name.flatMap { $0.isEmpty ? nil : "\(base), \($0)" } ?? base
        Text(greeting + " · " + Fmt.format(Date(), "EEEE, d MMMM"))
            .font(.subheadline.weight(.bold))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Chips que quebram linha quando não cabem.
struct ChipFlow<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        FlowLayout(spacing: 8) { content }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(bounds.width, subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
                x += min(size.width, bounds.width) + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(_ maxWidth: CGFloat, _ subviews: Subviews) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat, height: CGFloat)] = []
        var current: (items: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            let width = min(size.width, maxWidth)
            let needed = current.items.isEmpty ? width : current.width + spacing + width
            if needed > maxWidth, !current.items.isEmpty {
                rows.append(current)
                current = ([index], width, size.height)
            } else {
                current = (current.items + [index], needed, max(current.height, size.height))
            }
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}
