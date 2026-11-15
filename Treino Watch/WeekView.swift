import SwiftUI
import UniformTypeIdentifiers

/// Aba "Semana": resumo compacto, um dia por linha, que cabe na tela sem rolar.
/// Arrastar um treino para outro dia move e reenvia ao relógio. Tocar num dia abre esse dia na aba Hoje.
struct WeekView: View {
    @Binding var selectedDay: Date
    @Binding var tab: Int
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health

    @State private var weekStart = Week.start(of: Date())
    @State private var targetedDay: Date?
    @State private var editor: EditorRequest?
    @State private var moving: WorkoutSpec?
    @State private var showImporter = false
    @State private var showUndated = false
    @State private var shareURL: URL?

    private var days: [Date] { Week.days(from: weekStart) }
    private var weekWorkouts: [WorkoutSpec] { days.flatMap { store.workouts(on: $0) } }
    private var isCurrentWeek: Bool { Week.contains(Date(), weekStart: weekStart) }

    private var allowedTypes: [UTType] {
        var types: [UTType] = [.commaSeparatedText, .plainText]
        if let xlsx = UTType("org.openxmlformats.spreadsheetml.sheet") {
            types.insert(xlsx, at: 0)
        }
        return types
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 6) {
                    header

                    if !store.issues.isEmpty {
                        IssuesBox(issues: store.issues)
                    }

                    ForEach(days, id: \.self) { day in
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

                    if !store.undatedWorkouts.isEmpty {
                        Button {
                            showUndated = true
                        } label: {
                            Label("\(store.undatedWorkouts.count) treino(s) sem data", systemImage: "tray")
                                .font(.footnote.weight(.semibold))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.top, 4)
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
                .padding(.top, 4)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Plano")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if let shareURL {
                        ShareLink(item: shareURL) {
                            Label("Compartilhar semana", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        showImporter = true
                    } label: {
                        Label("Importar planilha", systemImage: "square.and.arrow.down")
                    }
                    NewWorkoutMenu(day: isCurrentWeek ? Date() : weekStart, onPick: { editor = $0 }) {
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
            .onChange(of: weekWorkouts.map(\.id), initial: true) {
                updateShareFile()
            }
            .onChange(of: weekStart) {
                updateShareFile()
            }
            .onChange(of: selectedDay) { _, day in
                // Mantém a Semana na mesma semana do dia aberto na aba Hoje.
                weekStart = Week.start(of: day)
            }
        }
    }

    private var header: some View {
        let planned = weekWorkouts.reduce(0.0) { $0 + $1.totalMeters }
        let done = weekWorkouts.compactMap { health.match(for: $0)?.meters }.reduce(0, +)
        let runs = weekWorkouts.filter { $0.activity == .running }.count
        let strength = weekWorkouts.filter { $0.activity == .strength }.count
        var parts = [String(localized: "\(Fmt.km(planned)) planejados")]
        if done > 0 { parts.append(String(localized: "\(Fmt.km(done)) feitos")) }
        parts.append(runs == 1 ? String(localized: "1 corrida") : String(localized: "\(runs) corridas"))
        if strength > 0 { parts.append(String(localized: "\(strength) força")) }
        return VStack(spacing: 4) {
            HStack {
                Button {
                    shiftWeek(-1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Semana anterior")
                Spacer()
                Text(Week.rangeText(from: weekStart))
                    .font(.headline.weight(.heavy))
                if !isCurrentWeek {
                    Button("Hoje") {
                        weekStart = Week.start(of: Date())
                    }
                    .font(.caption.weight(.bold))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                Spacer()
                Button {
                    shiftWeek(1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Próxima semana")
            }
            Text(parts.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }

    private func shiftWeek(_ weeks: Int) {
        if let d = Calendar.current.date(byAdding: .day, value: 7 * weeks, to: weekStart) {
            weekStart = d
        }
    }

    private func updateShareFile() {
        let list = weekWorkouts
        if list.isEmpty {
            shareURL = nil
        } else {
            shareURL = try? PlanExporter.fileURL(for: list, name: "Treinos semana de \(Fmt.format(weekStart, "dd-MM"))")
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
            VStack(spacing: 0) {
                Text(Fmt.format(day, "EEE").prefix(3).uppercased())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(isToday ? Color.accentColor : Color.secondary)
                Text(Fmt.format(day, "d"))
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(isToday ? Color.accentColor : Color.primary)
            }
            .frame(width: 36)

            if list.isEmpty {
                Text(isTargeted ? "Solte aqui" : "Descanso")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(list) { spec in
                        line(spec)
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
                .fill(isTargeted ? Color.accentColor.opacity(0.12) : Color(.secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isTargeted ? Color.accentColor : (isToday ? Color.accentColor.opacity(0.6) : Color.clear),
                              style: StrokeStyle(lineWidth: isTargeted ? 2 : 1.5, dash: isTargeted ? [6] : []))
        )
        .opacity(isPast ? 0.7 : 1)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
    }

    private func line(_ spec: WorkoutSpec) -> some View {
        let status = store.status(for: spec, health: health)
        return HStack(spacing: 6) {
            Image(systemName: Fmt.activityIcon(spec.activity))
                .font(.caption)
                .foregroundStyle(spec.activity == .strength ? Color.purple : Color.accentColor)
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
            Image(systemName: status.icon)
                .font(.caption)
                .foregroundStyle(status.color)
                .accessibilityLabel(status.label)
        }
        .contentShape(Rectangle())
    }
}

/// Treinos sem data (avulsos), para abrir no relógio ou arrastar para a semana.
private struct UndatedSheet: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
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
            Form {
                DatePicker("Dia e hora", selection: $date)
                    .datePickerStyle(.graphical)
            }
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
                .foregroundStyle(.orange)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}
