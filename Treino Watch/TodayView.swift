import SwiftUI
import WorkoutKit

/// Aba "Hoje": foco num dia. No topo, a faixa com os 7 dias da semana (hoje selecionado por
/// padrão); tocar num dia mostra os detalhes dele. Deslizar a faixa ou usar as setas troca de semana.
struct TodayView: View {
    @Binding var selectedDay: Date
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health

    @State private var editor: EditorRequest?
    @State private var moving: WorkoutSpec?

    private var title: String {
        Calendar.current.isDateInToday(selectedDay) ? String(localized: "Hoje") : Fmt.dayTitle(selectedDay).capitalized
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                WeekStrip(selectedDay: $selectedDay)
                    .padding(.horizontal)
                    .padding(.bottom, 10)
                    .background(Brand.surface)

                Divider()

                ScrollView {
                    // Ordem (revisão de UX de 15/11): o treino do dia primeiro; depois sequência, meta e sono em chips,
                    // a sugestão que vira ação, os desafios do mês e o próximo treino.
                    VStack(spacing: 14) {
                        let isToday = Calendar.current.isDateInToday(selectedDay)
                        if isToday {
                            TodayGreeting()
                        }
                        // Avisos de mudança no plano vêm antes: explicam o treino que aparece logo abaixo.
                        NoticesCard()
                        // Mudança em treino de treinador esperando o motivo.
                        ReasonNeededCard()
                        DayWorkouts(day: selectedDay, editor: $editor, moving: $moving)
                        if isToday {
                            TodayDashboard()
                            // Desafios do mês logo abaixo do treino do dia: ao ver o treino, vê quanto ele vale.
                            ChallengesCard()
                        }
                        DayFooter(day: selectedDay)
                    }
                    .padding()
                }
                .background(Brand.background)
                .refreshable {
                    await health.load()
                    await store.refreshAll(health: health)
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    NewWorkoutMenu(day: selectedDay, onPick: { editor = $0 }) {
                        Label("Novo treino", systemImage: "plus")
                    }
                }
            }
            .sheet(item: $editor) { request in
                WorkoutEditorView(spec: request.spec, isNew: request.isNew)
            }
            .sheet(item: $moving) { spec in
                MoveSheet(spec: spec)
            }
        }
    }
}

/// Faixa com os dias da semana do dia selecionado.
private struct WeekStrip: View {
    @Binding var selectedDay: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health

    private var weekStart: Date { Week.start(of: selectedDay) }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button {
                    shift(-7)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Semana anterior")
                Spacer()
                Text(Week.rangeText(from: weekStart))
                    .font(.subheadline.weight(.semibold))
                if !Week.contains(Date(), weekStart: weekStart) || !Calendar.current.isDateInToday(selectedDay) {
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy) {
                            selectedDay = Calendar.current.startOfDay(for: Date())
                        }
                    } label: {
                        // A cápsula continua pequena; a área de toque tem 44 pt.
                        Text("Hoje")
                            .font(.caption.weight(.heavy))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Brand.fill, in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Voltar para hoje")
                }
                Spacer()
                Button {
                    shift(7)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Próxima semana")
            }

            HStack(spacing: 4) {
                ForEach(Week.days(from: weekStart), id: \.self) { day in
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy) { selectedDay = day }
                    } label: {
                        DayCell(day: day,
                                isSelected: Calendar.current.isDate(day, inSameDayAs: selectedDay),
                                workouts: store.workouts(on: day))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 30)
                .onEnded { value in
                    if value.translation.width < -50 {
                        shift(7)
                    } else if value.translation.width > 50 {
                        shift(-7)
                    }
                }
        )
    }

    private func shift(_ days: Int) {
        guard let d = Calendar.current.date(byAdding: .day, value: days, to: selectedDay) else { return }
        withAnimation(reduceMotion ? nil : .snappy) { selectedDay = d }
    }
}

/// Um dia na faixa: dia da semana, número e um ponto por treino.
private struct DayCell: View {
    let day: Date
    let isSelected: Bool
    let workouts: [WorkoutSpec]
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health

    private var isToday: Bool { Calendar.current.isDateInToday(day) }

    var body: some View {
        VStack(spacing: 4) {
            Text(Fmt.format(day, "EEE").prefix(3).uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isToday ? Color.accentColor : Color.secondary)
            Text(Fmt.format(day, "d"))
                .font(.callout.weight(.bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 34, height: 34)
                .background(Circle().fill(isSelected ? Color.accentColor : Color.clear))
                .overlay(Circle().strokeBorder(isToday && !isSelected ? Color.accentColor : Color.clear, lineWidth: 1.5))
                .foregroundStyle(isSelected ? Brand.onAccent : Color.primary)
            HStack(spacing: 3) {
                ForEach(workouts.prefix(3)) { spec in
                    // Feito ganha um ✓ (não só a cor verde), para quem não distingue cores.
                    if store.status(for: spec, health: health) == .done {
                        Image(systemName: "checkmark")
                            .font(.system(size: 8, weight: .black))
                            .foregroundStyle(Brand.successText)
                            .frame(width: 8, height: 8)
                    } else {
                        Circle()
                            .fill(dotColor(spec))
                            .frame(width: 6, height: 6)
                    }
                }
            }
            .frame(height: 8)
        }
        .frame(maxWidth: .infinity)
        // Sete dias lado a lado: acima deste tamanho de letra o número não cabe no círculo (virava "…").
        // O VoiceOver lê o dia inteiro, e o dia escolhido aparece por extenso logo abaixo da faixa.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(Fmt.dayTitle(day)), \(workouts.count) treino(s)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func dotColor(_ spec: WorkoutSpec) -> Color {
        let status = store.status(for: spec, health: health)
        if status == .done { return Brand.successText }
        if status == .skipped { return Color.secondary.opacity(0.5) }
        return spec.activity.tint
    }
}

/// Treinos do dia selecionado. O de hoje, ainda por fazer, aparece em destaque.
private struct DayWorkouts: View {
    let day: Date
    @Binding var editor: EditorRequest?
    @Binding var moving: WorkoutSpec?
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health

    @Environment(AccountStore.self) private var account

    private var isPast: Bool { day < Calendar.current.startOfDay(for: Date()) }
    private var hasCoach: Bool { !(account.people?.coaches.isEmpty ?? true) }

    var body: some View {
        let list = store.workouts(on: day)
        VStack(alignment: .leading, spacing: 14) {
            if list.isEmpty {
                // Dia vazio não é descanso: descanso é o que alguém programou (cartão "Dia de descanso").
                VStack(alignment: .leading, spacing: 10) {
                    Label(isPast ? "Nenhum treino neste dia" : "Sem treino programado", systemImage: "calendar.badge.exclamationmark")
                        .font(.title3.weight(.bold))
                    if !isPast {
                        Text(hasCoach ? "Seu professor ainda não mandou nada para este dia. Se for folga, ele pode marcar como descanso."
                                      : "Se for folga, marque como descanso para o plano ficar completo.")
                            .foregroundStyle(.secondary)
                        Button {
                            editor = .new(.rest, on: day)
                        } label: {
                            Label("Marcar como descanso", systemImage: "bed.double.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                        }
                        NewWorkoutMenu(day: day, onPick: { editor = $0 }) {
                            Label("Criar um treino neste dia", systemImage: "plus.circle.fill")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                }
                .brandCard(padding: 18)
            } else {
                ForEach(list) { spec in
                    WorkoutFullCard(spec: spec, editor: $editor, moving: $moving,
                                    featured: Calendar.current.isDateInToday(day) && health.match(for: spec) == nil
                                        && store.skip(for: spec) == nil)
                }
                NewWorkoutMenu(day: day, onPick: { editor = $0 }) {
                    Label("Adicionar outro treino neste dia", systemImage: "plus")
                        .font(.footnote.weight(.semibold))
                }
            }
        }
    }
}

/// Fim do dia selecionado: o próximo treino e a mensagem da sincronização.
private struct DayFooter: View {
    let day: Date
    @Environment(PlanStore.self) private var store

    private var isPast: Bool { day < Calendar.current.startOfDay(for: Date()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let next = store.nextWorkout(after: day), !isPast {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Próximo treino")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    NavigationLink {
                        WorkoutDetailView(id: next.id)
                    } label: {
                        WorkoutRow(spec: next, showsDragHandle: false)
                    }
                    .buttonStyle(.plain)
                    if let date = next.fullDate {
                        Text(Fmt.dayTitle(date).capitalized)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let message = store.syncMessage {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
