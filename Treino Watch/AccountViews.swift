import SwiftUI

/// Aviso fixo: o app executa o plano, não substitui um profissional.
struct DisclaimerText: View {
    var body: some View {
        Text("O SportOS Training executa o plano de treino; não substitui a avaliação de um profissional de educação física ou de saúde. Pare e procure ajuda se sentir dor, tontura ou falta de ar.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

// MARK: - Privacidade

/// Com quem o atleta compartilha os dados de saúde, por destino (professores, cada organização, o Claude) e por
/// categoria (treinos realizados; lesões e medidas). Sem autorização, nada disso sai do iPhone.
struct PrivacySettingsView: View {
    /// Primeira vez depois do login: aparece como pergunta, com "Não compartilhar".
    var onboarding = false
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss
    /// Escolhas da tela, por "destino|organização|categoria".
    @State private var choices: [String: Bool] = [:]
    @State private var adult = false
    @State private var saving = false
    @State private var confirmOff = false

    private struct Destination: Identifiable {
        let type: String
        var organizationID: String? = nil
        let title: String
        var id: String { type + "|" + (organizationID ?? "") }
    }

    private var destinations: [Destination] {
        var list = [Destination(type: Grant.coaches, title: String(localized: "Meus professores"))]
        for org in account.people?.organizations ?? [] where org.joined {
            list.append(Destination(type: Grant.tenant, organizationID: org.id, title: org.name))
        }
        list.append(Destination(type: Grant.assistant, title: String(localized: "O meu Claude")))
        return list
    }

    private static let categories = [Grant.trainingDone, Grant.trainingDetail, Grant.healthProfile]

    private func key(_ d: Destination, _ category: String) -> String { d.id + "|" + category }

    private func binding(_ d: Destination, _ category: String) -> Binding<Bool> {
        Binding(get: { choices[key(d, category)] ?? false }, set: { choices[key(d, category)] = $0 })
    }

    /// As concessões que mudaram em relação ao que está na conta.
    private var changes: [Grant] {
        destinations.flatMap { d in
            Self.categories.compactMap { category -> Grant? in
                var wanted = choices[key(d, category)] ?? false
                if category == Grant.trainingDetail { wanted = wanted && (choices[key(d, Grant.trainingDone)] ?? false) }
                let current = account.isGranted(d.type, category, granteeID: d.organizationID)
                guard wanted != current || onboarding else { return nil }
                return Grant(granteeType: d.type, granteeId: d.organizationID, category: category, granted: wanted)
            }
        }
    }

    var body: some View {
        Form { Group {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    if onboarding {
                        Text("Compartilhar seus dados de saúde?")
                            .font(.headline)
                    }
                    Text("Dados de saúde são: o que o app lê no app Saúde (se cada treino foi feito, distância, tempo, ritmo, frequência cardíaca média e o histórico das últimas semanas) e as lesões, restrições e medidas do seu perfil de atleta. Os detalhes dos treinos são cada etapa comparada com o planejado (ritmo, frequência cardíaca, potência e subida) e a evolução ao longo do treino; o percurso no mapa nunca sai do iPhone. Você decide quem pode ver, e o quê.")
                        .font(.subheadline)
                }
                .padding(.vertical, 4)
            }
            ForEach(destinations) { d in
                Section {
                    Toggle("Treinos realizados", isOn: binding(d, Grant.trainingDone))
                    // O detalhe só faz sentido para quem já recebe os treinos realizados.
                    Toggle("Detalhes dos treinos", isOn: binding(d, Grant.trainingDetail))
                        .disabled(!(choices[key(d, Grant.trainingDone)] ?? false))
                    Toggle("Lesões, restrições e medidas", isOn: binding(d, Grant.healthProfile))
                } header: {
                    Text(d.title)
                } footer: {
                    if d.type == Grant.coaches {
                        Text("Inclui as ferramentas que seus professores usam, como o Claude deles.")
                    } else if d.type == Grant.tenant {
                        Text("Quem recebe os treinos realizados recebe os dados de tudo o que você treinar, inclusive treinos de outros treinadores. Cada um vê só o plano que prescreveu.")
                    } else {
                        Text("O Claude é um serviço da Anthropic, fora do Brasil.")
                    }
                }
            }
            Section {
                EmptyView()
            } footer: {
                Text("Sem nenhuma opção ligada, os dados do app Saúde não saem do iPhone e as lesões não aparecem para ninguém; se você desligar depois, o que não tiver mais nenhum destino é apagado do servidor na hora. O plano de treino e o restante do perfil continuam visíveis para quem prescreve. O app funciona igual sem compartilhar.")
            }
            if account.needsAgeConfirmation {
                Section {
                    Toggle("Tenho 18 anos ou mais, ou tenho autorização do meu responsável legal", isOn: $adult)
                } header: {
                    Text("Idade")
                } footer: {
                    Text("Exigido pela LGPD (art. 14). Menores de 12 anos só podem usar com o consentimento de um dos pais ou do responsável.")
                }
            }
            Section {
                Button {
                    if changes.contains(where: { !$0.granted && account.isGranted($0.granteeType, $0.category, granteeID: $0.granteeId) }) {
                        confirmOff = true
                    } else {
                        Task { await save() }
                    }
                } label: {
                    HStack {
                        Text("Salvar")
                        if saving { Spacer(); ProgressView() }
                    }
                }
                .disabled(saving || (account.needsAgeConfirmation && !adult))
                if onboarding {
                    Button("Não compartilhar") {
                        choices = [:]
                        Task { await save() }
                    }
                    .disabled(saving || (account.needsAgeConfirmation && !adult))
                }
            }
            Section {
                Link("Política de privacidade",
                     destination: ServerSettings.siteURL.appendingPathComponent("privacidade/sportos-training"))
                    .font(.footnote)
            }
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
        .navigationTitle("Privacidade")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(onboarding)
        .onAppear(perform: load)
        .confirmationDialog("Parar de compartilhar?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Parar e apagar do servidor", role: .destructive) { Task { await save() } }
        } message: {
            Text("Quem você desligou deixa de ver esses dados. O que não tiver mais nenhum destino é apagado do servidor.")
        }
    }

    private func load() {
        var table: [String: Bool] = [:]
        for d in destinations {
            for category in Self.categories {
                table[key(d, category)] = account.isGranted(d.type, category, granteeID: d.organizationID)
            }
        }
        choices = table
    }

    private func save() async {
        saving = true
        defer { saving = false }
        await account.setGrants(changes, confirmAge: adult)
        if onboarding || account.consentChosen { dismiss() }
    }
}

// MARK: - Perfil de atleta

/// Perfil que o Claude e os professores usam para montar os planos. Serve para você ("eu") ou para um aluno.
struct AthleteProfileView: View {
    let userID: String
    var title = String(localized: "Perfil de atleta")

    @State private var form = ProfileForm()
    @State private var loaded = false
    @State private var saving = false
    @State private var status: String?
    @State private var isError = false
    @State private var healthHidden = false
    /// Retrato calculado do app Saúde que está guardado no servidor (o do aluno, para o professor).
    @State private var savedMoment: String?
    @Environment(HealthStore.self) private var health
    @Environment(RecordsStore.self) private var records
    @AppStorage(AutoProfile.enabledKey) private var automatic = true
    @AppStorage(AutoProfile.bodyEnabledKey) private var includeBody = false
    @State private var savedBody: String?

    /// Retrato do próprio atleta, quando a opção está ligada e há histórico.
    private var snapshot: AthleteSnapshot? {
        userID == "eu" && automatic && health.allowed ? AutoProfile.snapshot(health: health, records: records) : nil
    }

    var body: some View {
        Form { Group {
            Section {
                TextField("Ex.: 10 km abaixo de 55 min", text: $form.objetivo, axis: .vertical)
            } header: {
                Text("Objetivo")
            }
            Section("Prova") {
                TextField("Nome da prova", text: $form.prova)
                Toggle("Tem data marcada", isOn: $form.hasRaceDate)
                if form.hasRaceDate {
                    DatePicker("Data", selection: $form.raceDate, displayedComponents: .date)
                }
                numberField(String(localized: "Distância (km)"), text: $form.distancia)
            }
            Section("Rotina") {
                numberField(String(localized: "Dias de corrida por semana"), text: $form.diasPorSemana)
                TextField("Dias e horários (ex.: seg–sex 7h–8h)", text: $form.diasEHorarios, axis: .vertical)
                TextField("Nível / experiência", text: $form.nivel, axis: .vertical)
            }
            Section {
                if userID == "eu", health.allowed {
                    Toggle("Preencher pelo app Saúde", isOn: $automatic)
                }
                if let snapshot {
                    LabeledContent("Volume atual", value: String(localized: "\(Fmt.km(snapshot.weeklyKm * 1000)) por semana"))
                    LabeledContent("Corridas por semana", value: String(format: "%.1f", locale: Fmt.locale, snapshot.runsPerWeek))
                    LabeledContent("Maior corrida recente", value: Fmt.km(snapshot.longestKm * 1000))
                    if let easy = snapshot.easyPace {
                        LabeledContent("Ritmo leve", value: "\(Fmt.paceNumber(easy.lowerBound))–\(Fmt.paceUnit(easy.upperBound))")
                    }
                } else {
                    numberField(String(localized: "Volume atual (km/semana)"), text: $form.volume)
                    numberField(String(localized: "Maior longão recente (km)"), text: $form.longao)
                }
                TextField("Ritmos de referência (ex.: leve 6:10–6:30)", text: $form.ritmos, axis: .vertical)
                if userID != "eu", let savedMoment {
                    Text(savedMoment)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Momento atual")
            } footer: {
                if snapshot != nil {
                    Text("Calculado das suas corridas das últimas semanas e atualizado sozinho a cada treino. Com o app Saúde compartilhado (Você → Ajustes → Conta e privacidade → Privacidade), seu professor e o Claude veem esse retrato, com seus recordes, ao montar o plano.")
                } else if userID == "eu", automatic, health.allowed {
                    Text("Ainda há poucas corridas recentes para calcular. Preencha à mão por enquanto.")
                } else if userID != "eu", savedMoment != nil {
                    Text("O texto acima é o retrato que o app do aluno calcula do app Saúde a cada treino.")
                }
            }
            if userID == "eu", health.allowed {
                Section {
                    if let body = health.body {
                        if let age = body.age { LabeledContent("Idade", value: String(localized: "\(age) anos")) }
                        if let height = body.heightMeters {
                            LabeledContent("Altura", value: Measurement(value: height * 100, unit: UnitLength.centimeters)
                                .formatted(.measurement(width: .abbreviated, usage: .personHeight).locale(Fmt.locale)))
                        }
                        if let weight = body.weightKg {
                            LabeledContent("Peso", value: Measurement(value: weight, unit: UnitMass.kilograms)
                                .formatted(.measurement(width: .abbreviated, usage: .personWeight).locale(Fmt.locale)))
                        }
                        if let fat = body.fatPercent {
                            LabeledContent("Gordura corporal", value: (fat / 100).formatted(.percent.precision(.fractionLength(1)).locale(Fmt.locale)))
                        }
                        if let lean = body.leanPercent {
                            LabeledContent("Massa magra", value: (lean / 100).formatted(.percent.precision(.fractionLength(0)).locale(Fmt.locale)))
                        }
                        Toggle("Incluir no perfil de atleta", isOn: $includeBody)
                            .onChange(of: includeBody) { Task { await AutoProfile.syncBody(health: health) } }
                    } else {
                        Text("Nada registrado no app Saúde ainda.")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Medidas do corpo")
                } footer: {
                    if health.body == nil {
                        Text("Registre idade, altura e peso no app Saúde (uma balança inteligente também grava gordura e massa magra) e libere a leitura para este app em Ajustes → Saúde → Acesso a dados.")
                    } else if includeBody {
                        Text("Lidas do app Saúde e atualizadas sozinhas. São dados de saúde: seu professor e o Claude só veem com o app Saúde compartilhado (Você → Ajustes → Conta e privacidade → Privacidade), e usam para dosar a carga do plano. Desligar apaga as medidas do servidor.")
                    } else {
                        Text("Lidas do app Saúde; por enquanto ficam só neste iPhone. Ligue para seu professor e o Claude considerarem idade, peso, altura e composição ao montar o plano (vale junto com o compartilhamento do app Saúde em Você → Ajustes → Conta e privacidade → Privacidade).")
                    }
                }
            } else if userID != "eu", let savedBody {
                Section {
                    Text(savedBody)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Medidas do corpo")
                } footer: {
                    Text("Vêm do app Saúde do aluno, que escolheu incluí-las no perfil.")
                }
            }
            Section {
                if healthHidden {
                    LabeledContent("Lesões, dores e restrições") {
                        Text("Oculto").foregroundStyle(.secondary)
                    }
                } else {
                    TextField("Lesões, dores e restrições", text: $form.restricoes, axis: .vertical)
                }
                TextField("Observações", text: $form.observacoes, axis: .vertical)
            } header: {
                Text("Saúde e observações")
            } footer: {
                Text(healthHidden
                     ? "O aluno não autorizou compartilhar dados de saúde com professores, então lesões e restrições ficam ocultas (e continuam guardadas como ele deixou)."
                     : userID == "eu"
                        ? "Lesões e restrições são dados de saúde: seus professores e o Claude só veem se você autorizar em Você → Ajustes → Conta e privacidade → Privacidade. O restante fica visível para seus professores e para o Claude conectado à conta."
                        : "Fica visível para você, para o aluno e para o Claude que vocês conectarem.")
            }
            Section {
                Button {
                    Task { await save() }
                } label: {
                    HStack {
                        Text("Salvar perfil")
                        if saving { Spacer(); ProgressView() }
                    }
                }
                .disabled(saving || !loaded)
                if let status {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(isError ? Brand.dangerText : Color.secondary)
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
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") {
                    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func numberField(_ label: String, text: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField("—", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 90)
        }
    }

    private func load() async {
        do {
            let response = try await ServerClient.profile(of: userID)
            form = ProfileForm(response.profile)
            savedMoment = response.profile.fitnessSummary
            savedBody = response.profile.bodySummary
            healthHidden = response.healthHidden ?? false
            loaded = true
        } catch {
            status = error.localizedDescription
            isError = true
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        if let snapshot {
            // Com o preenchimento automático, volume e longão seguem o que o app Saúde mostra.
            form.volume = String(format: "%.1f", snapshot.weeklyKm)
            form.longao = String(format: "%.1f", snapshot.longestKm)
        }
        do {
            try await ServerClient.saveProfile(form.profile, for: userID)
            status = String(localized: "Perfil salvo.")
            isError = false
        } catch {
            status = String(localized: "Não salvei: \(error.localizedDescription)")
            isError = true
        }
    }
}

/// Campos do formulário como texto (números e datas só viram valores ao salvar).
struct ProfileForm {
    var objetivo = ""
    var prova = ""
    var hasRaceDate = false
    var raceDate = Date()
    var distancia = ""
    var diasPorSemana = ""
    var diasEHorarios = ""
    var nivel = ""
    var volume = ""
    var longao = ""
    var ritmos = ""
    var restricoes = ""
    var observacoes = ""

    private static let isoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    init() {}

    init(_ p: AthleteProfile) {
        objetivo = p.goal ?? ""
        prova = p.race ?? ""
        if let d = p.raceDate.flatMap({ Self.isoFormatter.date(from: $0) }) {
            hasRaceDate = true
            raceDate = d
        }
        distancia = Self.text(p.raceDistanceKm)
        diasPorSemana = Self.text(p.daysPerWeek)
        diasEHorarios = p.availability ?? ""
        nivel = p.level ?? ""
        volume = Self.text(p.weeklyKm)
        longao = Self.text(p.longRunKm)
        ritmos = p.paces ?? ""
        restricoes = p.restrictions ?? ""
        observacoes = p.notes ?? ""
    }

    /// Os campos do formulário no formato do servidor. Os resumos automáticos não vão: só o app escreve neles,
    /// por outra rota.
    var profile: AthleteProfile {
        AthleteProfile(
            goal: Self.clean(objetivo),
            race: Self.clean(prova),
            raceDate: hasRaceDate ? Self.isoFormatter.string(from: raceDate) : nil,
            raceDistanceKm: Self.number(distancia),
            daysPerWeek: Self.number(diasPorSemana),
            availability: Self.clean(diasEHorarios),
            level: Self.clean(nivel),
            weeklyKm: Self.number(volume),
            longRunKm: Self.number(longao),
            paces: Self.clean(ritmos),
            restrictions: Self.clean(restricoes),
            notes: Self.clean(observacoes)
        )
    }

    private static func clean(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    private static func number(_ s: String) -> Double? {
        Double(s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    private static func text(_ v: Double?) -> String {
        guard let v else { return "" }
        return v == v.rounded() ? String(Int(v)) : String(v).replacingOccurrences(of: ".", with: ",")
    }
}

// MARK: - Conectar ao Claude

/// Passo a passo para usar o próprio Claude para montar e ajustar treinos.
struct ConnectClaudeView: View {
    @Environment(AccountStore.self) private var account
    @State private var copied: String?

    private var connectorURL: String {
        ServerSettings.connectorURL
    }

    private let examples = [
        String(localized: "Veja meu perfil e meu histórico e monte as próximas 4 semanas para minha prova. Mostre o plano antes de enviar."),
        String(localized: "O treino de hoje foi pesado. Ajuste o resto da semana no SportOS Training."),
        String(localized: "Monte a musculação de pernas de quinta, às 18h, e mande para o relógio."),
        String(localized: "Como foi a semana da minha aluna Maria? Monte a próxima, mais leve."),
    ]

    var body: some View {
        List { Group {
            Section {
                Link(destination: ServerSettings.claudeInstallURL) {
                    Label("Conectar ao Claude", systemImage: "link")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(PrimaryButtonStyle())
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                step(1, String(localized: "Toque em Conectar ao Claude: ele abre com o nome e o endereço do conector já preenchidos. Se pedir, entre na sua conta do Claude."))
                step(2, String(localized: "Confira os dados e confirme para adicionar o conector."))
                step(3, String(localized: "Toque em Conectar e entre com esta mesma conta do SportOS. Confira na tela de permissão que o destino é o Claude e toque em Permitir."))
                DisclosureGroup("O botão não funcionou? Adicione pelo endereço") {
                    step(1, String(localized: "No Claude (site ou app no computador), abra Configurações → Conectores → Adicionar conector personalizado."))
                    step(2, String(localized: "Nome: SportOS Training. Endereço:"))
                    HStack {
                        Text(connectorURL)
                            .font(.footnote.monospaced())
                            .textSelection(.enabled)
                        Spacer()
                        copyButton(connectorURL, id: "url")
                    }
                    step(3, String(localized: "Toque em Conectar e entre com esta mesma conta (Apple, Google ou e-mail e senha). Confira na tela de permissão que o destino é o Claude e toque em Permitir. Depois, o conector aparece também no Claude do celular."))
                    Link("Abrir os conectores do Claude", destination: URL(string: "https://claude.ai/settings/connectors")!)
                }
                .font(.subheadline)
            } header: {
                Text("Conectar (uma vez)")
            } footer: {
                Text("No plano gratuito do Claude dá para ter um conector personalizado. Quem usava o conector do servidor antigo precisa conectar de novo, uma vez, com este endereço.")
            }

            if !account.connectors.isEmpty {
                Section {
                    ForEach(account.connectors) { connector in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(connector.name)
                                if let used = connector.lastUsed.flatMap({ ISO8601DateFormatter.parse($0) }) {
                                    Text("Último uso: \(Fmt.format(used, "d/M/yyyy"))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button("Encerrar", role: .destructive) {
                                Task { await account.revokeConnector(connector.id) }
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                } header: {
                    Text("Conexões do Claude")
                } footer: {
                    Text("Encerrar corta o acesso na hora. Para voltar a usar, conecte de novo.")
                }
            }

            Section {
                ForEach(examples, id: \.self) { example in
                    HStack(alignment: .top) {
                        Text("“\(example)”")
                            .font(.subheadline)
                        Spacer()
                        copyButton(example, id: example)
                    }
                }
            } header: {
                Text("Peça assim")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("O Claude consulta seu perfil de atleta, o calendário e, se você autorizou, o histórico do app Saúde. Ele mostra o plano e pede confirmação antes de enviar. Quando chega, o app pergunta se pode substituir treinos do mesmo dia.")
                    Text("O conector orienta o Claude a agir como um treinador cauteloso: ele avisa quando um objetivo parece arriscado para o seu momento e pede confirmação antes de mudar o plano. As sugestões são do Claude; o SportOS Training executa o plano e não substitui um profissional.")
                }
            }

            Section {
                NavigationLink("Preencher meu perfil de atleta") { AthleteProfileView(userID: "eu") }
                NavigationLink("Privacidade: o que o Claude pode ver") { PrivacySettingsView() }
            }

            Section {
                ShareLink(item: PromptTemplate.text) {
                    Label("Compartilhar o texto modelo", systemImage: "square.and.arrow.up")
                }
                Link("Guia completo", destination: ServerSettings.siteURL.appendingPathComponent("claude"))
            } header: {
                Text("Sem conector")
            } footer: {
                Text("Use o texto modelo em qualquer IA: ela devolve uma planilha CSV. Abra o arquivo no iPhone e escolha SportOS Training.")
            }

            Section {
                DisclaimerText()
            }
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
        .navigationTitle("Usar com o Claude")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)")
                .font(.caption.weight(.bold))
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.accentColor.opacity(0.15)))
            Text(text)
                .font(.subheadline)
        }
    }

    private func copyButton(_ value: String, id: String) -> some View {
        Button {
            UIPasteboard.general.string = value
            copied = id
        } label: {
            Image(systemName: copied == id ? "checkmark" : "doc.on.doc")
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Copiar")
    }
}

/// Texto para usar em qualquer IA, sem conector: ela devolve a planilha no formato do app.
enum PromptTemplate {
    static let text = """
    Você é meu treinador de corrida. Monte um plano de treinos e entregue como planilha CSV (separador ;) com estas colunas, nesta ordem:
    Treino;Data;Hora;Atividade;Etapa;Meta;Ritmo rápido (min/km);Ritmo lento (min/km);Bloco;Repetições;Observações
    Regras do formato:
    - Uma linha por etapa. O nome do treino e a data (DD/MM/AAAA) só na primeira linha de cada treino; as linhas seguintes do mesmo treino ficam com Treino, Data, Hora e Atividade vazios.
    - Atividade: Corrida ou Musculação. Etapa: Aquecimento, Esforço, Recuperação ou Desaquecimento.
    - Meta: "1 km", "400 m", "90 s", "10 min" ou "aberto".
    - Ritmo rápido e Ritmo lento = a faixa do alvo (o relógio avisa fora dela). Nas etapas de ritmo, preencha os dois; em treino leve, aquecimento e desaquecimento, basta o rápido.
    - Tiros: esforço + recuperação no mesmo Bloco, com Repetições.
    - Musculação: uma linha, exercícios e séries em Observações.
    Antes de montar, me pergunte: objetivo e prova (data), dias e horários disponíveis, volume atual, ritmos recentes e lesões.
    Princípios: ~80% do volume leve, no máximo 2 sessões intensas por semana, volume subindo até ~10% por semana, semana leve a cada 3–4 semanas.
    """
}

// MARK: - Avisos

/// Cartão com as mudanças que o professor fez no seu calendário ou perfil.
struct NoticesCard: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlanStore.self) private var store

    var body: some View {
        if account.notices.isEmpty, let changes = store.remoteChanges {
            // Mudanças vindas da nuvem sem aviso específico (ex.: editado no painel web ou em outro aparelho).
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(Brand.infoText)
                Text(changes.summary)
                    .font(.subheadline)
                Spacer(minLength: 0)
                Button("OK") { store.dismissRemoteChanges() }
                    .font(.subheadline.weight(.semibold))
            }
            .padding()
            .background(Brand.surface, in: RoundedRectangle(cornerRadius: 14))
        } else if !account.notices.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Avisos e recados", systemImage: "bell.badge.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.warningText)
                ForEach(account.notices.prefix(4)) { notice in
                    Text(notice.text)
                        .font(.subheadline)
                }
                if account.notices.count > 4 {
                    Text("e mais \(account.notices.count - 4).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Entendi") {
                    store.dismissRemoteChanges()
                    Task { await account.dismissNotices() }
                }
                .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Brand.warningSoft, in: RoundedRectangle(cornerRadius: 14))
        }
    }
}
