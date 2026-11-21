import SwiftUI

/// Criar ou editar um treino no iPhone. Ao salvar, o treino entra no calendário e,
/// se estiver nos próximos dias, vai para o relógio sozinho.
struct WorkoutEditorView: View {
    let isNew: Bool
    /// Destino diferente do calendário do app (ex.: calendário de um aluno). Nil = salva no calendário do app.
    /// Se falhar (ex.: sem internet), o editor continua aberto com as mudanças.
    var onSave: ((WorkoutSpec) async throws -> Void)? = nil
    /// Texto acima do formulário (ex.: "Calendário de Maria").
    var context: String? = nil
    /// Treino já feito: o dia e a hora são os de quando aconteceu e não mudam aqui.
    var lockDate = false
    @State private var reason = ""
    @Environment(PlanStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var draft: WorkoutSpec
    @State private var hasDate: Bool
    @State private var hasTime: Bool
    @State private var date: Date
    @State private var confirmDiscard = false
    @State private var removingBlock: UUID?
    @State private var isSaving = false
    @State private var saveError: String?
    @State private var saved = false

    /// Como o treino estava quando o editor abriu, para saber se algo mudou.
    private let original: WorkoutSpec
    private let originalHasDate: Bool
    private let originalHasTime: Bool
    private let originalDate: Date

    init(spec: WorkoutSpec, isNew: Bool, context: String? = nil, lockDate: Bool = false,
         onSave: ((WorkoutSpec) async throws -> Void)? = nil) {
        self.lockDate = lockDate
        self.isNew = isNew
        self.context = context
        self.onSave = onSave
        _draft = State(initialValue: spec)
        _hasDate = State(initialValue: spec.date?.day != nil)
        _hasTime = State(initialValue: spec.date?.hour != nil)
        let cal = Calendar.current
        let base = spec.fullDate ?? cal.startOfDay(for: Date())
        let withTime = spec.date?.hour != nil ? base : (cal.date(bySettingHour: 7, minute: 0, second: 0, of: base) ?? base)
        _date = State(initialValue: withTime)
        original = spec
        originalHasDate = spec.date?.day != nil
        originalHasTime = spec.date?.hour != nil
        originalDate = withTime
    }

    /// Mudou alguma coisa desde que o editor abriu? (`WorkoutSpec` não é `Equatable`; a comparação é pelo CSV.)
    private var isDirty: Bool {
        hasDate != originalHasDate || hasTime != originalHasTime || date != originalDate
            || PlanExporter.csv(for: [draft]) != PlanExporter.csv(for: [original])
    }

    /// O que falta para poder salvar (nil = pode salvar).
    private var missing: String? {
        if draft.name.trimmingCharacters(in: .whitespaces).isEmpty { return String(localized: "Dê um nome ao treino para salvar.") }
        if draft.activity == .running, draft.blocks.isEmpty { return String(localized: "Adicione pelo menos um bloco para salvar.") }
        if draft.activity == .running, draft.blocks.contains(where: { $0.steps.isEmpty }) {
            return String(localized: "Há um bloco sem etapas: adicione uma etapa ou remova o bloco.")
        }
        return nil
    }

    /// Treino de um treinador no calendário da própria pessoa: salvar pede o motivo, que o treinador lê.
    private var needsReason: Bool { onSave == nil && !isNew && store.needsReason(draft.id) }

    private var isValid: Bool {
        guard !draft.name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if needsReason && reason.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        if draft.activity != .running { return true }
        return !draft.blocks.isEmpty && draft.blocks.allSatisfy { !$0.steps.isEmpty }
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    TextField("Nome do treino", text: $draft.name)
                    Picker("Atividade", selection: $draft.activity) {
                        Text("Corrida").tag(ActivityKind.running)
                        Text("Musculação").tag(ActivityKind.strength)
                        Text("Descanso").tag(ActivityKind.rest)
                    }
                    .pickerStyle(.segmented)
                    if draft.activity == .running {
                        Picker("Local", selection: Binding(
                            get: { draft.indoor == true },
                            set: { draft.indoor = $0 ? true : nil }
                        )) {
                            Label("Ao ar livre", systemImage: "sun.max").tag(false)
                            Label("Esteira", systemImage: "figure.run.treadmill").tag(true)
                        }
                    }
                    if lockDate {
                        LabeledContent("Dia", value: Fmt.dayTitle(date))
                    } else {
                        Toggle("Marcar no calendário", isOn: $hasDate)
                        if hasDate {
                            DatePicker("Dia", selection: $date, displayedComponents: .date)
                            Toggle("Definir horário", isOn: $hasTime)
                            if hasTime {
                                DatePicker("Hora", selection: $date, displayedComponents: .hourAndMinute)
                            }
                        }
                    }
                } header: {
                    if let context {
                        Text(context)
                    }
                } footer: {
                    if draft.isRest {
                        Text("Dia de folga no plano: não vai ao relógio e não conta como treino. Quem segue o plano vê que o descanso foi programado.")
                    }
                    if draft.isIndoor {
                        Text("Na esteira o relógio abre a corrida em ambiente fechado: mede a distância pelo movimento do braço, sem GPS e sem rota. Os alertas de ritmo continuam valendo.")
                    }
                    if !hasDate {
                        Text("Sem data, o treino fica em “Sem data” na aba Plano. Envie quando quiser pelo botão “Abrir no relógio”.")
                    }
                }

                if draft.activity == .running {
                    runningSections
                }

                Section("Observações") {
                    TextField(draft.activity == .strength ? "Exercícios, séries, cargas…"
                              : draft.isRest ? "Ex.: descanso total, ou alongar 15 min" : "Rota, dicas, sensação esperada…",
                              text: notesBinding, axis: .vertical)
                        .lineLimit(2...8)
                }

                if draft.activity == .running {
                    Section {
                        LabeledContent("Distância total", value: draft.totalMeters > 0 ? Fmt.km(draft.totalMeters) : "—")
                        if let estimate = estimatedDuration {
                            LabeledContent("Tempo estimado", value: "~" + Fmt.duration(estimate))
                        }
                    } footer: {
                        Text("Etapas de ritmo: preencha os limites rápido e lento, e o relógio avisa fora da faixa (com a folga de Você → Ajustes → Treino → Alertas de ritmo). Só o limite rápido serve para treino leve.")
                    }
                }

                if needsReason {
                    Section {
                        TextField("Ex.: dormi mal, vou fazer 10 km em vez de 12", text: $reason, axis: .vertical)
                            .lineLimit(1...3)
                    } header: {
                        Text("Motivo do ajuste (obrigatório)")
                    } footer: {
                        Text("Este treino foi prescrito por \(store.origin(of: draft.id)?.author.label ?? String(localized: "seu treinador")). Você pode ajustar; ele(a) é avisado(a) e lê o motivo, junto com o que tinha prescrito.")
                    }
                }

                if let missing {
                    Section {
                        Label(missing, systemImage: "exclamationmark.circle")
                            .foregroundStyle(Brand.warningText)
                    }
                }
            }
            // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
            .listRowBackground(Brand.surface)
            .tint(Color.accentColor)
            }
            .scrollContentBackground(.hidden)
            .background(Brand.background)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "Novo treino" : "Editar treino")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") {
                        if isDirty { confirmDiscard = true } else { dismiss() }
                    }
                    .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Salvar") { save() }
                            .disabled(!isValid)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("OK") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
            .confirmationDialog("Descartar as mudanças?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Descartar", role: .destructive) { dismiss() }
                Button("Continuar editando", role: .cancel) {}
            }
            .confirmationDialog("Remover este bloco e as etapas dele?",
                                isPresented: Binding(get: { removingBlock != nil }, set: { if !$0 { removingBlock = nil } }),
                                titleVisibility: .visible) {
                Button("Remover bloco", role: .destructive) {
                    if let id = removingBlock { draft.blocks.removeAll { $0.id == id } }
                    removingBlock = nil
                }
            }
            .alert("Não foi possível salvar",
                   isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
        }
        .interactiveDismissDisabled(isDirty || isSaving)
        .sensoryFeedback(.success, trigger: saved)
    }

    // MARK: - Corrida

    @ViewBuilder
    private var runningSections: some View {
        Section {
            Toggle("Aquecimento", isOn: Binding(
                get: { draft.warmup != nil },
                set: { on in
                    draft.warmup = on ? WorkoutTemplate.step(.warmup, .distance(meters: 2000), fast: WorkoutTemplate.defaultEasyPace) : nil
                }
            ))
            if let warmup = Binding($draft.warmup) {
                StepEditor(step: warmup, allowsKind: false)
            }
        }

        ForEach($draft.blocks) { $block in
            Section {
                Stepper("Repetir \(block.iterations)×", value: $block.iterations, in: 1...50)
                ForEach($block.steps) { $step in
                    StepEditor(step: $step, allowsKind: true)
                }
                .onDelete { offsets in
                    block.steps.remove(atOffsets: offsets)
                }
                Button {
                    block.steps.append(WorkoutTemplate.step(.recovery, .time(seconds: 90)))
                } label: {
                    Label("Adicionar etapa a este bloco", systemImage: "plus")
                }
                Button(role: .destructive) {
                    removingBlock = block.id
                } label: {
                    Label("Remover bloco", systemImage: "trash")
                }
            } header: {
                Text(blockTitle(block))
            } footer: {
                if block.iterations > 1 {
                    Text("As etapas deste bloco se repetem juntas \(block.iterations) vezes. Deslize uma etapa para apagar.")
                }
            }
        }

        Section {
            Menu {
                Button("Corrida contínua") {
                    draft.blocks.append(WorkoutTemplate.block([WorkoutTemplate.work(.distance(meters: 5000), fast: WorkoutTemplate.defaultEasyPace)]))
                }
                Button("Tiro + recuperação") {
                    draft.blocks.append(WorkoutTemplate.block([
                        WorkoutTemplate.work(.distance(meters: 400), fast: 290, slow: 300),
                        WorkoutTemplate.step(.recovery, .time(seconds: 90)),
                    ], times: 6))
                }
                Button("Recuperação") {
                    draft.blocks.append(WorkoutTemplate.block([WorkoutTemplate.step(.recovery, .time(seconds: 120))]))
                }
            } label: {
                Label("Adicionar bloco", systemImage: "plus.rectangle.on.rectangle")
            }

            Toggle("Desaquecimento", isOn: Binding(
                get: { draft.cooldown != nil },
                set: { on in
                    draft.cooldown = on ? WorkoutTemplate.step(.cooldown, .distance(meters: 1000), fast: WorkoutTemplate.defaultEasyPace) : nil
                }
            ))
            if let cooldown = Binding($draft.cooldown) {
                StepEditor(step: cooldown, allowsKind: false)
            }
        }
    }

    private func blockTitle(_ block: BlockSpec) -> String {
        let index = (draft.blocks.firstIndex { $0.id == block.id } ?? 0) + 1
        return String(localized: "Bloco \(index)")
    }

    private var notesBinding: Binding<String> {
        Binding(
            get: { draft.notes ?? "" },
            set: { draft.notes = $0.isEmpty ? nil : $0 }
        )
    }

    /// Tempo estimado pelas etapas com distância e ritmo (média entre os limites, ou o limite + 15 s).
    private var estimatedDuration: TimeInterval? { draft.estimatedDuration }

    // MARK: - Salvar

    private func save() {
        var spec = draft
        spec.name = spec.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if hasDate {
            let cal = Calendar.current
            var comps = cal.dateComponents([.year, .month, .day], from: date)
            if hasTime {
                comps.hour = cal.component(.hour, from: date)
                comps.minute = cal.component(.minute, from: date)
            }
            spec.date = comps
        } else {
            spec.date = nil
        }
        if spec.isRest {
            spec.indoor = nil
            spec.warmup = nil
            spec.cooldown = nil
            spec.blocks = []
        }
        if spec.activity == .strength {
            spec.indoor = nil
            spec.warmup = nil
            spec.cooldown = nil
            spec.blocks = [WorkoutTemplate.block([WorkoutTemplate.work(.open)])]
        }
        if let onSave {
            isSaving = true
            saveError = nil
            Task {
                do {
                    try await onSave(spec)
                    saved = true
                    dismiss()
                } catch ServerError.server(let status, _, _) where spec.isRest && (400..<500).contains(status) {
                    // Servidor que ainda não conhece o descanso programado (recusa a atividade).
                    saveError = String(localized: "Não salvei: o servidor ainda não aceita descanso programado no calendário de outra pessoa. No seu calendário ele já funciona.")
                } catch {
                    saveError = String(localized: "Não salvei: \(error.localizedDescription) Suas mudanças continuam aqui; tente de novo.")
                }
                isSaving = false
            }
        } else {
            if needsReason { store.setAdjustmentReason(reason, for: spec.id) }
            store.upsert(spec)
            saved = true
            dismiss()
        }
    }
}

// MARK: - Etapa

/// Uma etapa: tipo, meta (distância, tempo ou livre) e alerta de ritmo.
struct StepEditor: View {
    @Binding var step: StepSpec
    let allowsKind: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if allowsKind {
                Picker("Tipo", selection: $step.kind) {
                    Text("Esforço").tag(StepKind.work)
                    Text("Recuperação").tag(StepKind.recovery)
                }
                .pickerStyle(.segmented)
            } else {
                Text(step.kind.label)
                    .font(.subheadline.weight(.semibold))
            }
            GoalEditor(goal: $step.goal)
            PaceRangeEditor(pace: $step.pace)
        }
        .padding(.vertical, 4)
    }
}

/// Meta da etapa.
struct GoalEditor: View {
    @Binding var goal: GoalSpec

    private enum Kind: Hashable {
        case distance, time, open
    }

    private var kind: Binding<Kind> {
        Binding(
            get: {
                switch goal {
                case .distance: return .distance
                case .time: return .time
                case .open: return .open
                }
            },
            set: { newKind in
                switch newKind {
                case .distance: goal = .distance(meters: 1000)
                case .time: goal = .time(seconds: 300)
                case .open: goal = .open
                }
            }
        )
    }

    private var kilometers: Binding<Double> {
        Binding(
            get: {
                if case .distance(let m) = goal { return ((m / UnitSystem.metersPerUnit) * 100).rounded() / 100 }
                return 0
            },
            set: { goal = .distance(meters: (max(0.05, $0) * UnitSystem.metersPerUnit).rounded()) }
        )
    }

    private var minutes: Binding<Int> {
        Binding(
            get: {
                if case .time(let s) = goal { return Int(s) / 60 }
                return 0
            },
            set: { newValue in
                let secs = (goalSeconds % 60)
                goal = .time(seconds: Double(max(0, newValue) * 60 + secs))
            }
        )
    }

    private var seconds: Binding<Int> {
        Binding(
            get: { goalSeconds % 60 },
            set: { newValue in
                let mins = goalSeconds / 60
                goal = .time(seconds: Double(mins * 60 + min(59, max(0, newValue))))
            }
        )
    }

    private var goalSeconds: Int {
        if case .time(let s) = goal { return Int(s) }
        return 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Meta", selection: kind) {
                Text("Distância").tag(Kind.distance)
                Text("Tempo").tag(Kind.time)
                Text("Livre").tag(Kind.open)
            }
            .pickerStyle(.segmented)

            switch kind.wrappedValue {
            case .distance:
                HStack {
                    Text("Distância")
                    Spacer()
                    TextField(UnitSystem.distanceSymbol, value: kilometers, format: .number.precision(.fractionLength(0...2)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                    Text(verbatim: UnitSystem.distanceSymbol)
                        .foregroundStyle(.secondary)
                }
                Text(UnitSystem.isImperial ? "Ex.: 0,25 para um quarto de milha (400 m)." : "Ex.: 0,4 para 400 m.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            case .time:
                HStack {
                    Text("Tempo")
                    Spacer()
                    TextField("min", value: minutes, format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 50)
                    Text("min")
                        .foregroundStyle(.secondary)
                    TextField("s", value: seconds, format: .number)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 40)
                    Text("s")
                        .foregroundStyle(.secondary)
                }
            case .open:
                Text("Sem meta: você encerra a etapa no relógio.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Alerta de ritmo: limite rápido (e, se quiser, limite lento).
struct PaceRangeEditor: View {
    @Binding var pace: PaceRange?

    private var isOn: Binding<Bool> {
        Binding(
            get: { pace != nil },
            set: { on in pace = on ? PaceRange(fastSecondsPerKm: WorkoutTemplate.defaultEasyPace, slowSecondsPerKm: nil) : nil }
        )
    }

    private var hasSlow: Binding<Bool> {
        Binding(
            get: { pace?.slowSecondsPerKm != nil },
            set: { on in pace?.slowSecondsPerKm = on ? (pace?.fastSecondsPerKm ?? WorkoutTemplate.defaultEasyPace) + 20 : nil }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Alerta de ritmo", isOn: isOn)
            if pace != nil {
                PaceField(title: String(localized: "Não mais rápido que"), seconds: Binding(
                    get: { pace?.fastSecondsPerKm ?? WorkoutTemplate.defaultEasyPace },
                    set: { pace?.fastSecondsPerKm = $0 }
                ))
                Toggle("Limite lento também", isOn: hasSlow)
                    .font(.subheadline)
                if pace?.slowSecondsPerKm != nil {
                    PaceField(title: String(localized: "Não mais lento que"), seconds: Binding(
                        get: { pace?.slowSecondsPerKm ?? 400 },
                        set: { pace?.slowSecondsPerKm = $0 }
                    ))
                }
            }
        }
    }
}

/// Ritmo em min:seg por km, escolhido por rolagem (de 1 em 1 segundo).
struct PaceField: View {
    let title: String
    @Binding var seconds: Double
    @State private var expanded = false

    /// O valor guardado é por km; a roda mostra na unidade da pessoa (km ou milha).
    private var unitSeconds: Int { Int((seconds * UnitSystem.paceFactor).rounded()) }

    private var minutePart: Binding<Int> {
        Binding(
            get: { unitSeconds / 60 },
            set: { seconds = Double($0 * 60 + unitSeconds % 60) / UnitSystem.paceFactor }
        )
    }

    private var secondPart: Binding<Int> {
        Binding(
            get: { unitSeconds % 60 },
            set: { seconds = Double((unitSeconds / 60) * 60 + $0) / UnitSystem.paceFactor }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation { expanded.toggle() }
            } label: {
                HStack {
                    Text(title)
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(Fmt.paceUnit(seconds))
                        .monospacedDigit()
                        .foregroundStyle(Color.accentColor)
                }
            }
            .buttonStyle(.plain)

            if expanded {
                HStack(spacing: 0) {
                    Picker("Minutos", selection: minutePart) {
                        ForEach(2...(UnitSystem.isImperial ? 20 : 12), id: \.self) { m in
                            Text("\(m)").tag(m)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(maxWidth: .infinity)
                    Text(":")
                        .font(.title3.weight(.semibold))
                    Picker("Segundos", selection: secondPart) {
                        ForEach(0..<60, id: \.self) { s in
                            Text(String(format: "%02d", s)).tag(s)
                        }
                    }
                    .pickerStyle(.wheel)
                    .frame(maxWidth: .infinity)
                    Text(verbatim: "/" + UnitSystem.distanceSymbol)
                        .foregroundStyle(.secondary)
                }
                .frame(height: 130)
            }
        }
    }
}

/// Pedido para abrir o editor (novo, a partir de modelo, edição ou cópia).
struct EditorRequest: Identifiable {
    let id = UUID()
    let spec: WorkoutSpec
    let isNew: Bool

    static func new(_ template: WorkoutTemplate, on day: Date?) -> EditorRequest {
        EditorRequest(spec: template.make(on: day), isNew: true)
    }

    static func edit(_ spec: WorkoutSpec) -> EditorRequest {
        EditorRequest(spec: spec, isNew: false)
    }

    static func duplicate(_ spec: WorkoutSpec) -> EditorRequest {
        var copy = spec
        copy.id = UUID()
        copy.name = spec.name + String(localized: " (cópia)")
        return EditorRequest(spec: copy, isNew: true)
    }
}

/// Menu com os modelos de treino.
struct NewWorkoutMenu<Label: View>: View {
    let day: Date?
    let onPick: (EditorRequest) -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Menu {
            ForEach(WorkoutTemplate.allCases) { template in
                Button {
                    onPick(.new(template, on: day))
                } label: {
                    SwiftUI.Label(template.label, systemImage: template.icon)
                }
            }
        } label: {
            label()
        }
    }
}
