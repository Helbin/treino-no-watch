import SwiftUI

/// Aviso fixo: o app executa o plano, não substitui um profissional.
struct DisclaimerText: View {
    var body: some View {
        Text("O Treino no Watch executa o plano de treino; não substitui a avaliação de um profissional de educação física ou de saúde. Pare e procure ajuda se sentir dor, tontura ou falta de ar.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

// MARK: - Privacidade

/// Com quem o atleta compartilha os dados do app Saúde. Sem autorização, nada disso sai do iPhone.
struct PrivacySettingsView: View {
    /// Primeira vez depois do login: aparece como pergunta, com "Agora não".
    var onboarding = false
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var coaches = false
    @State private var claude = false
    @State private var adult = false
    @State private var saving = false
    @State private var confirmOff = false

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    if onboarding {
                        Text("Compartilhar seus dados de saúde?")
                            .font(.headline)
                    }
                    Text("Dados de saúde são: o que o app lê no app Saúde (se cada treino foi feito, distância, tempo, ritmo, frequência cardíaca média e o histórico das últimas semanas) e as lesões e restrições do seu perfil de atleta. Você decide quem pode ver.")
                        .font(.subheadline)
                }
                .padding(.vertical, 4)
            }
            Section {
                Toggle("Meus professores", isOn: $coaches)
                Toggle("O meu Claude", isOn: $claude)
            } footer: {
                Text("Professores: inclui as ferramentas que eles usam, como o Claude deles. O Claude é um serviço da Anthropic, fora do Brasil. Sem nenhuma das duas opções, os dados do app Saúde não saem do iPhone e as lesões não aparecem para ninguém; se você desligar depois, os dados do Saúde são apagados do servidor na hora. Calendário e o restante do perfil continuam visíveis para seus professores. O app funciona igual sem compartilhar.")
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
                    if !coaches && !claude && (account.consents.professores || account.consents.claude) {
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
                        coaches = false
                        claude = false
                        Task { await save() }
                    }
                    .disabled(saving || (account.needsAgeConfirmation && !adult))
                }
            }
            Section {
                Link("Política de privacidade", destination: ServerSettings.baseURL.appendingPathComponent("privacidade"))
                    .font(.footnote)
            }
        }
        .navigationTitle("Privacidade")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(onboarding)
        .onAppear {
            coaches = account.consents.professores
            claude = account.consents.claude
        }
        .confirmationDialog("Parar de compartilhar?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Parar e apagar do servidor", role: .destructive) { Task { await save() } }
        } message: {
            Text("Os dados do app Saúde que estão no servidor são apagados. Seus professores e o Claude deixam de ver o que você fez.")
        }
    }

    private func save() async {
        saving = true
        defer { saving = false }
        await account.setConsents(Consents(professores: coaches, claude: claude, mural: account.consents.mural), confirmAge: adult)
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
        Form {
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
            form = ProfileForm(response.perfil)
            savedMoment = response.perfil.momentoSaude
            savedBody = response.perfil.corpoSaude
            healthHidden = response.restricoesOcultas ?? false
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
        objetivo = p.objetivo ?? ""
        prova = p.prova ?? ""
        if let d = p.dataProva.flatMap({ Self.isoFormatter.date(from: $0) }) {
            hasRaceDate = true
            raceDate = d
        }
        distancia = Self.text(p.distanciaProvaKm)
        diasPorSemana = Self.text(p.diasPorSemana)
        diasEHorarios = p.diasEHorarios ?? ""
        nivel = p.nivel ?? ""
        volume = Self.text(p.volumeAtualKmSemana)
        longao = Self.text(p.longaoAtualKm)
        ritmos = p.ritmos ?? ""
        restricoes = p.restricoes ?? ""
        observacoes = p.observacoes ?? ""
    }

    var profile: AthleteProfile {
        AthleteProfile(
            objetivo: Self.clean(objetivo),
            prova: Self.clean(prova),
            dataProva: hasRaceDate ? Self.isoFormatter.string(from: raceDate) : nil,
            distanciaProvaKm: Self.number(distancia),
            diasPorSemana: Self.number(diasPorSemana),
            diasEHorarios: Self.clean(diasEHorarios),
            nivel: Self.clean(nivel),
            volumeAtualKmSemana: Self.number(volume),
            longaoAtualKm: Self.number(longao),
            ritmos: Self.clean(ritmos),
            restricoes: Self.clean(restricoes),
            observacoes: Self.clean(observacoes)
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
        account.info?.mcpURL ?? ServerSettings.baseURL.appendingPathComponent("mcp").absoluteString
    }

    private let examples = [
        String(localized: "Veja meu perfil e meu histórico e monte as próximas 4 semanas para minha prova. Mostre o plano antes de enviar."),
        String(localized: "O treino de hoje foi pesado. Ajuste o resto da semana no Treino no Watch."),
        String(localized: "Monte a musculação de pernas de quinta, às 18h, e mande para o relógio."),
        String(localized: "Como foi a semana da minha aluna Maria? Monte a próxima, mais leve."),
    ]

    var body: some View {
        List {
            Section {
                step(1, String(localized: "No Claude (site ou app no computador), abra Configurações → Conectores → Adicionar conector personalizado."))
                step(2, String(localized: "Nome: Treino no Watch. Endereço:"))
                HStack {
                    Text(connectorURL)
                        .font(.footnote.monospaced())
                        .textSelection(.enabled)
                    Spacer()
                    copyButton(connectorURL, id: "url")
                }
                step(3, String(localized: "Toque em Conectar e entre com esta mesma conta (Google ou código do app). Depois, o conector aparece também no Claude do celular."))
                Link("Abrir os conectores do Claude", destination: URL(string: "https://claude.ai/settings/connectors")!)
            } header: {
                Text("Conectar (uma vez)")
            } footer: {
                Text("No plano gratuito do Claude dá para ter um conector personalizado. Você pode revogar o acesso no painel web (Conta → Conexões do Claude).")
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
                    Text("O conector orienta o Claude a agir como um treinador cauteloso: ele avisa quando um objetivo parece arriscado para o seu momento e pede confirmação antes de mudar o plano. As sugestões são do Claude; o Treino no Watch executa o plano e não substitui um profissional.")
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
                Link("Guia completo", destination: ServerSettings.baseURL.appendingPathComponent("claude"))
            } header: {
                Text("Sem conector")
            } footer: {
                Text("Use o texto modelo em qualquer IA: ela devolve uma planilha CSV. Abra o arquivo no iPhone e escolha Treino no Watch.")
            }

            Section {
                DisclaimerText()
            }
        }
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
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        } else if !account.notices.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label("Avisos e recados", systemImage: "bell.badge.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Brand.warningText)
                ForEach(account.notices.prefix(4)) { notice in
                    Text(notice.texto)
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
