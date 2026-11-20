import SwiftUI

/// Abas do app e tudo que vale para o app inteiro: abrir planilhas e links,
/// sincronizar ao abrir e confirmar importações que substituem treinos.
struct ContentView: View {
    @Environment(PlanStore.self) private var store
    @Environment(HealthStore.self) private var health
    @Environment(AccountStore.self) private var account
    @Environment(RecordsStore.self) private var records
    @Environment(SleepStore.self) private var sleep
    @Environment(RunRecorder.self) private var recorder
    @Environment(ShoeStore.self) private var shoes
    @AppStorage(OnboardingView.doneKey) private var onboarded = false
    /// Primeira abertura: decidida uma vez, ao abrir o app, e só fecha quando a pessoa termina ou pula.
    /// Antes dependia de `account.isSignedIn` ao vivo: a sessão guardada no Keychain (que sobrevive a desinstalar)
    /// voltava segundos depois, os treinos chegavam da nuvem e a tela fechava sozinha no meio dos passos.
    @State private var showOnboarding = false
    @State private var onboardingDecided = false
    @State private var celebrating: HealthStore.Entry?
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab = 0
    @AppStorage(UnitSystem.key) private var units = UnitSystem.automatic.rawValue
    @State private var selectedDay = Calendar.current.startOfDay(for: Date())
    @State private var youSection: YouSection = .evolution
    /// Tela aberta por cima para capturas no Simulador (`-telaCaptura`). Só em desenvolvimento.
    @State private var captureScreen: String?
    @State private var choosingRecord = false
    @State private var pickedRecord: RecordChooserSheet.Choice?
    /// Tag do lugar do botão Gravar na barra (não é uma aba de verdade).
    static let recordTab = 9

    var body: some View {
        TabView(selection: $tab) {
            TodayView(selectedDay: $selectedDay)
                .tabItem { Label("Hoje", systemImage: "sun.max.fill") }
                .tag(0)
            WeekView(selectedDay: $selectedDay, tab: $tab)
                .tabItem { Label("Plano", systemImage: "calendar") }
                .tag(1)
            // Lugar do botão Gravar (desenhado por cima, maior). Tocar aqui também abre a escolha.
            Color.clear
                .tabItem { Label("Gravar", systemImage: "record.circle") }
                .tag(Self.recordTab)
            // As tags não seguem a ordem visual: links e capturas antigas usam 2 = Equipe (antiga Turma), 3 = Evolução e 4 = Perfil.
            PeopleView()
                .tabItem { Label("Equipe", systemImage: "person.2.fill") }
                .tag(2)
            YouView(section: $youSection)
                .tabItem { Label("Você", systemImage: "person.crop.circle.fill") }
                .tag(4)
        }
        // Espaço para o botão Gravar, que sobe um pouco acima da barra.
        .contentMargins(.bottom, 24, for: .scrollContent)
        .overlay(alignment: .bottom) {
            RecordTabButton { openRecord() }
                .padding(.bottom, 6)
                .ignoresSafeArea(.keyboard)
        }
        .onChange(of: tab) { old, new in
            if new == Self.recordTab {
                tab = old
                openRecord()
            } else if new == 3 {
                // Evolução agora fica dentro da aba Você.
                youSection = .evolution
                tab = 4
            }
        }
        .environment(\.openYou) { section in
            youSection = section
            tab = 4
        }
        .sheet(isPresented: $choosingRecord, onDismiss: startPickedRecording) {
            RecordChooserSheet { choice in
                pickedRecord = choice
                choosingRecord = false
            }
        }
        // Primeira abertura: três passos até o primeiro treino. Quem já tem treinos ou conta não vê.
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView { destination in
                onboarded = true
                showOnboarding = false
                if let destination { tab = destination }
            }
        }
        // Treino recém-feito: resumo com recorde, planejado × feito e sequência.
        .fullScreenCover(isPresented: Binding(get: { recorder.isPresented }, set: { recorder.isPresented = $0 })) {
            RecordingView()
        }
        .onChange(of: recorder.phase) { old, new in
            // Corrida salva pelo iPhone: mostra o resumo como depois de um treino do relógio.
            if old == .saving, new == .idle { celebrateIfNew() }
        }
        .sheet(item: $celebrating) { entry in
            WorkoutDoneView(entry: entry)
            }
        #if DEBUG
        .fullScreenCover(isPresented: Binding(get: { captureScreen != nil }, set: { if !$0 { captureScreen = nil } })) {
            switch captureScreen {
            case "boasvindas": OnboardingView { _ in captureScreen = nil }
            case "gravar": RecordChooserSheet { _ in captureScreen = nil }
            default:
                NavigationStack {
                    switch captureScreen {
                    case "privacidade": PrivacySettingsView()
                    case "claude": ConnectClaudeView()
                    case "relogio": WatchConnectView()
                    case "treino":
                        if let first = store.workouts.first { WorkoutDetailView(id: first.id) }
                    default: SettingsView()
                    }
                }
            }
        }
        #endif
        // Trocar a unidade redesenha as abas com distâncias e ritmos na unidade nova.
        .id(units)
        .sheet(item: Binding(
            get: { store.pendingImport },
            set: { store.pendingImport = $0 }
        )) { pending in
            ImportReviewView(pending: pending)
        }
        // Convite (link ou "Tenho um código"): tela própria, antes até de a pessoa ter conta.
        .sheet(item: Binding(
            get: { account.pendingInvite.map(PendingInviteCode.init) },
            set: { if $0 == nil { account.pendingInvite = nil } }
        )) { invite in
            InviteView(code: invite.id) { accepted in
                account.pendingInvite = nil
                if accepted { tab = 2 }
            }
        }
        // Depois do login, pergunta uma vez se o atleta compartilha os dados do app Saúde.
        .sheet(isPresented: Binding(
            get: { account.needsConsentChoice && store.pendingImport == nil && account.pendingInvite == nil },
            set: { _ in }
        )) {
            NavigationStack {
                PrivacySettingsView(onboarding: true)
            }
        }
        // Antes do pedido de acesso do sistema, explica o que o app lê no Saúde e para quê.
        .sheet(isPresented: Binding(
            get: { health.shouldShowIntro && store.pendingImport == nil && !account.needsConsentChoice && !showOnboarding },
            set: { _ in }
        )) {
            HealthIntroView()
        }
        // Depois da primeira leitura do Saúde, atualiza as situações ("Feito") no calendário, na nuvem e no relógio.
        .onChange(of: health.lastLoad) { old, new in
            if old == nil, new != nil { Task { await store.refreshAll(health: health) } }
        }
        // Planilha aberta de outro app (Compartilhar → SportOS Training) ou link treinowatch://importar?url=…
        .onOpenURL { url in
            handle(url)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                // Ao voltar ao app, a aba Hoje volta para o dia de hoje.
                selectedDay = Calendar.current.startOfDay(for: Date())
                Task { await refresh() }
            } else if phase == .background {
                BackgroundRefresh.schedule()
            }
        }
        .task {
            // Decide a primeira abertura antes de qualquer espera: sessão salva no Keychain conta como conta.
            if !onboardingDecided {
                onboardingDecided = true
                showOnboarding = !onboarded && store.workouts.isEmpty && !ServerSettings.isSignedIn
            }
            #if DEBUG
            // Capturas de tela automatizadas (Simulador): `-abaInicial N` abre direto na aba N (0 = Hoje, 1 = Plano, 2 = Equipe, 3 = Evolução, 4 = Você).
            if UserDefaults.standard.object(forKey: "abaInicial") != nil {
                tab = UserDefaults.standard.integer(forKey: "abaInicial")
                if tab == 3 { youSection = .evolution; tab = 4 }
                // `-secaoVoce medals|records` abre a aba Você nessa parte.
                if let raw = UserDefaults.standard.string(forKey: "secaoVoce"), let section = YouSection(rawValue: raw) {
                    youSection = section
                }
            }
            // `-telaCaptura ajustes|privacidade|claude|gravar|boasvindas|treino|relogio` abre essa tela por cima.
            captureScreen = UserDefaults.standard.string(forKey: "telaCaptura")
            #endif
            // Depois do login, o calendário do iPhone sobe para a conta na hora.
            account.onSignIn = { [store, health] in await store.refreshAll(health: health) }
            await health.checkPreviousRequest()
            await refresh()
            // Notificações: mudanças no plano (com conta) e o aviso de treino concluído (com o app Saúde ligado).
            if (account.isSignedIn && BackgroundRefresh.enabled) || health.allowed {
                await BackgroundRefresh.requestPermission()
            }
        }
    }

    /// Gravação em andamento: volta para ela. Senão, pergunta o que gravar.
    private func openRecord() {
        if recorder.isActive {
            recorder.prepare(nil)
        } else {
            choosingRecord = true
        }
    }

    /// Começa depois que a folha fechou (a tela de gravação abre por cima de tudo).
    private func startPickedRecording() {
        guard let choice = pickedRecord else { return }
        pickedRecord = nil
        switch choice {
        case .planned(let spec):
            recorder.prepare(spec)
        case .freeRun:
            recorder.prepare(nil)
        case .walk:
            recorder.prepare(nil)
            recorder.walking = true
        }
    }

    private func refresh() async {
        await health.load()
        await sleep.load()
        WorkoutNotifier.start()
        await store.refreshAll(health: health)
        await account.refresh()
        await records.update(health: health)
        // Tênis: as corridas novas entram no par padrão e os pares sincronizam com a conta.
        await shoes.refresh(runs: ShoeStore.runs(from: health))
        // Perfil de atleta: o momento atual (volume, ritmo leve, recordes) sobe sozinho para professor e Claude.
        await AutoProfile.sync(health: health, records: records)
        await AutoProfile.syncBody(health: health)
        // Mural da equipe: "treinou hoje" automático, só com "Aparecer no mural" ligado.
        await MuralSync.publishRecent(health: health, store: store, account: account)
        await recorder.cleanUpOrphanSession()
        await recorder.recoverInterrupted(health: health)
        celebrateIfNew()
    }

    /// Mostra uma vez o resumo do treino terminado nas últimas horas.
    private func celebrateIfNew() {
        guard celebrating == nil, store.pendingImport == nil, !account.needsConsentChoice, !showOnboarding,
              let latest = health.entries.first(where: { $0.activity != nil }),
              latest.start > Date().addingTimeInterval(-12 * 3600),
              UserDefaults.standard.string(forKey: WorkoutNotifier.celebratedKey) != latest.id.uuidString else { return }
        UserDefaults.standard.set(latest.id.uuidString, forKey: WorkoutNotifier.celebratedKey)
        celebrating = latest
    }

    private func handle(_ url: URL) {
        if url.isFileURL {
            store.importFile(at: url)
            // Arquivos vindos de outros apps são copiados para Documents/Inbox; depois de lidos, não servem mais.
            if url.pathComponents.contains("Inbox") {
                try? FileManager.default.removeItem(at: url)
            }
            tab = 1
            return
        }
        if url.scheme?.lowercased() == "treinowatch", url.host() == "convite" {
            // Convite de professor/aluno/amigo: abre a tela do convite (InviteView).
            let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "codigo" })?.value
            if let code {
                // Quem chega por convite não precisa da primeira abertura: a tela do convite já explica o app.
                if showOnboarding {
                    onboarded = true
                    showOnboarding = false
                }
                account.pendingInvite = code
                tab = 2
            }
            return
        }
        if url.scheme?.lowercased() == "treinowatch", url.host() == "auth" {
            return // volta do login com Google (tratada pela janela de login)
        }
        if let id = CalendarMirror.workoutID(from: url) {
            // Evento do Calendário do iPhone: abre o dia do treino na aba Hoje.
            guard let uuid = UUID(uuidString: id), let date = store.workout(id: uuid)?.fullDate else {
                store.statusMessage = String(localized: "Esse treino não está mais no calendário do app.")
                return
            }
            let day = Calendar.current.startOfDay(for: date)
            selectedDay = day
            tab = 0
            // Ao voltar do segundo plano, a aba Hoje volta para hoje logo depois; reaplica o dia do link.
            Task {
                try? await Task.sleep(for: .milliseconds(600))
                selectedDay = day
                tab = 0
            }
            return
        }
        guard url.scheme?.lowercased() == "treinowatch",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let target = components.queryItems?.first(where: { $0.name == "url" })?.value,
              let sharedURL = URL(string: target) else {
            store.statusMessage = String(localized: "Link não reconhecido: \(url.absoluteString)")
            return
        }
        tab = 1
        Task { await store.importShared(from: sharedURL) }
    }
}
