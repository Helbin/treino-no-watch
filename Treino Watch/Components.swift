import SwiftUI
import WorkoutKit

extension SyncStatus {
    var color: Color {
        switch self {
        case .done: return Brand.successText
        case .onWatch: return Brand.infoText
        case .pending: return Brand.warningText
        case .later, .noDate, .notSynced, .skipped, .rest: return .secondary
        case .missed: return Brand.dangerText
        }
    }
}

/// Selo com a situação do treino no relógio.
struct StatusBadge: View {
    let status: SyncStatus

    var body: some View {
        Label(status.label, systemImage: status.icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(status.color)
            .labelStyle(.titleAndIcon)
    }
}

/// Linha compacta de um treino (lista da semana).
struct WorkoutRow: View {
    let spec: WorkoutSpec
    /// Falso onde a linha só abre o treino (não dá para arrastar): mostra uma seta no lugar das três barras.
    var showsDragHandle = true
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: Fmt.activityIcon(spec.activity))
                .font(.title3)
                .foregroundStyle(spec.activity.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(spec.name)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    if let d = spec.fullDate, spec.date?.hour != nil {
                        Text(Fmt.time(d))
                    }
                    Text(Fmt.summary(spec))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                StatusBadge(status: store.status(for: spec, health: health))
            }
            Spacer(minLength: 0)
            Image(systemName: showsDragHandle ? "line.3.horizontal" : "chevron.right")
                .font(showsDragHandle ? .body : .caption.weight(.bold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(Brand.surface, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(RoundedRectangle(cornerRadius: 10))
    }
}

extension EnvironmentValues {
    /// Resumo (cartão do treino de hoje): a etapa mostra só o alvo; a faixa de alerta fica nos detalhes do treino.
    @Entry var hidesStepAlert = false
}

/// Uma etapa com meta e alerta.
struct StepLine: View {
    let step: StepSpec
    // Lidos só para redesenhar quando as preferências de alerta mudam.
    @AppStorage(AlertSettings.onlyFastKey) private var onlyFast = true
    @AppStorage(AlertSettings.metricKey) private var metric = "atual"
    @AppStorage(AlertSettings.marginKey) private var margin = 10
    @Environment(\.hidesStepAlert) private var hidesAlert

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(step.kind.label) · \(Fmt.goal(step.goal))")
            if let target = Fmt.paceRange(step.pace) {
                let alert = Fmt.alertRange(step)
                Text(hidesAlert ? String(localized: "Alvo: \(target)")
                     : alert == nil ? String(localized: "Alvo: \(target) · sem alerta")
                     : alert == target ? String(localized: "Alvo: \(target)")
                     : String(localized: "Alvo: \(target) · alerta: \(alert ?? "")"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Descrição completa do treino: aquecimento, blocos (com repetições) e desaquecimento.
struct StepsDescription: View {
    let spec: WorkoutSpec

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if spec.isRest {
                if spec.notes == nil {
                    Text("Descanso programado. Descansar também é treino.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else if spec.activity == .strength {
                if spec.notes == nil {
                    Text("Treino de força. O relógio registra duração, frequência cardíaca e calorias; os exercícios ficam com você.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                if let warmup = spec.warmup {
                    StepLine(step: warmup)
                }
                ForEach(Array(spec.blocks.enumerated()), id: \.element.id) { _, block in
                    VStack(alignment: .leading, spacing: 4) {
                        if block.iterations > 1 {
                            Text("Repita \(block.iterations)×")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                        }
                        ForEach(block.steps) { step in
                            StepLine(step: step)
                        }
                    }
                    .padding(.leading, block.iterations > 1 ? 10 : 0)
                    .overlay(alignment: .leading) {
                        if block.iterations > 1 {
                            Rectangle().fill(Color.accentColor.opacity(0.4)).frame(width: 3)
                        }
                    }
                }
                if let cooldown = spec.cooldown {
                    StepLine(step: cooldown)
                }
            }
            if let notes = spec.notes, !notes.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Observações")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    Text(notes)
                        .font(.subheadline)
                }
            }
        }
    }
}

/// O que foi registrado no app Saúde para o treino.
struct DoneSummary: View {
    let entry: HealthStore.Entry
    var spec: WorkoutSpec? = nil
    /// Aba Hoje: só a linha com distância, tempo e ritmo. O resto fica nos detalhes do treino.
    var compact = false
    @Environment(HealthStore.self) private var health
    @State private var metrics: WorkoutMetrics?
    @State private var showAnalysis = false

    var body: some View {
        if compact {
            mainNumbers
        } else {
            full
        }
    }

    private var mainNumbers: some View {
        HStack(spacing: 14) {
            if let m = entry.meters, m > 0 { Text(Fmt.km(m)) }
            Text(Fmt.duration(entry.duration))
            if let p = entry.pace { Text(Fmt.paceUnit(p)) }
            if let hr = entry.averageHeartRate { Text("FC \(Int(hr.rounded()))") }
        }
        .font(.subheadline.monospacedDigit())
    }

    private var full: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Registrado no app Saúde", systemImage: "heart.text.square.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Brand.successText)
            if let source = entry.source {
                Text("Gravado por \(source)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            mainNumbers

            if let items = metrics?.items, !items.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), alignment: .leading)],
                          alignment: .leading, spacing: 10) {
                    ForEach(items, id: \.label) { item in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.label)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(item.value)
                                .font(.subheadline.weight(.medium).monospacedDigit())
                        }
                    }
                }
                .padding(.top, 8)
            }

            if entry.activity == .running {
                Button {
                    showAnalysis = true
                } label: {
                    Label("Ver análise", systemImage: "chart.xyaxis.line")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderless)
                .padding(.top, 8)
            }
        }
        .sheet(isPresented: $showAnalysis) {
            WorkoutAnalysisView(entry: entry, spec: spec)
        }
        .task(id: entry.id) {
            metrics = await health.metrics(for: entry.id)
        }
    }
}

/// Semana de segunda a domingo.
enum Week {
    static func start(of date: Date) -> Date {
        Calendar.mondayFirst.dateInterval(of: .weekOfYear, for: date)?.start ?? Calendar.current.startOfDay(for: date)
    }

    static func days(from start: Date) -> [Date] {
        (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: start) }
    }

    /// "9–15 de nov." / "Nov 9 – 15"; na virada do mês, "28 de nov. – 4 de dez." (ordem do idioma do app).
    static func rangeText(from start: Date) -> String {
        let end = Calendar.current.date(byAdding: .day, value: 6, to: start) ?? start
        let f = DateIntervalFormatter()
        f.locale = Fmt.locale
        f.dateTemplate = "dMMM"
        return f.string(from: start, to: end)
    }

    static func contains(_ date: Date, weekStart: Date) -> Bool {
        Calendar.current.isDate(start(of: date), inSameDayAs: weekStart)
    }
}

// MARK: - Descanso programado

/// Dia de descanso que alguém programou (a pessoa, o professor ou o Claude). Diferente do dia vazio, que é só
/// "sem treino programado": aqui fica claro que a folga faz parte do plano, e de quem veio.
struct RestDayCard: View {
    let spec: WorkoutSpec
    @Binding var editor: EditorRequest?
    @Binding var moving: WorkoutSpec?
    @Environment(PlanStore.self) private var store
    @State private var confirmDelete = false
    @State private var sendTo = false

    private var isDefaultName: Bool {
        TextNorm.key(spec.name) == TextNorm.key(ActivityKind.rest.label) || TextNorm.key(spec.name) == "descanso"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Dia de descanso", systemImage: "bed.double.fill")
                        .font(.title3.weight(.bold))
                    if !isDefaultName {
                        Text(spec.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    WorkoutOriginInfo(spec: spec)
                }
                Spacer()
                Menu {
                    Button {
                        editor = .edit(spec)
                    } label: {
                        Label("Editar", systemImage: "pencil")
                    }
                    Button {
                        moving = spec
                    } label: {
                        Label("Mover para…", systemImage: "calendar")
                    }
                    Button {
                        sendTo = true
                    } label: {
                        Label("Enviar para…", systemImage: "paperplane")
                    }
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Apagar", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.headline.weight(.bold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Mais opções do descanso")
            }
            if let notes = spec.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                Text(notes)
            } else {
                Text("Descanso programado. Descansar também é treino.")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .brandCard(padding: 18)
        .sheet(isPresented: $sendTo) {
            SendToPersonSheet(spec: spec)
        }
        .confirmationDialog("Apagar o descanso de \(Fmt.date(spec.date))?",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Apagar", role: .destructive) {
                store.delete(spec.id)
            }
        }
    }
}

// MARK: - Treino aberto

/// Cartão completo de um treino: situação, o que foi feito, descrição e uma ação principal.
/// `featured`: o treino de hoje ainda por fazer, em destaque (azul-marinho) no topo da aba Hoje.
struct WorkoutFullCard: View {
    let spec: WorkoutSpec
    @Binding var editor: EditorRequest?
    @Binding var moving: WorkoutSpec?
    var featured = false
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health
    @Environment(RunRecorder.self) private var recorder
    @AppStorage(TrainingDevice.key) private var trainingDevice = ""
    @State private var showPreview = false
    @State private var confirmDelete = false
    @State private var sendTo = false
    @State private var skipping = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var actionFirst: Bool { featured && dynamicTypeSize.isAccessibilitySize }

    /// Uma ação principal: com Apple Watch, abrir no relógio; sem ele, gravar com o iPhone.
    @ViewBuilder
    private func primaryAction(done: HealthStore.Entry?, usesPhone: Bool, canRecord: Bool) -> some View {
        if done == nil {
            if usesPhone, canRecord {
                Button {
                    recorder.prepare(spec)
                } label: {
                    Label("Gravar com o iPhone", systemImage: "iphone.radiowaves.left.and.right")
                }
                .buttonStyle(PrimaryButtonStyle())
            } else if !usesPhone {
                Button {
                    showPreview = true
                } label: {
                    Label("Abrir no relógio", systemImage: "applewatch")
                }
                .buttonStyle(PrimaryButtonStyle())
                if featured, canRecord {
                    Text("Já está no app Exercício. Sem o relógio hoje? Toque em Gravar, no centro da barra.")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Dá para pular: treino com data, ainda não feito e não marcado.
    private func canSkip(done: HealthStore.Entry?) -> Bool {
        done == nil && spec.fullDate != nil && store.skip(for: spec) == nil
    }

    var body: some View {
        if spec.isRest {
            RestDayCard(spec: spec, editor: $editor, moving: $moving)
        } else {
            workoutCard
        }
    }

    @ViewBuilder
    private var workoutCard: some View {
        let done = health.match(for: spec)
        let usesPhone = TrainingDevice(rawValue: trainingDevice)?.usesPhone ?? false
        // Sem relógio, o iPhone grava e guia por voz (esteira não tem GPS).
        let canRecord = spec.activity == .running && !spec.isIndoor
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    if featured {
                        Text(spec.fullDate.flatMap { spec.date?.hour != nil ? $0 : nil }
                                .map { String(localized: "TREINO DE HOJE · \(Fmt.time($0))") } ?? String(localized: "TREINO DE HOJE"))
                            .font(.caption.weight(.black))
                            .tracking(0.6)
                            .foregroundStyle(Brand.primary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if !featured {
                            Image(systemName: Fmt.activityIcon(spec.activity))
                                .foregroundStyle(spec.activity.tint)
                        }
                        Text(spec.name)
                            .font(featured ? .title2.weight(.black) : .title3.weight(.bold))
                    }
                    HStack(spacing: 6) {
                        if !featured, let d = spec.fullDate, spec.date?.hour != nil {
                            Text(Fmt.time(d))
                        }
                        Text(Fmt.summary(spec))
                    }
                    .font(.subheadline.weight(featured ? .semibold : .regular))
                    .foregroundStyle(.secondary)
                    WorkoutOriginInfo(spec: spec)
                }
                Spacer()
                Menu {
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
                    Button {
                        sendTo = true
                    } label: {
                        Label("Enviar para…", systemImage: "paperplane")
                    }
                    if canRecord, done == nil, !usesPhone {
                        Button {
                            recorder.prepare(spec)
                        } label: {
                            Label("Gravar com o iPhone", systemImage: "iphone.radiowaves.left.and.right")
                        }
                    }
                    if canSkip(done: done) {
                        Button {
                            skipping = true
                        } label: {
                            Label("Pular treino…", systemImage: "minus.circle")
                        }
                    }
                    Button(role: .destructive) {
                        confirmDelete = true
                    } label: {
                        Label("Apagar", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.headline.weight(.bold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Mais opções do treino")
            }

            let skip = done == nil ? store.skip(for: spec) : nil
            if let skip {
                SkipNote(skip: skip) { store.undoSkip(spec.id) }
            } else if !featured {
                StatusBadge(status: store.status(for: spec, health: health))
            }

            // Treino feito: só a confirmação e os números principais. Etapas, métricas, mapa e compartilhar
            // ficam em "Detalhes do treino".
            if let done {
                DoneSummary(entry: done, spec: spec, compact: true)
            }

            // Com letra grande a lista de etapas ocupa a tela: a ação principal sobe para não ficar abaixo da dobra.
            if actionFirst, skip == nil {
                primaryAction(done: done, usesPhone: usesPhone, canRecord: canRecord)
            }

            if done == nil, skip == nil {
                StepsDescription(spec: spec)
                    .environment(\.hidesStepAlert, featured)
                    .padding(featured ? 12 : 0)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(featured ? Color.black.opacity(0.25) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }

            if !actionFirst, skip == nil {
                primaryAction(done: done, usesPhone: usesPhone, canRecord: canRecord)
            }
            if featured, canSkip(done: done) {
                Button {
                    skipping = true
                } label: {
                    Text("Pular treino")
                        .font(.footnote.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Brand.inkMuted)
            }

            NavigationLink {
                WorkoutDetailView(id: spec.id)
            } label: {
                HStack(spacing: 4) {
                    Text("Detalhes do treino")
                    Image(systemName: "chevron.right").font(.caption.weight(.bold))
                }
                .font(.footnote.weight(.bold))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .tint(featured ? Brand.primary : .accentColor)
        }
        .brandCard(featured ? Brand.ink : Brand.surface, padding: 18)
        .environment(\.colorScheme, featured ? .dark : colorScheme)
        .workoutPreview(WorkoutBuilder.plan(for: spec), isPresented: $showPreview)
        .sheet(isPresented: $sendTo) {
            SendToPersonSheet(spec: spec)
        }
        .sheet(isPresented: $skipping) {
            SkipSheet(spec: spec)
        }
        .confirmationDialog("Apagar “\(spec.name)”? Ele também sai do relógio.",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Apagar", role: .destructive) {
                store.delete(spec.id)
            }
        }
    }
}
