import SwiftUI
import WorkoutKit

/// Ajustes (aba Você → engrenagem), em quatro grupos (revisão de UX de 15/11): Treino, Integrações,
/// Conta e privacidade e, só em desenvolvimento, Avançado. Antes eram 11 seções numa lista só.
struct SettingsView: View {
    @Environment(AccountStore.self) private var account
    @Environment(HealthStore.self) private var health
    @AppStorage(TrainingDevice.key) private var trainingDevice = ""

    var body: some View {
        List { Group {
            Section {
                NavigationLink {
                    AccountPrivacySettingsView()
                } label: {
                    HStack(spacing: 12) {
                        Group {
                            // Sem conta ainda não há inicial: mostra uma pessoa.
                            if let initial = account.user?.name.first {
                                Text(verbatim: String(initial).uppercased())
                            } else {
                                Image(systemName: "person.fill")
                            }
                        }
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Brand.onPrimary)
                        .frame(width: 48, height: 48)
                        .background(Brand.primary, in: Circle())
                        .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.user.map { $0.name.isEmpty ? String(localized: "Sua conta") : $0.name }
                                 ?? String(localized: "Entrar ou criar conta"))
                                .font(.headline)
                            Text(account.isSignedIn ? String(localized: "Conta e privacidade")
                                 : String(localized: "Calendário na nuvem, professor, amigos e Claude"))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Section {
                NavigationLink {
                    TrainingSettingsView()
                } label: {
                    row("Treino", icon: "figure.run", tint: Brand.orange,
                        detail: TrainingDevice(rawValue: trainingDevice)?.title ?? String(localized: "Relógio, alertas de ritmo, unidades"))
                }
                NavigationLink {
                    IntegrationsSettingsView()
                } label: {
                    row("Integrações", icon: "square.stack.3d.up.fill", tint: Brand.sky,
                        detail: String(localized: "Calendário do iPhone, Claude, site"))
                }
                NavigationLink {
                    AccountPrivacySettingsView()
                } label: {
                    row("Conta e privacidade", icon: "hand.raised.fill", tint: Brand.mintText,
                        detail: health.allowed ? String(localized: "App Saúde ligado") : String(localized: "App Saúde desligado"))
                }
                #if DEBUG
                NavigationLink {
                    AdvancedSettingsView()
                } label: {
                    row("Avançado", icon: "wrench.and.screwdriver.fill", tint: .gray,
                        detail: String(localized: "Só em desenvolvimento"))
                }
                #endif
            }
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
        .navigationTitle("Ajustes")
    }

    private func row(_ title: LocalizedStringKey, icon: String, tint: Color, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

/// Ajustes → Treino: como você treina, alertas de ritmo, Apple Watch, avisos, unidades e o calendário do app.
struct TrainingSettingsView: View {
    @Environment(PlanStore.self) private var store
    @AppStorage(PlanStore.autoSyncKey) private var autoSync = true
    @AppStorage(PlanStore.windowKey) private var windowDays = 14
    @AppStorage(BackgroundRefresh.enabledKey) private var notifyChanges = true
    @AppStorage(UnitSystem.key) private var units = UnitSystem.automatic.rawValue
    @State private var confirmRemoveAll = false
    @State private var confirmDeletePast = false
    @State private var calendarURL: URL?

    var body: some View {
        Form { Group {
            TrainingDeviceSection()

            PaceAlertSection()

            Section {
                Toggle("Manter o relógio sincronizado", isOn: $autoSync)
                Stepper("Enviar os próximos \(windowDays) dias", value: $windowDays, in: 3...28)
                LabeledContent("Agendados no relógio", value: String(localized: "\(store.scheduledCount) de \(WorkoutScheduler.maxAllowedScheduledWorkoutCount)"))
                if let last = store.lastSync {
                    LabeledContent("Última sincronização", value: Fmt.format(last, "d/M HH:mm"))
                }
                Button {
                    Task { await store.syncWatch() }
                } label: {
                    if store.isSyncing {
                        ProgressView()
                    } else {
                        Label("Sincronizar agora", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
                Button(role: .destructive) {
                    confirmRemoveAll = true
                } label: {
                    Label("Remover todos do relógio", systemImage: "applewatch.slash")
                }
            } header: {
                Text("Apple Watch")
            } footer: {
                Text(store.syncMessage ?? String(localized: "Treinos novos, movidos ou alterados são enviados sozinhos sempre que o app é aberto ou o calendário muda."))
            }

            Section {
                Toggle("Avisar quando meus treinos mudarem", isOn: $notifyChanges)
                    .onChange(of: notifyChanges) { _, on in
                        BackgroundRefresh.schedule()
                        if on { Task { await BackgroundRefresh.requestPermission() } }
                    }
            } header: {
                Text("Notificações")
            } footer: {
                Text("Com o app aberto, as mudanças aparecem na aba Hoje. Com o app fechado, o iPhone verifica de tempos em tempos (o iOS decide quando, em geral algumas vezes por dia) e avisa se o professor, o Claude ou o painel mudaram seus treinos. Precisa de \"Atualização em segundo plano\" ligada nos Ajustes do iPhone e de não fechar o app à força.")
            }

            Section {
                Picker("Distância e ritmo", selection: $units) {
                    ForEach(UnitSystem.allCases) { system in
                        Text(system.label).tag(system.rawValue)
                    }
                }
            } header: {
                Text("Unidades")
            } footer: {
                Text("No automático o app segue a região do iPhone. Os treinos não mudam: só a forma de mostrar e de digitar distâncias e ritmos.")
            }

            Section {
                if let calendarURL {
                    ShareLink(item: calendarURL) {
                        Label("Exportar calendário (.csv)", systemImage: "square.and.arrow.up")
                    }
                }
                Button(role: .destructive) {
                    confirmDeletePast = true
                } label: {
                    Label("Apagar treinos passados", systemImage: "calendar.badge.minus")
                }
            } header: {
                Text("Calendário")
            } footer: {
                Text("\(store.workouts.count) treino(s) no calendário.")
            }
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
        .navigationTitle("Treino")
        .onChange(of: autoSync) { store.scheduleSync() }
        .onChange(of: windowDays) { store.scheduleSync() }
        .onChange(of: store.workouts.map(\.id), initial: true) {
            calendarURL = store.workouts.isEmpty ? nil : PlanExporter.calendarFileURL(store.sortedWorkouts)
        }
        .confirmationDialog("Remover do relógio todos os treinos agendados por este app?",
                            isPresented: $confirmRemoveAll, titleVisibility: .visible) {
            Button("Remover todos", role: .destructive) {
                Task { await store.removeAllFromWatch() }
            }
        } message: {
            Text("Com a sincronização ligada, os treinos dos próximos dias voltam na próxima sincronização.")
        }
        .confirmationDialog("Apagar do calendário os treinos de dias anteriores a hoje?",
                            isPresented: $confirmDeletePast, titleVisibility: .visible) {
            Button("Apagar treinos passados", role: .destructive) {
                store.deletePast()
            }
        }
    }
}

/// Ajustes → Integrações: Calendário do iPhone e Claude.
struct IntegrationsSettingsView: View {
    @Environment(AccountStore.self) private var account

    var body: some View {
        Form { Group {
            PhoneCalendarSection()

            Section {
                if account.isSignedIn {
                    NavigationLink {
                        ConnectClaudeView()
                    } label: {
                        Label("Usar com o Claude", systemImage: "sparkles")
                    }
                    Link(destination: ServerSettings.siteURL) {
                        Label("Abrir o SportOS no navegador", systemImage: "safari")
                    }
                } else {
                    NavigationLink {
                        AccountPrivacySettingsView()
                    } label: {
                        Text("Entre na sua conta para usar o Claude.")
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("Claude e site")
            } footer: {
                if account.isSignedIn {
                    Text("No site você entra com esta mesma conta.")
                }
            }
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
        .navigationTitle("Integrações")
    }
}

/// Ajustes → Conta e privacidade: conta, consentimentos, app Saúde, atividade, baixar dados, sair e apagar.
struct AccountPrivacySettingsView: View {
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health
    @Environment(AccountStore.self) private var account
    @State private var confirmSignOut = false
    @State private var confirmDeleteAccount = false

    var body: some View {
        Form { Group {
            Section {
                if let user = account.user {
                    LabeledContent("Conectado como", value: user.name.isEmpty ? "—" : user.name)
                    if let message = store.cloudMessage {
                        Text(message).font(.caption).foregroundStyle(Brand.warningText)
                    } else if let last = store.lastCloudSync {
                        LabeledContent("Nuvem sincronizada", value: Fmt.format(last, "d/M HH:mm"))
                    }
                } else {
                    AccountSignInView()
                }
            } header: {
                Text("Conta")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(account.isSignedIn
                         ? String(localized: "Seu calendário fica salvo na nuvem e sincroniza sozinho.")
                         : String(localized: "Com a conta: calendário na nuvem, professor e alunos, troca de treinos e o conector do Claude. Sem conta, o app continua funcionando só no iPhone."))
                    DisclaimerText()
                }
            }

            if account.isSignedIn {
                Section {
                    NavigationLink {
                        PrivacySettingsView()
                    } label: {
                        LabeledContent {
                            Text(privacySummary)
                        } label: {
                            Label("Privacidade (dados de saúde)", systemImage: "hand.raised")
                        }
                    }
                    NavigationLink {
                        AccountActivityView()
                    } label: {
                        Label("Atividade da conta", systemImage: "list.bullet.rectangle")
                    }
                    ExportDataRow()
                } header: {
                    Text("Privacidade")
                }
            }

            Section {
                Button {
                    Task { await health.allowAndLoad() }
                } label: {
                    Label(health.allowed ? "Ler o app Saúde de novo" : "Ligar o app Saúde", systemImage: "heart.text.square")
                }
                if let message = health.message {
                    Text(message)
                        .font(.caption)
                }
            } header: {
                Text("App Saúde")
            } footer: {
                Text("O app lê seus treinos (corridas e musculação) para marcar o que foi feito e montar o histórico, e grava no app Saúde só as corridas que você gravar pelo iPhone. Nada disso sai do iPhone, a menos que você tenha conta e autorize em Privacidade, logo acima.")
            }

            if account.isSignedIn {
                Section {
                    Button("Sair da conta", role: .destructive) { confirmSignOut = true }
                    Button("Apagar conta", role: .destructive) { confirmDeleteAccount = true }
                }
            }
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
        .navigationTitle("Conta e privacidade")
        .confirmationDialog("Sair da conta neste iPhone?", isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sair", role: .destructive) { Task { await account.signOut() } }
        } message: {
            Text("O calendário continua no iPhone e na nuvem. Para voltar, é só entrar de novo.")
        }
        .confirmationDialog("Apagar sua conta?", isPresented: $confirmDeleteAccount, titleVisibility: .visible) {
            Button("Apagar conta", role: .destructive) { Task { await account.deleteAccount() } }
        } message: {
            Text("Apaga do servidor, na hora, seu calendário, perfil, conexões com professores, alunos e amigos, envios, links, dados de saúde e o histórico de privacidade e atividade. Os treinos no iPhone e no relógio continuam. Não tem volta.")
        }
    }

    private var privacySummary: String {
        var parts: [String] = []
        if account.consents.coaches { parts.append(String(localized: "Professores")) }
        let organizations = Set(account.grants.filter { $0.granted && $0.granteeType == Grant.tenant }.compactMap(\.granteeId)).count
        if organizations > 0 { parts.append(String(localized: "\(organizations) organização(ões)")) }
        if account.consents.assistant { parts.append("Claude") }
        return parts.isEmpty ? String(localized: "Não compartilha") : parts.joined(separator: ", ")
    }
}

#if DEBUG
/// Ajustes → Avançado (só em build de desenvolvimento): endereço do servidor e o último aviso de treino concluído.
struct AdvancedSettingsView: View {
    @AppStorage(ServerSettings.urlKey) private var serverURL = ""
    @Environment(HealthStore.self) private var health
    @State private var routeFile: URL?
    @State private var exportingRoute = false

    var body: some View {
        Form { Group {
            Section {
                TextField(ServerSettings.defaultURL.absoluteString, text: $serverURL)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.footnote)
            } footer: {
                Text("Endereço do servidor (https, ou localhost para testes). Deixe vazio para usar o padrão. No app publicado esta opção não existe.")
            }
            Section {
                LabeledContent {
                    Text(verbatim: UserDefaults.standard.string(forKey: WorkoutNotifier.logKey) ?? "—")
                } label: {
                    Text(verbatim: "Aviso de treino concluído")
                }
                .font(.caption)
            }
            Section {
                Button {
                    exportingRoute = true
                    Task {
                        routeFile = await health.exportLastOwnRoute()
                        exportingRoute = false
                    }
                } label: {
                    Text(verbatim: exportingRoute ? "Exportando…" : "Exportar percurso da última gravação pelo iPhone")
                }
                .disabled(exportingRoute)
                if let routeFile {
                    ShareLink(item: routeFile) {
                        Text(verbatim: routeFile.lastPathComponent)
                    }
                }
            } footer: {
                Text(verbatim: "JSON com cada ponto do GPS (precisão, velocidade e erro da velocidade), para comparar com o relógio. Fica também em Documentos do app.")
            }
        }
        // Linhas com o cartão da marca, no lugar do cinza do sistema, e interruptores na cor da marca (não no verde).
        .listRowBackground(Brand.surface)
        .tint(Color.accentColor)
        }
        .scrollContentBackground(.hidden)
        .background(Brand.background)
        .navigationTitle("Avançado")
    }
}
#endif

/// Você → Ajustes → Treino → Alertas de ritmo: com que ritmo comparar, quanta folga dar e o que fazer nas etapas leves.
/// Qualquer mudança reenvia os treinos ao relógio.
struct PaceAlertSection: View {
    @Environment(PlanStore.self) private var store

    @AppStorage(AlertSettings.metricKey) private var metric = "atual"
    @AppStorage(AlertSettings.marginKey) private var margin = 10
    @AppStorage(AlertSettings.onlyFastKey) private var onlyFast = true

    var body: some View {
        Section {
            Picker("Comparar com", selection: $metric) {
                Text("Ritmo atual").tag("atual")
                Text("Ritmo médio da etapa").tag("media")
            }
            Picker("Folga para cada lado", selection: $margin) {
                ForEach(AlertSettings.marginOptions, id: \.self) { seconds in
                    Text(seconds == 0 ? "Nenhuma" : "\(seconds) s/km").tag(seconds)
                }
            }
            Toggle("Aquecimento, desaquecimento e recuperação: só avisar se rápido demais", isOn: $onlyFast)
        } header: {
            Text("Alertas de ritmo")
        } footer: {
            Text(footer)
        }
        .onChange(of: metric) { store.scheduleSync() }
        .onChange(of: margin) { store.scheduleSync() }
        .onChange(of: onlyFast) { store.scheduleSync() }
    }

    private var footer: String {
        let low = Fmt.pace(310 - Double(margin)), high = Fmt.pace(330 + Double(margin))
        var text = String(localized: "Etapas de esforço levam a faixa inteira. Ex.: alvo 5:10–5:30/km → o relógio avisa se você ficar mais rápido que \(low) ou mais lento que \(high).")
        if metric == "atual" {
            text += " " + String(localized: "O ritmo atual responde na hora, mas oscila com o GPS; se avisar demais, aumente a folga.")
        } else if WorkoutBuilder.supportsAveragePace {
            text += " " + String(localized: "O ritmo médio não oscila, mas demora a reagir; por isso trechos longos vão ao relógio em etapas de 1 km.")
        } else {
            text += " " + String(localized: "Este relógio não aceita alerta por ritmo médio; o app usa o ritmo atual.")
        }
        return text
    }
}

/// Você → Ajustes → Integrações → Calendário do iPhone: mostra os treinos no app Calendário e os mantém atualizados.
struct PhoneCalendarSection: View {
    @Environment(PlanStore.self) private var store
    @Environment(\.openURL) private var openURL

    @AppStorage(CalendarMirror.enabledKey) private var enabled = false
    @AppStorage(CalendarMirror.calendarKey) private var calendarID = ""
    @AppStorage(CalendarMirror.alertKey) private var alertMinutes = 30

    @State private var options: [CalendarMirror.CalendarOption] = []
    @State private var confirmOff = false
    @State private var isTurningOn = false

    private var mirror: CalendarMirror { CalendarMirror.shared }

    var body: some View {
        Section {
            Toggle(isOn: Binding(
                get: { enabled },
                set: { on in
                    if on { Task { await turnOn() } } else { confirmOff = true }
                }
            )) {
                if isTurningOn {
                    HStack { Text("Mostrar treinos no Calendário"); Spacer(); ProgressView() }
                } else {
                    Text("Mostrar treinos no Calendário")
                }
            }

            if enabled && mirror.hasAccess {
                Picker("Calendário", selection: $calendarID) {
                    ForEach(options) { option in
                        Text("\(option.title) (\(option.source))").tag(option.id)
                    }
                }
                Picker("Lembrete", selection: $alertMinutes) {
                    Text("Nenhum").tag(-1)
                    Text("Na hora").tag(0)
                    Text("15 min antes").tag(15)
                    Text("30 min antes").tag(30)
                    Text("1 h antes").tag(60)
                    Text("2 h antes").tag(120)
                }
                if let last = mirror.lastSync {
                    LabeledContent("No Calendário", value: String(localized: "\(mirror.eventCount) treino(s) · \(Fmt.format(last, "d/M HH:mm"))"))
                }
            }

            if mirror.needsSettings {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Label("Liberar acesso nos Ajustes do iPhone", systemImage: "gear")
                }
            }
        } header: {
            Text("Calendário do iPhone")
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if let message = mirror.message {
                    Text(message).foregroundStyle(Brand.warningText)
                }
                Text("Os treinos aparecem no app Calendário (e no Mac e no iPad, se o calendário for do iCloud; escolha um calendário do Google ou do Outlook para vê-los lá). Treino sem hora entra como evento de dia inteiro; feito ganha um ✓. Mão única: mude o treino no app e o evento acompanha. Tocar no link do evento abre o treino.")
            }
        }
        .onAppear { options = mirror.calendarOptions() }
        .onChange(of: mirror.revision) { options = mirror.calendarOptions() }
        .onChange(of: calendarID) { _, new in
            if enabled && !new.isEmpty { store.syncCalendar() }
        }
        .onChange(of: alertMinutes) { if enabled { store.syncCalendar() } }
        .confirmationDialog("Parar de mostrar os treinos no Calendário?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Parar e tirar os treinos do Calendário", role: .destructive) {
                mirror.turnOff(removeEvents: true)
                enabled = false
            }
            Button("Parar e deixar os eventos que já estão lá") {
                mirror.turnOff(removeEvents: false)
                enabled = false
            }
        } message: {
            Text("Se o calendário \"\(CalendarMirror.defaultTitle)\" foi criado pelo app, ele é apagado inteiro.")
        }
    }

    private func turnOn() async {
        isTurningOn = true
        defer { isTurningOn = false }
        guard await mirror.requestAccess() else { return }
        enabled = true
        options = mirror.calendarOptions()
        store.syncCalendar()
    }
}
