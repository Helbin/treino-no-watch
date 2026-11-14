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

    var body: some View {
        TabView(selection: $tab) {
            TodayView(selectedDay: $selectedDay)
                .tabItem { Label("Hoje", systemImage: "sun.max.fill") }
                .tag(0)
            WeekView(selectedDay: $selectedDay, tab: $tab)
                .tabItem { Label("Plano", systemImage: "calendar") }
                .tag(1)
            // As tags não seguem a ordem visual: links e capturas antigas usam 2 = pessoas e 3 = histórico.
            HistoryView()
                .tabItem { Label("Evolução", systemImage: "trophy.fill") }
                .tag(3)
            PeopleView()
                .tabItem { Label("Turma", systemImage: "person.2.fill") }
                .tag(2)
            SettingsView()
                .tabItem { Label("Perfil", systemImage: "person.crop.circle.fill") }
                .tag(4)
        }
        .fontDesign(.rounded)
        // Primeira abertura: três passos até o primeiro treino. Quem já tem treinos ou conta não vê.
        .fullScreenCover(isPresented: $showOnboarding) {
            OnboardingView { destination in
                onboarded = true
                showOnboarding = false
                if let destination { tab = destination }
            }
            .fontDesign(.rounded)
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
                .fontDesign(.rounded)
        }
        // Trocar a unidade redesenha as abas com distâncias e ritmos na unidade nova.
        .id(units)
        .sheet(item: Binding(
            get: { store.pendingImport },
            set: { store.pendingImport = $0 }
        )) { pending in
            ImportReviewView(pending: pending)
        }
        // Depois do login, pergunta uma vez se o atleta compartilha os dados do app Saúde.
        .sheet(isPresented: Binding(
            get: { account.needsConsentChoice && store.pendingImport == nil },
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
        // Planilha aberta de outro app (Compartilhar → Treino no Watch) ou link treinowatch://importar?url=…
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
            // Capturas de tela automatizadas (Simulador): `-abaInicial N` abre direto na aba N (0 = Hoje … 4 = Ajustes).
            if UserDefaults.standard.object(forKey: "abaInicial") != nil {
                tab = UserDefaults.standard.integer(forKey: "abaInicial")
            }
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

    private func refresh() async {
        await health.load()
        await sleep.load()
        WorkoutNotifier.start()
        await store.refreshAll(health: health)
        await account.refresh()
        await records.update(health: health)
        // Perfil de atleta: o momento atual (volume, ritmo leve, recordes) sobe sozinho para professor e Claude.
        await AutoProfile.sync(health: health, records: records)
        await AutoProfile.syncBody(health: health)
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
            // Convite de professor/aluno/amigo: a aba Turma mostra e pede confirmação.
            let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "codigo" })?.value
            if let code {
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
