import SwiftUI
import UniformTypeIdentifiers

/// Aba "Plano": todas as semanas numa rolagem contínua, um dia por linha; abre na semana atual.
/// Tocar num treino abre a tela dele; tocar na data abre esse dia na aba Hoje.
/// Arrastar um treino para outro dia (de qualquer semana) move e reenvia ao relógio.
struct WeekView: View {
    @Binding var selectedDay: Date
    @Binding var tab: Int
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health

    @State private var scrollToToday = 0
    @State private var didInitialScroll = false
    @State private var targetedDay: Date?
    @State private var editor: EditorRequest?
    @State private var moving: WorkoutSpec?
    @State private var showImporter = false
    @State private var showUndated = false
    @State private var shareURL: URL?

    /// Da semana mais antiga com treino (no máximo 8 para trás) até 16 semanas à frente ou a última com treino.
    private var weekStarts: [Date] {
        let current = Week.start(of: Date())
        let calendar = Calendar.current
        let dated = store.workouts.compactMap(\.fullDate).map { Week.start(of: $0) }
        let earliest = max(dated.min() ?? current, calendar.date(byAdding: .day, value: -56, to: current) ?? current)
        let latest = max(dated.max() ?? current, calendar.date(byAdding: .day, value: 112, to: current) ?? current)
        var list: [Date] = []
        var week = min(earliest, current)
        while week <= latest, list.count < 80 {
            list.append(week)
            // Meio-dia do 7º dia seguinte, para a virada de horário não tirar a semana do lugar.
            guard let next = calendar.date(byAdding: .hour, value: 7 * 24 + 12, to: week) else { break }
            week = Week.start(of: next)
        }
        return list
    }

    private func workouts(inWeek start: Date) -> [WorkoutSpec] {
        Week.days(from: start).flatMap { store.workouts(on: $0) }
    }

    private var currentWeekWorkouts: [WorkoutSpec] { workouts(inWeek: Week.start(of: Date())) }

    private var allowedTypes: [UTType] {
        var types: [UTType] = [.commaSeparatedText, .plainText]
        if let xlsx = UTType("org.openxmlformats.spreadsheetml.sheet") {
            types.insert(xlsx, at: 0)
        }
        return types
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 14) {
                        if !store.issues.isEmpty {
                            IssuesBox(issues: store.issues)
                        }

                        // Cada semana é um bloco só, para a rolagem achar a semana pelo id.
                        ForEach(weekStarts, id: \.self) { start in
                            VStack(spacing: 6) {
                                weekHeader(start)
                                ForEach(Week.days(from: start), id: \.self) { day in
                                    dayRow(day)
                                }
                            }
                        }

                        if !store.undatedWorkouts.isEmpty {
                            Button {
                                showUndated = true
                            } label: {
                                Label("\(store.undatedWorkouts.count) treino(s) sem data", systemImage: "tray")
                                    .font(.footnote.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            }
                        }

                        if let message = store.statusMessage ?? store.syncMessage {
                            Text(message)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 4)
                }
                .onAppear {
                    // Só na primeira vez: voltar da tela de um treino não tira a pessoa da semana em que estava.
                    guard !didInitialScroll else { return }
                    didInitialScroll = true
                    proxy.scrollTo(Week.start(of: selectedDay), anchor: .top)
                }
                .onChange(of: selectedDay) { _, day in
                    // Mantém o Plano na mesma semana do dia aberto na aba Hoje.
                    proxy.scrollTo(Week.start(of: day), anchor: .top)
                }
                .onChange(of: scrollToToday) {
                    withAnimation { proxy.scrollTo(Week.start(of: Date()), anchor: .top) }
                }
            }
            .background(Brand.background)
            .navigationTitle("Plano")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarLeading) {
                    Button("Hoje") { scrollToToday += 1 }
                        .accessibilityLabel("Ir para esta semana")
                    if let shareURL {
                        ShareLink(item: shareURL) {
                            Label("Compartilhar esta semana", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        showImporter = true
                    } label: {
                        Label("Importar planilha", systemImage: "square.and.arrow.down")
                    }
                    NewWorkoutMenu(day: Date(), onPick: { editor = $0 }) {
                        Label("Novo treino", systemImage: "plus")
                    }
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: allowedTypes) { result in
                switch result {
                case .success(let url):
                    store.importFile(at: url)
                case .failure(let error):
                    store.statusMessage = error.localizedDescription
                }
            }
            .sheet(item: $editor) { request in
                WorkoutEditorView(spec: request.spec, isNew: request.isNew)
            }
            .sheet(item: $moving) { spec in
                MoveSheet(spec: spec)
            }
            .sheet(isPresented: $showUndated) {
                UndatedSheet()
            }
            .refreshable {
                await health.load()
                await store.refreshAll(health: health)
            }
            .onChange(of: currentWeekWorkouts.map(\.id), initial: true) {
                updateShareFile()
            }
        }
    }

    private func dayRow(_ day: Date) -> some View {
        WeekDayRow(
            day: day,
            isTargeted: targetedDay == day,
            onOpen: {
                selectedDay = day
                tab = 0
            },
            editor: $editor,
            moving: $moving
        )
        .dropDestination(for: String.self) { items, _ in
            guard let first = items.first, let id = UUID(uuidString: first) else { return false }
            store.move(id, to: day)
            return true
        } isTargeted: { inside in
            if inside {
                targetedDay = day
            } else if targetedDay == day {
                targetedDay = nil
            }
        }
    }

    private func weekHeader(_ start: Date) -> some View {
        let list = workouts(inWeek: start)
        let planned = list.reduce(0.0) { $0 + $1.totalMeters }
        let done = list.compactMap { health.match(for: $0)?.meters }.reduce(0, +)
        let runs = list.filter { $0.activity == .running }.count
        let strength = list.filter { $0.activity == .strength }.count
        var parts: [String] = []
        if list.isEmpty {
            parts.append(String(localized: "Sem treinos"))
        } else {
            parts.append(String(localized: "\(Fmt.km(planned)) planejados"))
            if done > 0 { parts.append(String(localized: "\(Fmt.km(done)) feitos")) }
            parts.append(runs == 1 ? String(localized: "1 corrida") : String(localized: "\(runs) corridas"))
            if strength > 0 { parts.append(String(localized: "\(strength) força")) }
        }
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(Week.rangeText(from: start))
                    .font(.headline.weight(.heavy))
                if Week.contains(Date(), weekStart: start) {
                    Text("Esta semana")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Brand.ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Brand.primary, in: Capsule())
                }
            }
            Text(parts.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 8)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func updateShareFile() {
        let list = currentWeekWorkouts
        if list.isEmpty {
            shareURL = nil
        } else {
            shareURL = try? PlanExporter.fileURL(for: list, name: "Treinos semana de \(Fmt.format(Week.start(of: Date()), "dd-MM"))")
        }
    }
}

/// Um dia em uma linha: data à esquerda e uma linha por treino.
private struct WeekDayRow: View {
    let day: Date
    let isTargeted: Bool
    let onOpen: () -> Void
    @Binding var editor: EditorRequest?
    @Binding var moving: WorkoutSpec?
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health

    private var isToday: Bool { Calendar.current.isDateInToday(day) }
    private var isPast: Bool { day < Calendar.current.startOfDay(for: Date()) }

    var body: some View {
        let list = store.workouts(on: day)
        HStack(alignment: .center, spacing: 10) {
            Button(action: onOpen) {
                VStack(spacing: 0) {
                    Text(Fmt.format(day, "EEE").prefix(3).uppercased())
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(isToday ? Color.accentColor : Color.secondary)
                    Text(Fmt.format(day, "d"))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(isToday ? Color.accentColor : Color.primary)
                }
                // Com letra grande a coluna cresce em vez de quebrar "SEG" letra por letra.
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .frame(minWidth: 36)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Fmt.format(day, "EEEE, d 'de' MMMM"))
            .accessibilityHint("Abre este dia na aba Hoje")

            if list.isEmpty {
                Text(isTargeted ? "Solte aqui" : "Sem treino")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(list) { spec in
                        NavigationLink {
                            WorkoutDetailView(id: spec.id)
                        } label: {
                            line(spec)
                        }
                        .buttonStyle(.plain)
                            .draggable(spec.id.uuidString) {
                                Label(spec.name, systemImage: Fmt.activityIcon(spec.activity))
                                    .padding(8)
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                            }
                            .contextMenu {
                                Button {
                                    editor = .edit(spec)
                                } label: {
                                    Label("Editar", systemImage: "pencil")
                                }
                                Button {
                                    editor = .duplicate(spec)
                                } label: {
                                    Label("Duplicar", systemImage: "plus.square.on.square")
                                }
                                Button {
                                    moving = spec
                                } label: {
                                    Label("Mover para…", systemImage: "calendar")
                                }
                                Button(role: .destructive) {
                                    store.delete(spec.id)
                                } label: {
                                    Label("Apagar", systemImage: "trash")
                                }
                            }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(minHeight: 54)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isTargeted ? Color.accentColor.opacity(0.12) : Brand.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isTargeted ? Color.accentColor : (isToday ? Color.accentColor.opacity(0.6) : Color.clear),
                              style: StrokeStyle(lineWidth: isTargeted ? 2 : 1.5, dash: isTargeted ? [6] : []))
        )
        .opacity(isPast ? 0.7 : 1)
    }

    private func line(_ spec: WorkoutSpec) -> some View {
        let status = store.status(for: spec, health: health)
        return HStack(spacing: 6) {
            Image(systemName: Fmt.activityIcon(spec.activity))
                .font(.caption)
                .foregroundStyle(spec.activity.tint)
                .frame(width: 18)
            Text(spec.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            if spec.activity == .running && spec.totalMeters > 0 {
                Text(Fmt.km(spec.totalMeters))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            Spacer(minLength: 4)
            if !spec.isRest {
                Image(systemName: status.icon)
                    .font(.caption)
                    .foregroundStyle(status.color)
                    .accessibilityLabel(status.label)
            }
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 32)
        .contentShape(Rectangle())
    }
}

/// Treinos sem data (avulsos), para abrir no relógio ou arrastar para a semana.
private struct UndatedSheet: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List { Group {
                ForEach(store.undatedWorkouts) { spec in
                    NavigationLink {
                        WorkoutDetailView(id: spec.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(spec.name)
                            Text(Fmt.summary(spec))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { offsets in
                    let ids = offsets.map { store.undatedWorkouts[$0].id }
                    ids.forEach { store.delete($0) }
                }
            }
            // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
            .listRowBackground(Brand.surface)
            .tint(Color.accentColor)
            }
            .scrollContentBackground(.hidden)
            .background(Brand.background)
            .navigationTitle("Sem data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { dismiss() }
                }
            }
        }
    }
}

/// Escolher outro dia e hora para o treino (alternativa a arrastar).
struct MoveSheet: View {
    let spec: WorkoutSpec
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()

    var body: some View {
        NavigationStack {
            Form { Group {
                DatePicker("Dia e hora", selection: $date)
                    .datePickerStyle(.graphical)
            }
            // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
            .listRowBackground(Brand.surface)
            .tint(Color.accentColor)
            }
            .scrollContentBackground(.hidden)
            .background(Brand.background)
            .navigationTitle(spec.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Mover") {
                        store.setDate(spec.id, to: date)
                        dismiss()
                    }
                }
            }
            .onAppear {
                date = spec.fullDate ?? Date()
            }
        }
        .presentationDetents([.large])
    }
}

/// Avisos da última importação (fechado ocupa uma linha).
struct IssuesBox: View {
    let issues: [ParseIssue]

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(issues) { issue in
                    Text((issue.row.map { String(localized: "Linha \($0): ") } ?? "") + issue.message)
                        .font(.caption)
                }
            }
            .padding(.top, 4)
        } label: {
            Label("Avisos da importação (\(issues.count))", systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(Brand.warningText)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 12))
    }
}
