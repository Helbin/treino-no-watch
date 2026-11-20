import SwiftUI

extension ShoeStore {
    /// As corridas do app Saúde, como o controle de tênis as vê.
    static func runs(from health: HealthStore) -> [ShoeRun] {
        health.entries.compactMap { entry in
            guard entry.activity == .running, let meters = entry.meters, meters > 0,
                  let day = SkipRules.day(Calendar.current.dateComponents([.year, .month, .day], from: entry.start)) else { return nil }
            return ShoeRun(id: entry.id.uuidString, day: day, km: (meters / 10).rounded() / 100)
        }
    }
}

/// Você → Meus tênis: os pares em uso, com os quilômetros e o aviso de troca, e os aposentados.
struct ShoesView: View {
    @Environment(ShoeStore.self) private var shoes
    @Environment(HealthStore.self) private var health
    @State private var editing: Shoe?

    var body: some View {
        List { Group {
            if shoes.shoes.isEmpty {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Quantos quilômetros tem o seu tênis?", systemImage: "shoe.2.fill")
                            .font(.headline.weight(.heavy))
                        Text("Cadastre o par que você usa. Cada corrida soma nele sozinha, e o app avisa quando estiver perto da hora de trocar.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button("Cadastrar tênis") { editing = Shoe(name: "") }
                            .buttonStyle(PrimaryButtonStyle())
                            .padding(.top, 4)
                    }
                    .padding(.vertical, 6)
                }
            }
            if !shoes.active.isEmpty {
                Section {
                    ForEach(shoes.active) { shoe in
                        Button {
                            editing = shoe
                        } label: {
                            ShoeRow(shoe: shoe)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("Em uso")
                } footer: {
                    Text("As corridas novas entram no par padrão. Para trocar o par de uma corrida, abra os detalhes do treino feito.")
                }
            }
            if !shoes.retired.isEmpty {
                Section("Aposentados") {
                    ForEach(shoes.retired) { shoe in
                        Button {
                            editing = shoe
                        } label: {
                            ShoeRow(shoe: shoe)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if let message = shoes.message {
                Section { ErrorNote(text: message).errorRow() }
            }
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
        .brandList()
        .navigationTitle("Meus tênis")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editing = Shoe(name: "")
                } label: {
                    Label("Cadastrar tênis", systemImage: "plus")
                }
            }
        }
        .sheet(item: $editing) { shoe in
            ShoeEditor(shoe: shoe, isNew: !shoes.shoes.contains { $0.id == shoe.id })
        }
        .refreshable { await shoes.refresh(runs: ShoeStore.runs(from: health)) }
        .task { await shoes.refresh(runs: ShoeStore.runs(from: health)) }
    }
}

/// Um par na lista: nome, quilômetros e a barra até o limite.
struct ShoeRow: View {
    let shoe: Shoe
    @Environment(ShoeStore.self) private var shoes

    var body: some View {
        let used = shoes.usedKm(shoe)
        let wear = shoe.retired ? ShoeMath.Wear.fine : ShoeMath.wear(usedKm: used, limitKm: shoe.limitKm)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(shoe.name)
                    .font(.body.weight(.semibold))
                if shoe.isDefault {
                    Text("Padrão")
                        .font(.caption2.weight(.heavy))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .foregroundStyle(.secondary)
                        .background(Brand.fill, in: Capsule())
                }
                Spacer(minLength: 8)
                Text(Fmt.km(used * 1000))
                    .font(.body.weight(.bold).monospacedDigit())
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            if let fraction = ShoeMath.fraction(usedKm: used, limitKm: shoe.limitKm), !shoe.retired {
                ProgressView(value: fraction)
                    .tint(wear == .over ? Brand.dangerText : wear == .near ? Brand.warningText : Color.accentColor)
                    .accessibilityHidden(true)
            }
            Text(detail(used: used, wear: wear))
                .font(.caption.weight(wear == .fine ? .regular : .semibold))
                .foregroundStyle(wear == .over ? Brand.dangerText : wear == .near ? Brand.warningText : Color.secondary)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private func detail(used: Double, wear: ShoeMath.Wear) -> String {
        var parts: [String] = []
        if !shoe.brand.isEmpty { parts.append(shoe.brand) }
        let runs = shoes.runCount(shoe)
        parts.append(runs == 1 ? String(localized: "1 corrida") : String(localized: "\(runs) corridas"))
        if let limit = shoe.limitKm, !shoe.retired {
            switch wear {
            case .over: parts.append(String(localized: "passou do limite de \(Fmt.km(limit * 1000)): hora de trocar"))
            case .near: parts.append(String(localized: "faltam \(Fmt.km(max(0, limit - used) * 1000)) para o limite"))
            case .fine: parts.append(String(localized: "limite de \(Fmt.km(limit * 1000))"))
            }
        }
        return parts.joined(separator: " · ")
    }
}

/// Cadastro e edição de um par.
struct ShoeEditor: View {
    @State var shoe: Shoe
    let isNew: Bool
    @Environment(ShoeStore.self) private var shoes
    @Environment(\.dismiss) private var dismiss
    @State private var hasStart: Bool
    @State private var start: Date
    @State private var hasLimit: Bool
    @State private var initialText: String
    @State private var limitText: String
    @State private var confirmDelete = false

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    init(shoe: Shoe, isNew: Bool) {
        _shoe = State(initialValue: shoe)
        self.isNew = isNew
        let date = shoe.startedOn.flatMap { Self.dayFormatter.date(from: $0) }
        // Par novo: começa a contar de hoje; as corridas antigas entram pelos "km que o par já tinha".
        _hasStart = State(initialValue: isNew || date != nil)
        _start = State(initialValue: date ?? Date())
        _hasLimit = State(initialValue: shoe.limitKm != nil)
        _initialText = State(initialValue: shoe.initialKm > 0 ? Self.plain(Self.shown(shoe.initialKm)) : "")
        _limitText = State(initialValue: Self.plain(Self.shown(shoe.limitKm ?? ShoeMath.defaultLimitKm)))
    }

    /// Quilômetros → o número que a pessoa digita (km ou milhas, conforme a unidade do app).
    private static func shown(_ km: Double) -> Double { UnitSystem.isImperial ? km / 1.609344 : km }
    private static func stored(_ value: Double) -> Double { UnitSystem.isImperial ? value * 1.609344 : value }
    private static func plain(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value).replacingOccurrences(of: ".", with: Locale.current.decimalSeparator ?? ",")
    }
    private static func number(_ text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    private var isValid: Bool {
        !shoe.name.trimmingCharacters(in: .whitespaces).isEmpty
            && (initialText.isEmpty || (Self.number(initialText) ?? -1) >= 0)
            && (!hasLimit || (Self.number(limitText) ?? 0) > 0)
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    TextField("Nome (ex.: Novablast 5 azul)", text: $shoe.name)
                    TextField("Marca (opcional)", text: $shoe.brand)
                }
                Section {
                    Toggle("Contar a partir de uma data", isOn: $hasStart)
                    if hasStart {
                        DatePicker("Primeiro uso", selection: $start, in: ...Date(), displayedComponents: .date)
                    }
                    LabeledContent("Já tinha") {
                        HStack(spacing: 4) {
                            TextField("0", text: $initialText)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 90)
                            Text(UnitSystem.distanceSymbol).foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text("As corridas do app Saúde a partir do primeiro uso entram neste par quando ele é o padrão. Se o par já rodou antes disso, diga quanto em “Já tinha”.")
                }
                Section {
                    Toggle("Avisar a hora de trocar", isOn: $hasLimit)
                    if hasLimit {
                        LabeledContent("Trocar com") {
                            HStack(spacing: 4) {
                                TextField("700", text: $limitText)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                                    .frame(maxWidth: 90)
                                Text(UnitSystem.distanceSymbol).foregroundStyle(.secondary)
                            }
                        }
                    }
                } footer: {
                    Text("A maioria dos tênis de corrida dura de 500 a 800 km. O app avisa quando o par chega a 85% do limite.")
                }
                Section {
                    Toggle("Par padrão das corridas novas", isOn: $shoe.isDefault)
                        .disabled(shoe.retired)
                    if !isNew {
                        Toggle("Aposentado", isOn: $shoe.retired)
                    }
                }
                if !isNew {
                    Section {
                        Button("Apagar este tênis", role: .destructive) { confirmDelete = true }
                    } footer: {
                        Text("Apagar tira o par e desliga as corridas dele. Para guardar o histórico, aposente em vez de apagar.")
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
            .navigationTitle(isNew ? "Novo tênis" : "Editar tênis")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") { save() }
                        .disabled(!isValid)
                }
            }
            .confirmationDialog("Apagar “\(shoe.name)”?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Apagar tênis", role: .destructive) {
                    shoes.delete(shoe.id)
                    dismiss()
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("As corridas ligadas a ele ficam sem tênis. Não dá para desfazer.")
            }
        }
    }

    private func save() {
        var out = shoe
        out.startedOn = hasStart ? Self.dayFormatter.string(from: start) : nil
        out.initialKm = Self.stored(Self.number(initialText) ?? 0)
        out.limitKm = hasLimit ? Self.number(limitText).map(Self.stored) : nil
        shoes.upsert(out)
        dismiss()
    }
}

/// Linha "Tênis" dos detalhes de uma corrida feita: mostra o par e deixa trocar.
struct ShoePickerRow: View {
    let entry: HealthStore.Entry
    @Environment(ShoeStore.self) private var shoes

    var body: some View {
        let current = shoes.shoe(for: entry.id)
        let options = shoes.active + (current.map { $0.retired ? [$0] : [] } ?? [])
        Picker(selection: Binding(
            get: { current?.id },
            set: { shoes.assign(entry.id, km: entry.meters.map { ($0 / 10).rounded() / 100 }, to: $0) }
        )) {
            Text("Nenhum").tag(UUID?.none)
            ForEach(options) { shoe in
                Text(shoe.name).tag(UUID?.some(shoe.id))
            }
        } label: {
            Label("Tênis", systemImage: "shoe.2")
        }
    }
}
